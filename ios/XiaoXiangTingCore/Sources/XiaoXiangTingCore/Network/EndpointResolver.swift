import Foundation
import Network

// MARK: - Endpoint Types

public enum NetworkInterfaceKind: String, Codable, Sendable, Equatable, Hashable {
    case wifi
    case wired
    case cellular
    case other
    case none
}

public struct EndpointConfiguration: Sendable, Equatable, Hashable {
    public var lanBaseURL: URL?
    public var wanBaseURL: URL?
    public var rootPath: String
    public var username: String?
    public var password: String?
    public var lanTimeout: TimeInterval
    public var wanTimeout: TimeInterval

    public init(
        lanBaseURL: URL? = nil,
        wanBaseURL: URL? = nil,
        rootPath: String = "/",
        username: String? = nil,
        password: String? = nil,
        lanTimeout: TimeInterval = 1.5,
        wanTimeout: TimeInterval = 5.0
    ) {
        self.lanBaseURL = lanBaseURL
        self.wanBaseURL = wanBaseURL
        self.rootPath = NASMatcher.normalizePath(rootPath)
        self.username = username
        self.password = password
        self.lanTimeout = lanTimeout
        self.wanTimeout = wanTimeout
    }

    public init(settings: AppSettings, password: String?) {
        self.init(
            lanBaseURL: settings.webdavLanBaseURL.flatMap { Self.parseURL($0) },
            wanBaseURL: settings.webdavWanBaseURL.flatMap { Self.parseURL($0) },
            rootPath: settings.webdavRootPath,
            username: settings.webdavUsername,
            password: password
        )
    }

    private static func parseURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return URL(string: trimmed)
    }
}

public struct ResolvedEndpoint: Sendable, Equatable, Hashable {
    public var mode: NetworkEndpointMode
    public var activeBaseURL: URL?
    public var interfaceKind: NetworkInterfaceKind
    public var checkedAt: Date
    public var diagnosticMessage: String?

    public init(
        mode: NetworkEndpointMode,
        activeBaseURL: URL?,
        interfaceKind: NetworkInterfaceKind,
        checkedAt: Date = Date(),
        diagnosticMessage: String? = nil
    ) {
        self.mode = mode
        self.activeBaseURL = activeBaseURL
        self.interfaceKind = interfaceKind
        self.checkedAt = checkedAt
        self.diagnosticMessage = diagnosticMessage
    }

    public static let offline = ResolvedEndpoint(
        mode: .offline,
        activeBaseURL: nil,
        interfaceKind: .none,
        diagnosticMessage: "离线模式"
    )
}

// MARK: - Injectable Prober Protocol

public protocol EndpointProbing: Sendable {
    func probe(
        baseURL: URL,
        rootPath: String,
        username: String?,
        password: String?,
        timeout: TimeInterval
    ) async -> Bool
}

public struct WebDAVEndpointProber: EndpointProbing {
    public let transport: HTTPTransport

    public init(transport: HTTPTransport = URLSessionHTTPTransport()) {
        self.transport = transport
    }

    public func probe(
        baseURL: URL,
        rootPath: String,
        username: String?,
        password: String?,
        timeout: TimeInterval
    ) async -> Bool {
        let client = WebDAVClient(
            baseURL: baseURL,
            rootPath: rootPath,
            username: username,
            password: password,
            timeoutInterval: timeout,
            transport: transport
        )
        do {
            try await client.testConnection(timeout: timeout)
            return true
        } catch {
            return false
        }
    }
}

// MARK: - EndpointResolver (NWPathMonitor + LAN 1.5s -> WAN 5s -> Offline)

/// Monitors network path changes via `NWPathMonitor` and resolves the best WebDAV endpoint:
/// - Wi-Fi / Wired: probe LAN (1.5s short timeout) -> fallback WAN (5s) -> offline
/// - Cellular: skip LAN, directly probe WAN (5s) -> offline
/// - No network / both unreachable: offline
/// Publishes endpoint change callbacks so `AudioPlayerEngine` can seamlessly rebuild URLs and resume playback.
public actor EndpointResolver {
    public private(set) var configuration: EndpointConfiguration
    public private(set) var currentEndpoint: ResolvedEndpoint
    public private(set) var currentInterface: NetworkInterfaceKind = .none

    private let prober: EndpointProbing
    private let monitorQueue = DispatchQueue(label: "com.xiaoxiangting.endpoint.monitor", qos: .utility)
    private var pathMonitor: NWPathMonitor?
    private var isMonitoring: Bool = false
    private var resolveTask: Task<Void, Never>?
    private var resolveGeneration: UInt64 = 0

    private var callbacks: [UUID: @Sendable (ResolvedEndpoint) -> Void] = [:]
    private var streamContinuations: [UUID: AsyncStream<ResolvedEndpoint>.Continuation] = [:]

    public init(
        configuration: EndpointConfiguration = EndpointConfiguration(),
        prober: EndpointProbing = WebDAVEndpointProber()
    ) {
        self.configuration = configuration
        self.prober = prober
        self.currentEndpoint = .offline
    }

    deinit {
        pathMonitor?.cancel()
        resolveTask?.cancel()
    }

    // MARK: - Configuration & Subscriptions

    public func updateConfiguration(_ newConfiguration: EndpointConfiguration, resolveImmediately: Bool = true) async -> ResolvedEndpoint {
        self.configuration = newConfiguration
        if resolveImmediately {
            return await resolveNow()
        }
        return currentEndpoint
    }

    /// Registers a closure invoked whenever the resolved endpoint mode or URL changes.
    /// Returns a token that can be passed to `removeEndpointChangeListener(_:)`.
    @discardableResult
    public func addEndpointChangeListener(_ handler: @escaping @Sendable (ResolvedEndpoint) -> Void) -> UUID {
        let id = UUID()
        callbacks[id] = handler
        return id
    }

    public func removeEndpointChangeListener(_ id: UUID) {
        callbacks.removeValue(forKey: id)
    }

    /// Returns an `AsyncStream` emitting resolved endpoints whenever connectivity or active base URL changes.
    public func endpointChanges(emitCurrentImmediately: Bool = false) -> AsyncStream<ResolvedEndpoint> {
        let id = UUID()
        let initial = currentEndpoint
        return AsyncStream { continuation in
            streamContinuations[id] = continuation
            if emitCurrentImmediately {
                continuation.yield(initial)
            }
            continuation.onTermination = { [weak self] _ in
                Task { await self?.removeStreamContinuation(id) }
            }
        }
    }

    // MARK: - NWPathMonitor Lifecycle

    public func startMonitoring() {
        guard !isMonitoring else { return }
        isMonitoring = true

        let monitor = NWPathMonitor()
        self.pathMonitor = monitor
        monitor.pathUpdateHandler = { [weak self] path in
            let kind = Self.classifyPath(path)
            Task {
                await self?.handlePathChange(kind)
            }
        }
        monitor.start(queue: monitorQueue)
    }

    public func stopMonitoring() {
        isMonitoring = false
        resolveTask?.cancel()
        resolveTask = nil
        pathMonitor?.cancel()
        pathMonitor = nil
    }

    // MARK: - Resolution Strategy (SPEC 4.3)

    /// Triggers immediate endpoint resolution (e.g., on app launch, foreground return, or manual retry).
    /// Pass `interfaceOverride` in tests or when simulating Wi-Fi / 5G / Airplane transitions.
    @discardableResult
    public func resolveNow(interfaceOverride: NetworkInterfaceKind? = nil) async -> ResolvedEndpoint {
        resolveGeneration &+= 1
        let expectedGeneration = resolveGeneration
        let interface = interfaceOverride ?? currentInterface
        if let interfaceOverride {
            currentInterface = interfaceOverride
        }

        let resolved = await evaluateEndpoint(for: interface, config: configuration)
        if !Task.isCancelled && resolveGeneration == expectedGeneration {
            applyResolvedEndpoint(resolved)
        }
        return currentEndpoint
    }

    /// Creates a `WebDAVClient` bound to the currently active endpoint (LAN or WAN), or `nil` if offline.
    public func makeActiveWebDAVClient(
        transport: HTTPTransport = URLSessionHTTPTransport(),
        timeoutInterval: TimeInterval = 15.0
    ) -> WebDAVClient? {
        guard currentEndpoint.mode != .offline, let baseURL = currentEndpoint.activeBaseURL else {
            return nil
        }
        return WebDAVClient(
            baseURL: baseURL,
            rootPath: configuration.rootPath,
            username: configuration.username,
            password: configuration.password,
            timeoutInterval: timeoutInterval,
            transport: transport
        )
    }

    // MARK: - Private Implementation

    private func removeStreamContinuation(_ id: UUID) {
        streamContinuations.removeValue(forKey: id)
    }

    private func handlePathChange(_ newInterface: NetworkInterfaceKind) {
        currentInterface = newInterface
        resolveTask?.cancel()
        resolveTask = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            _ = await self.resolveNow(interfaceOverride: newInterface)
        }
    }

    private func evaluateEndpoint(
        for interface: NetworkInterfaceKind,
        config: EndpointConfiguration
    ) async -> ResolvedEndpoint {
        switch interface {
        case .none:
            return ResolvedEndpoint(
                mode: .offline,
                activeBaseURL: nil,
                interfaceKind: .none,
                diagnosticMessage: "无可用网络连接，已切换离线模式"
            )

        case .cellular:
            // Cellular: skip LAN probe completely and go straight to WAN (5s timeout)
            guard let wanURL = config.wanBaseURL else {
                return ResolvedEndpoint(
                    mode: .offline,
                    activeBaseURL: nil,
                    interfaceKind: .cellular,
                    diagnosticMessage: "蜂窝网络下未配置外网 WebDAV 地址，已切换离线模式"
                )
            }
            let wanOK = await prober.probe(
                baseURL: wanURL,
                rootPath: config.rootPath,
                username: config.username,
                password: config.password,
                timeout: config.wanTimeout
            )
            if wanOK {
                return ResolvedEndpoint(
                    mode: .wan,
                    activeBaseURL: wanURL,
                    interfaceKind: .cellular,
                    diagnosticMessage: "蜂窝网络直连外网 WebDAV"
                )
            }
            return ResolvedEndpoint(
                mode: .offline,
                activeBaseURL: nil,
                interfaceKind: .cellular,
                diagnosticMessage: "外网 WebDAV 连接失败，已切换离线模式"
            )

        case .wifi, .wired, .other:
            // Wi-Fi / Wired: try LAN first with 1.5s short timeout
            if let lanURL = config.lanBaseURL {
                let lanOK = await prober.probe(
                    baseURL: lanURL,
                    rootPath: config.rootPath,
                    username: config.username,
                    password: config.password,
                    timeout: config.lanTimeout
                )
                if Task.isCancelled {
                    return currentEndpoint
                }
                if lanOK {
                    return ResolvedEndpoint(
                        mode: .lan,
                        activeBaseURL: lanURL,
                        interfaceKind: interface,
                        diagnosticMessage: "已连接局域网 NAS"
                    )
                }
            }

            // Fallback to WAN with 5s timeout
            if !Task.isCancelled, let wanURL = config.wanBaseURL {
                let wanOK = await prober.probe(
                    baseURL: wanURL,
                    rootPath: config.rootPath,
                    username: config.username,
                    password: config.password,
                    timeout: config.wanTimeout
                )
                if Task.isCancelled {
                    return currentEndpoint
                }
                if wanOK {
                    return ResolvedEndpoint(
                        mode: .wan,
                        activeBaseURL: wanURL,
                        interfaceKind: interface,
                        diagnosticMessage: "内网不可达，已自动回退外网 WebDAV"
                    )
                }
            }

            return ResolvedEndpoint(
                mode: .offline,
                activeBaseURL: nil,
                interfaceKind: interface,
                diagnosticMessage: "内外网 NAS 均不可达，已切换离线模式"
            )
        }
    }

    private func applyResolvedEndpoint(_ resolved: ResolvedEndpoint) {
        let changed = (resolved.mode != currentEndpoint.mode)
            || (resolved.activeBaseURL != currentEndpoint.activeBaseURL)
        currentEndpoint = resolved

        guard changed else { return }
        for handler in callbacks.values {
            handler(resolved)
        }
        for continuation in streamContinuations.values {
            continuation.yield(resolved)
        }
    }

    private static func classifyPath(_ path: NWPath) -> NetworkInterfaceKind {
        guard path.status == .satisfied else {
            return .none
        }
        if path.usesInterfaceType(.wifi) {
            return .wifi
        }
        if path.usesInterfaceType(.wiredEthernet) {
            return .wired
        }
        if path.usesInterfaceType(.cellular) {
            return .cellular
        }
        return .other
    }
}
