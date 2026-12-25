import Foundation

// MARK: - XiaoMusic Models & Errors

public struct XiaoMusicConfiguration: Codable, Sendable, Equatable, Hashable {
    public var baseURL: URL
    public var deviceId: String?
    public var username: String?
    public var password: String?
    public var timeoutInterval: TimeInterval

    public init(
        baseURL: URL,
        deviceId: String? = nil,
        username: String? = nil,
        password: String? = nil,
        timeoutInterval: TimeInterval = 5.0
    ) {
        self.baseURL = baseURL
        self.deviceId = deviceId
        self.username = username
        self.password = password
        self.timeoutInterval = timeoutInterval
    }
}

public struct XiaoMusicDevice: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: String
    public var name: String
    public var hardware: String?

    public init(id: String, name: String, hardware: String? = nil) {
        self.id = id
        self.name = name
        self.hardware = hardware
    }
}

public struct XiaoMusicConnectionResult: Sendable, Equatable {
    public var isReachable: Bool
    public var version: String?
    public var devices: [XiaoMusicDevice]
    public var message: String

    public init(
        isReachable: Bool,
        version: String? = nil,
        devices: [XiaoMusicDevice] = [],
        message: String
    ) {
        self.isReachable = isReachable
        self.version = version
        self.devices = devices
        self.message = message
    }
}

public struct XiaoMusicPushResult: Sendable, Equatable {
    public var pushedTracksCount: Int
    public var estimatedEvents: [EventRecord]
    public var message: String

    public init(
        pushedTracksCount: Int,
        estimatedEvents: [EventRecord],
        message: String
    ) {
        self.pushedTracksCount = pushedTracksCount
        self.estimatedEvents = estimatedEvents
        self.message = message
    }
}

public enum XiaoMusicError: Error, LocalizedError, Sendable, Equatable {
    case invalidURL(String)
    case authenticationFailed(statusCode: Int)
    case httpError(statusCode: Int, body: String?)
    case networkError(String)
    case emptyQueue

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let raw):
            return "小爱 XiaoMusic 地址无效：\(raw)"
        case .authenticationFailed(let code):
            return "XiaoMusic 认证失败（HTTP \(code)），请检查账号密码"
        case .httpError(let code, let body):
            if let body, !body.isEmpty {
                return "XiaoMusic 请求失败（HTTP \(code)）：\(body)"
            }
            return "XiaoMusic 请求失败（HTTP \(code)）"
        case .networkError(let detail):
            return "无法连接 XiaoMusic 服务：\(detail)"
        case .emptyQueue:
            return "没有可推送到小爱音箱的曲目"
        }
    }
}

// MARK: - XiaoMusicClient (V1.0 Lightweight Integration)

/// Lightweight XiaoMusic (`hanxi/xiaomusic`) HTTP client for V1.0:
/// - Connectivity test & device discovery (`/getsetting` / `/getversion`)
/// - Push a single track URL or today's queue URLs (`/playurl` / `/cmd`)
/// - Generates estimated `track_listened` events (`device_mode = "xiaomusic"`) based on track duration.
public final class XiaoMusicClient: Sendable {
    public static let defaultEstimatedDurationSec: Int = 180

    public let configuration: XiaoMusicConfiguration
    public let transport: HTTPTransport

    public init(
        configuration: XiaoMusicConfiguration,
        transport: HTTPTransport = URLSessionHTTPTransport()
    ) {
        self.configuration = configuration
        self.transport = transport
    }

    public convenience init(
        baseURL: URL,
        deviceId: String? = nil,
        username: String? = nil,
        password: String? = nil,
        timeoutInterval: TimeInterval = 5.0,
        transport: HTTPTransport = URLSessionHTTPTransport()
    ) {
        self.init(
            configuration: XiaoMusicConfiguration(
                baseURL: baseURL,
                deviceId: deviceId,
                username: username,
                password: password,
                timeoutInterval: timeoutInterval
            ),
            transport: transport
        )
    }

    // MARK: - Connectivity Test

    public func testConnection() async throws -> XiaoMusicConnectionResult {
        // Prefer /getsetting (returns devices & version in XiaoMusic); fallback to /getversion
        let settingURL = try endpointURL(path: "/getsetting", queryItems: [])
        let req = makeRequest(url: settingURL, method: "GET")

        do {
            let (data, http) = try await performRequest(req)
            if (200...299).contains(http.statusCode) {
                let parsed = parseSettingsResponse(data)
                let versionText = parsed.version.map { " (v\($0))" } ?? ""
                return XiaoMusicConnectionResult(
                    isReachable: true,
                    version: parsed.version,
                    devices: parsed.devices,
                    message: "已连接 XiaoMusic 服务\(versionText)"
                )
            }
            if http.statusCode == 401 || http.statusCode == 403 {
                throw XiaoMusicError.authenticationFailed(statusCode: http.statusCode)
            }
        } catch let err as XiaoMusicError {
            if case .authenticationFailed = err { throw err }
        }

        // Fallback probe: /getversion
        let versionURL = try endpointURL(path: "/getversion", queryItems: [])
        let verReq = makeRequest(url: versionURL, method: "GET")
        let (data, http) = try await performRequest(verReq)
        try validateStatus(http, data: data)
        let version = parseVersionResponse(data)
        return XiaoMusicConnectionResult(
            isReachable: true,
            version: version,
            devices: [],
            message: version.map { "已连接 XiaoMusic 服务 (v\($0))" } ?? "已连接 XiaoMusic 服务"
        )
    }

    // MARK: - Push Track / Queue

    /// Pushes a single track's streaming URL to XiaoMusic via `/playurl` and returns an estimated `track_listened` event.
    public func pushTrack(
        _ track: TrackRecord,
        streamURL: URL,
        sourceType: PlaybackSourceType,
        logicalDate: String,
        localDeviceId: String,
        activeStageId: String? = nil,
        profileId: String = EventRecord.defaultProfileId,
        estimatedDurationSec: Int? = nil,
        createdAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) async throws -> XiaoMusicPushResult {
        try await sendPlayURL(streamURL)

        let event = Self.makeEstimatedTrackListenedEvent(
            track: track,
            sourceType: sourceType,
            logicalDate: logicalDate,
            localDeviceId: localDeviceId,
            activeStageId: activeStageId,
            profileId: profileId,
            estimatedDurationSec: estimatedDurationSec,
            createdAt: createdAt
        )

        return XiaoMusicPushResult(
            pushedTracksCount: 1,
            estimatedEvents: [event],
            message: "已推送《\(track.displayTitle)》至小爱音箱播放"
        )
    }

    /// Pushes a queue of tracks (e.g., today's review queue) to XiaoMusic.
    /// Plays the first track immediately via `/playurl` and optionally notifies the server of remaining URLs,
    /// generating estimated `track_listened` events for the pushed queue.
    public func pushQueue(
        _ items: [(track: TrackRecord, streamURL: URL)],
        sourceType: PlaybackSourceType = .daily,
        logicalDate: String,
        localDeviceId: String,
        activeStageId: String? = nil,
        profileId: String = EventRecord.defaultProfileId,
        createdAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) async throws -> XiaoMusicPushResult {
        guard !items.isEmpty else {
            throw XiaoMusicError.emptyQueue
        }

        // Push the lead track immediately via /playurl
        try await sendPlayURL(items[0].streamURL)

        // If there are additional tracks in the queue, best-effort post the playlist payload to /playurl or /cmd
        if items.count > 1 {
            let urls = items.map { $0.streamURL.absoluteString }
            let payload: [String: Any] = [
                "did": configuration.deviceId ?? "",
                "urls": urls
            ]
            if let body = try? JSONSerialization.data(withJSONObject: payload),
               let queueURL = try? endpointURL(path: "/playplaylist", queryItems: []) {
                var req = makeRequest(url: queueURL, method: "POST")
                req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
                req.httpBody = body
                // Best-effort: older XiaoMusic versions may not implement /playplaylist
                _ = try? await performRequest(req)
            }
        }

        var events: [EventRecord] = []
        var timestampCursor = createdAt
        for item in items {
            let ev = Self.makeEstimatedTrackListenedEvent(
                track: item.track,
                sourceType: sourceType,
                logicalDate: logicalDate,
                localDeviceId: localDeviceId,
                activeStageId: activeStageId,
                profileId: profileId,
                createdAt: timestampCursor
            )
            events.append(ev)
            timestampCursor += 1
        }

        return XiaoMusicPushResult(
            pushedTracksCount: items.count,
            estimatedEvents: events,
            message: "已推送 \(items.count) 首曲目至小爱音箱播放"
        )
    }

    /// Sends a stop/pause command to XiaoMusic (`/cmd`).
    public func stopPlayback() async throws {
        let url = try endpointURL(path: "/cmd", queryItems: [])
        var req = makeRequest(url: url, method: "POST")
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        let body: [String: String] = [
            "did": configuration.deviceId ?? "",
            "cmd": "关机"
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, http) = try await performRequest(req)
        try validateStatus(http, data: data)
    }

    // MARK: - Estimated Event Factory

    /// Creates a standard `track_listened` event (`device_mode: .xiaomusic`) from a track's duration.
    public static func makeEstimatedTrackListenedEvent(
        track: TrackRecord,
        sourceType: PlaybackSourceType,
        logicalDate: String,
        localDeviceId: String,
        activeStageId: String? = nil,
        profileId: String = EventRecord.defaultProfileId,
        estimatedDurationSec: Int? = nil,
        createdAt: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) -> EventRecord {
        let effectiveSec = max(1, estimatedDurationSec ?? (track.durationSec > 0 ? track.durationSec : defaultEstimatedDurationSec))
        let resolvedStageId = (track.stageId == "stage-extra" ? (activeStageId ?? track.stageId) : track.stageId)
        let payload = TrackListenedPayload(
            trackId: track.id,
            stageId: resolvedStageId,
            seriesId: track.seriesId,
            effectiveSec: effectiveSec,
            completionRatio: 1.0,
            sourceType: sourceType,
            deviceMode: .xiaomusic
        )
        return EventRecord(
            profileId: profileId,
            deviceId: localDeviceId,
            logicalDate: logicalDate,
            createdAt: createdAt,
            payload: .trackListened(payload)
        )
    }

    // MARK: - Private HTTP Helpers

    private func sendPlayURL(_ streamURL: URL) async throws {
        var queryItems = [URLQueryItem(name: "url", value: streamURL.absoluteString)]
        if let did = configuration.deviceId, !did.isEmpty {
            queryItems.append(URLQueryItem(name: "did", value: did))
        }
        let url = try endpointURL(path: "/playurl", queryItems: queryItems)
        let req = makeRequest(url: url, method: "GET")
        let (data, http) = try await performRequest(req)
        try validateStatus(http, data: data)
    }

    private func endpointURL(path: String, queryItems: [URLQueryItem]) throws -> URL {
        guard var components = URLComponents(url: configuration.baseURL, resolvingAgainstBaseURL: false) else {
            throw XiaoMusicError.invalidURL(configuration.baseURL.absoluteString)
        }
        let existingPath = components.path == "/" ? "" : components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let suffix = path.hasPrefix("/") ? path : "/\(path)"
        components.path = existingPath.isEmpty ? suffix : "/\(existingPath)\(suffix)"
        if !queryItems.isEmpty {
            components.queryItems = queryItems
        }
        guard let url = components.url else {
            throw XiaoMusicError.invalidURL("\(configuration.baseURL.absoluteString)\(path)")
        }
        return url
    }

    private func makeRequest(url: URL, method: String) -> URLRequest {
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: configuration.timeoutInterval)
        req.httpMethod = method
        req.setValue("XiaoXiangTing/1.0", forHTTPHeaderField: "User-Agent")
        if let username = configuration.username, !username.isEmpty {
            let password = configuration.password ?? ""
            if let data = "\(username):\(password)".data(using: .utf8) {
                req.setValue("Basic \(data.base64EncodedString())", forHTTPHeaderField: "Authorization")
            }
        }
        return req
    }

    private func performRequest(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            return try await transport.data(for: request)
        } catch let err as XiaoMusicError {
            throw err
        } catch {
            throw XiaoMusicError.networkError(error.localizedDescription)
        }
    }

    private func validateStatus(_ response: HTTPURLResponse, data: Data) throws {
        if (200...299).contains(response.statusCode) {
            return
        }
        if response.statusCode == 401 || response.statusCode == 403 {
            throw XiaoMusicError.authenticationFailed(statusCode: response.statusCode)
        }
        let body = String(data: data, encoding: .utf8)
        throw XiaoMusicError.httpError(statusCode: response.statusCode, body: body)
    }

    private func parseSettingsResponse(_ data: Data) -> (version: String?, devices: [XiaoMusicDevice]) {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return (nil, [])
        }
        let version = json["version"] as? String
        var devices: [XiaoMusicDevice] = []
        if let devicesMap = json["devices"] as? [String: Any] {
            for (did, rawVal) in devicesMap {
                if let dict = rawVal as? [String: Any] {
                    let name = (dict["name"] as? String) ?? did
                    let hw = dict["hardware"] as? String
                    devices.append(XiaoMusicDevice(id: did, name: name, hardware: hw))
                }
            }
        }
        devices.sort { $0.name < $1.name }
        return (version, devices)
    }

    private func parseVersionResponse(_ data: Data) -> String? {
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let version = json["version"] as? String {
            return version
        }
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
