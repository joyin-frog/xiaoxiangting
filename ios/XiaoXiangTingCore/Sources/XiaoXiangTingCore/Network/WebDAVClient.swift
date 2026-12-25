import Foundation
import CryptoKit

// MARK: - HTTP Transport Abstraction (Injectable for Unit Tests)

public protocol HTTPTransport: Sendable {
    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse)
    func download(for request: URLRequest, to destinationURL: URL) async throws -> (Int64, HTTPURLResponse)
}

public extension HTTPTransport {
    func download(for request: URLRequest, to destinationURL: URL) async throws -> (Int64, HTTPURLResponse) {
        let (data, response) = try await data(for: request)
        guard (200..<300).contains(response.statusCode) else {
            return (0, response)
        }
        try FileManager.default.createDirectory(
            at: destinationURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: destinationURL, options: [.atomic])
        return (Int64(data.count), response)
    }
}

public final class URLSessionHTTPTransport: HTTPTransport, @unchecked Sendable {
    public let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public convenience init(configuration: URLSessionConfiguration) {
        self.init(session: URLSession(configuration: configuration))
    }

    public func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw WebDAVError.invalidResponse
        }
        return (data, http)
    }

    public func download(for request: URLRequest, to destinationURL: URL) async throws -> (Int64, HTTPURLResponse) {
        let (tempURL, response) = try await session.download(for: request)
        defer { try? FileManager.default.removeItem(at: tempURL) }
        guard let http = response as? HTTPURLResponse else {
            throw WebDAVError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            return (0, http)
        }
        let fm = FileManager.default
        try fm.createDirectory(
            at: destinationURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if fm.fileExists(atPath: destinationURL.path) {
            _ = try fm.replaceItemAt(destinationURL, withItemAt: tempURL)
        } else {
            try fm.moveItem(at: tempURL, to: destinationURL)
        }
        let attrs = try? fm.attributesOfItem(atPath: destinationURL.path)
        let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        return (size, http)
    }
}

// MARK: - WebDAV Types & Errors

public struct WebDAVConfiguration: Sendable, Equatable, Hashable {
    public var baseURL: URL
    public var rootPath: String
    public var username: String?
    public var password: String?
    public var timeoutInterval: TimeInterval

    public init(
        baseURL: URL,
        rootPath: String = "/",
        username: String? = nil,
        password: String? = nil,
        timeoutInterval: TimeInterval = 15.0
    ) {
        self.baseURL = baseURL
        self.rootPath = NASMatcher.normalizePath(rootPath)
        self.username = username
        self.password = password
        self.timeoutInterval = timeoutInterval
    }
}

public struct WebDAVResource: Sendable, Equatable, Hashable {
    public var href: String
    public var relativePath: String
    public var isCollection: Bool
    public var contentLength: Int64
    public var lastModified: Date?
    public var etag: String?
    public var contentType: String?

    public init(
        href: String,
        relativePath: String,
        isCollection: Bool,
        contentLength: Int64 = 0,
        lastModified: Date? = nil,
        etag: String? = nil,
        contentType: String? = nil
    ) {
        self.href = href
        self.relativePath = relativePath
        self.isCollection = isCollection
        self.contentLength = max(0, contentLength)
        self.lastModified = lastModified
        self.etag = etag
        self.contentType = contentType
    }

    public func toWebDAVFileItem() -> WebDAVFileItem {
        WebDAVFileItem(
            relativePath: relativePath,
            isCollection: isCollection,
            fileSizeBytes: contentLength
        )
    }
}

public enum WebDAVError: Error, LocalizedError, Sendable, Equatable {
    case invalidURL(String)
    case authenticationFailed(statusCode: Int)
    case notFound(String)
    case httpError(statusCode: Int, message: String?)
    case networkError(String)
    case xmlParseFailed(String)
    case invalidResponse
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let url):
            return "WebDAV 地址格式无效：\(url)"
        case .authenticationFailed(let code):
            return "NAS 认证失败（HTTP \(code)），请检查账号密码及 WebDAV 权限"
        case .notFound(let path):
            return "未找到 NAS 路径：\(path)（HTTP 404），请确认根目录配置正确"
        case .httpError(let code, let message):
            if let message, !message.isEmpty {
                return "WebDAV 请求失败（HTTP \(code)）：\(message)"
            }
            return "WebDAV 请求失败（HTTP \(code)）"
        case .networkError(let detail):
            return "无法连接家庭 NAS：\(detail)"
        case .xmlParseFailed(let detail):
            return "解析 WebDAV 目录列表失败：\(detail)"
        case .invalidResponse:
            return "服务器返回了非 HTTP 响应，请确认地址指向 WebDAV 服务"
        case .cancelled:
            return "WebDAV 请求已取消"
        }
    }
}

// MARK: - WebDAV PROPFIND XML Parser

/// Pure Foundation XMLParser for WebDAV multistatus PROPFIND responses.
/// Namespace-agnostic (handles `D:`, `d:`, `dav:`, or default XML namespaces).
public final class WebDAVXMLParser: NSObject, XMLParserDelegate {
    private struct PropstatAccumulator {
        var statusText: String = ""
        var isCollection: Bool = false
        var contentLength: Int64? = nil
        var lastModified: Date? = nil
        var etag: String? = nil
        var contentType: String? = nil

        var isOK: Bool {
            let trimmed = statusText.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { return true }
            return trimmed.contains(" 200") || trimmed.hasPrefix("200")
        }
    }

    private struct ResponseAccumulator {
        var href: String = ""
        var propstats: [PropstatAccumulator] = []
    }

    private var responses: [ResponseAccumulator] = []
    private var currentResponse: ResponseAccumulator?
    private var currentPropstat: PropstatAccumulator?
    private var elementStack: [String] = []
    private var textBuffer: String = ""
    private var parseErrorMessage: String?

    private lazy var httpDateFormatters: [DateFormatter] = {
        let formats = [
            "EEE, dd MMM yyyy HH:mm:ss zzz",
            "EEEE, dd-MMM-yy HH:mm:ss zzz",
            "EEE MMM d HH:mm:ss yyyy"
        ]
        return formats.map { format in
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.timeZone = TimeZone(secondsFromGMT: 0)
            df.dateFormat = format
            return df
        }
    }()

    private lazy var isoDateFormatter: ISO8601DateFormatter = {
        ISO8601DateFormatter()
    }()

    public static func parseMultistatus(
        data: Data,
        baseURLPathPrefix: String = ""
    ) throws -> [WebDAVResource] {
        let delegate = WebDAVXMLParser()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = false
        parser.delegate = delegate

        guard parser.parse() else {
            let detail = delegate.parseErrorMessage
                ?? parser.parserError?.localizedDescription
                ?? "Unknown XML parse error"
            throw WebDAVError.xmlParseFailed(detail)
        }

        let normalizedPrefix = normalizePrefix(baseURLPathPrefix)
        return delegate.responses.compactMap { resp -> WebDAVResource? in
            let rawHref = resp.href.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawHref.isEmpty else { return nil }

            let okStats = resp.propstats.filter(\.isOK)
            let statsToUse = okStats.isEmpty ? resp.propstats : okStats

            var isCollection = false
            var contentLength: Int64 = 0
            var lastModified: Date? = nil
            var etag: String? = nil
            var contentType: String? = nil

            for ps in statsToUse {
                if ps.isCollection { isCollection = true }
                if let len = ps.contentLength { contentLength = len }
                if let lm = ps.lastModified { lastModified = lm }
                if let e = ps.etag { etag = e }
                if let ct = ps.contentType { contentType = ct }
            }

            let decodedPath = decodeHrefToRelativePath(rawHref, baseURLPathPrefix: normalizedPrefix)
            return WebDAVResource(
                href: rawHref,
                relativePath: decodedPath,
                isCollection: isCollection,
                contentLength: contentLength,
                lastModified: lastModified,
                etag: etag,
                contentType: contentType
            )
        }
    }

    // MARK: - XMLParserDelegate

    public func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let local = localElementName(elementName)
        elementStack.append(local)
        textBuffer = ""

        switch local {
        case "response":
            currentResponse = ResponseAccumulator()
        case "propstat":
            currentPropstat = PropstatAccumulator()
        case "collection":
            if elementStack.contains("resourcetype") {
                currentPropstat?.isCollection = true
            }
        default:
            break
        }
    }

    public func parser(_ parser: XMLParser, foundCharacters string: String) {
        textBuffer.append(string)
    }

    public func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        let local = localElementName(elementName)
        let text = textBuffer.trimmingCharacters(in: .whitespacesAndNewlines)

        switch local {
        case "href":
            // Only capture the response's direct <href>, not nested links inside <prop>
            if elementStack.count >= 2 && elementStack[elementStack.count - 2] == "response" {
                currentResponse?.href = text
            }
        case "status":
            if currentPropstat != nil {
                currentPropstat?.statusText = text
            }
        case "getcontentlength":
            if let len = Int64(text) {
                currentPropstat?.contentLength = max(0, len)
            }
        case "getlastmodified":
            if let date = parseHTTPDate(text) {
                currentPropstat?.lastModified = date
            }
        case "getetag":
            if !text.isEmpty {
                currentPropstat?.etag = text
            }
        case "getcontenttype":
            if !text.isEmpty {
                currentPropstat?.contentType = text
            }
        case "propstat":
            if let ps = currentPropstat {
                currentResponse?.propstats.append(ps)
                currentPropstat = nil
            }
        case "response":
            if let resp = currentResponse {
                responses.append(resp)
                currentResponse = nil
            }
        default:
            break
        }

        if !elementStack.isEmpty {
            elementStack.removeLast()
        }
        textBuffer = ""
    }

    public func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) {
        parseErrorMessage = parseError.localizedDescription
    }

    // MARK: - Path & Date Helpers

    private func localElementName(_ name: String) -> String {
        if let colon = name.lastIndex(of: ":") {
            return String(name[name.index(after: colon)...]).lowercased()
        }
        return name.lowercased()
    }

    private static func normalizePrefix(_ path: String) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "/" { return "" }
        let normalized = NASMatcher.normalizePath(trimmed)
        return normalized == "/" ? "" : normalized
    }

    private static func decodeHrefToRelativePath(_ rawHref: String, baseURLPathPrefix: String) -> String {
        var pathPart = rawHref
        if let schemeRange = rawHref.range(of: "://") {
            let afterScheme = rawHref[schemeRange.upperBound...]
            if let slashIdx = afterScheme.firstIndex(of: "/") {
                pathPart = String(afterScheme[slashIdx...])
            } else {
                pathPart = "/"
            }
        }
        if let queryIdx = pathPart.firstIndex(of: "?") {
            pathPart = String(pathPart[..<queryIdx])
        }
        if let fragIdx = pathPart.firstIndex(of: "#") {
            pathPart = String(pathPart[..<fragIdx])
        }

        let decoded = pathPart.removingPercentEncoding ?? pathPart
        var normalized = NASMatcher.normalizePath(decoded)

        if !baseURLPathPrefix.isEmpty {
            if normalized == baseURLPathPrefix {
                normalized = "/"
            } else if normalized.hasPrefix(baseURLPathPrefix + "/") {
                normalized = String(normalized.dropFirst(baseURLPathPrefix.count))
                if normalized.isEmpty { normalized = "/" }
            }
        }
        return normalized
    }

    private func parseHTTPDate(_ value: String) -> Date? {
        guard !value.isEmpty else { return nil }
        for df in httpDateFormatters {
            if let date = df.date(from: value) {
                return date
            }
        }
        return isoDateFormatter.date(from: value)
    }
}

// MARK: - WebDAV Client

public final class WebDAVClient: Sendable {
    public let configuration: WebDAVConfiguration
    public let transport: HTTPTransport

    public static let defaultPropfindBody: Data = {
        let xml = """
        <?xml version="1.0" encoding="utf-8" ?>
        <D:propfind xmlns:D="DAV:">
          <D:prop>
            <D:resourcetype/>
            <D:getcontentlength/>
            <D:getlastmodified/>
            <D:getetag/>
            <D:getcontenttype/>
          </D:prop>
        </D:propfind>
        """
        return Data(xml.utf8)
    }()

    public init(
        configuration: WebDAVConfiguration,
        transport: HTTPTransport = URLSessionHTTPTransport()
    ) {
        self.configuration = configuration
        self.transport = transport
    }

    public convenience init(
        baseURL: URL,
        rootPath: String = "/",
        username: String? = nil,
        password: String? = nil,
        timeoutInterval: TimeInterval = 15.0,
        transport: HTTPTransport = URLSessionHTTPTransport()
    ) {
        self.init(
            configuration: WebDAVConfiguration(
                baseURL: baseURL,
                rootPath: rootPath,
                username: username,
                password: password,
                timeoutInterval: timeoutInterval
            ),
            transport: transport
        )
    }

    // MARK: - URL & UTF-8 Percent Encoding

    /// Encodes a WebDAV path segment-by-segment using UTF-8 percent encoding,
    /// safely preserving `/` delimiters and handling Chinese/Unicode/space/symbol characters.
    public static func percentEncodePath(_ path: String, trailingSlash: Bool = false) -> String {
        let normalized = NASMatcher.normalizePath(path)
        if normalized == "/" {
            return "/"
        }
        // RFC 3986 pchar minus '%' so literal '%' is encoded and UTF-8 Chinese is percent-encoded.
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~!$&'()*+,;=:@")

        let segments = normalized.split(separator: "/").map { segment -> String in
            let raw = String(segment)
            return raw.addingPercentEncoding(withAllowedCharacters: allowed) ?? raw
        }
        var encoded = "/" + segments.joined(separator: "/")
        if trailingSlash && !encoded.hasSuffix("/") {
            encoded.append("/")
        }
        return encoded
    }

    /// Combines `baseURL` with a server-relative path, properly UTF-8 percent-encoding every segment.
    public static func buildURL(baseURL: URL, relativePath: String, isCollection: Bool = false) throws -> URL {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw WebDAVError.invalidURL(baseURL.absoluteString)
        }

        let basePath = components.path
        let cleanBase = (basePath.isEmpty || basePath == "/") ? "" : NASMatcher.normalizePath(basePath)
        let cleanRel = NASMatcher.normalizePath(relativePath)

        let combinedPath: String
        if cleanBase.isEmpty {
            combinedPath = cleanRel
        } else if cleanRel == "/" {
            combinedPath = cleanBase
        } else {
            combinedPath = cleanBase + cleanRel
        }

        components.percentEncodedPath = percentEncodePath(combinedPath, trailingSlash: isCollection)
        guard let url = components.url else {
            throw WebDAVError.invalidURL("\(baseURL.absoluteString)\(relativePath)")
        }
        return url
    }

    public func resourceURL(for relativePath: String, isCollection: Bool = false) throws -> URL {
        try Self.buildURL(baseURL: configuration.baseURL, relativePath: relativePath, isCollection: isCollection)
    }

    /// Returns Basic Auth headers for `AVURLAsset` HTTP streaming (`AVURLAssetHTTPHeaderFieldsKey`).
    public func authenticatedRequestHeaders() -> [String: String] {
        guard let header = basicAuthorizationHeader() else { return [:] }
        return ["Authorization": header]
    }

    // MARK: - WebDAV Operations

    /// Lightweight connectivity probe (PROPFIND Depth: 0 on configured rootPath; falls back to OPTIONS on 405).
    public func testConnection(timeout: TimeInterval? = nil) async throws {
        let effectiveTimeout = timeout ?? min(5.0, configuration.timeoutInterval)
        let url = try resourceURL(for: configuration.rootPath, isCollection: true)
        var req = makeRequest(url: url, method: "PROPFIND", timeout: effectiveTimeout)
        req.setValue("0", forHTTPHeaderField: "Depth")
        req.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.httpBody = Self.defaultPropfindBody

        let (_, http) = try await performRequest(req)
        if (200...299).contains(http.statusCode) || http.statusCode == 207 {
            return
        }
        if http.statusCode == 405 {
            let optReq = makeRequest(url: url, method: "OPTIONS", timeout: effectiveTimeout)
            let (_, optHTTP) = try await performRequest(optReq)
            try validateHTTPStatus(optHTTP, path: configuration.rootPath, allowedCodes: Set(200...299))
            return
        }
        try validateHTTPStatus(http, path: configuration.rootPath, allowedCodes: [200, 207])
    }

    /// Executes WebDAV `PROPFIND` at `path` with the given `depth` (0 or 1).
    public func propfind(
        path: String,
        depth: Int = 1,
        timeout: TimeInterval? = nil
    ) async throws -> [WebDAVResource] {
        let url = try resourceURL(for: path, isCollection: true)
        var req = makeRequest(url: url, method: "PROPFIND", timeout: timeout ?? configuration.timeoutInterval)
        req.setValue(String(depth), forHTTPHeaderField: "Depth")
        req.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.httpBody = Self.defaultPropfindBody

        let (data, http) = try await performRequest(req)
        try validateHTTPStatus(http, path: path, allowedCodes: [200, 207])

        let basePathPrefix = URLComponents(url: configuration.baseURL, resolvingAgainstBaseURL: false)?.path ?? ""
        return try WebDAVXMLParser.parseMultistatus(data: data, baseURLPathPrefix: basePathPrefix)
    }

    /// Executes HTTP `GET` with optional inclusive byte `range` (e.g. `0...65535`).
    public func get(
        path: String,
        range: ClosedRange<Int64>? = nil,
        timeout: TimeInterval? = nil
    ) async throws -> (data: Data, response: HTTPURLResponse) {
        let url = try resourceURL(for: path, isCollection: false)
        var req = makeRequest(url: url, method: "GET", timeout: timeout ?? configuration.timeoutInterval)
        if let range {
            req.setValue("bytes=\(range.lowerBound)-\(range.upperBound)", forHTTPHeaderField: "Range")
        }

        let (data, http) = try await performRequest(req)
        try validateHTTPStatus(http, path: path, allowedCodes: [200, 206])
        return (data, http)
    }

    /// Downloads a remote file by streaming directly to `destinationURL` without buffering the whole file in RAM.
    @discardableResult
    public func downloadFile(
        path: String,
        to destinationURL: URL,
        timeout: TimeInterval? = nil,
        onProgress: (@Sendable (_ bytesReceived: Int64, _ expectedBytes: Int64?) -> Void)? = nil
    ) async throws -> Int64 {
        let url = try resourceURL(for: path, isCollection: false)
        let req = makeRequest(url: url, method: "GET", timeout: timeout ?? max(60.0, configuration.timeoutInterval))
        let (written, response) = try await performDownload(req, to: destinationURL)
        do {
            try validateHTTPStatus(response, path: path, allowedCodes: [200, 206])
        } catch {
            try? FileManager.default.removeItem(at: destinationURL)
            throw error
        }
        let expected = response.expectedContentLength > 0 ? response.expectedContentLength : written
        onProgress?(written, expected)
        return written
    }

    /// Executes WebDAV `PUT` to upload or overwrite a file.
    public func put(
        path: String,
        data: Data,
        contentType: String = "application/octet-stream",
        timeout: TimeInterval? = nil
    ) async throws {
        let url = try resourceURL(for: path, isCollection: false)
        var req = makeRequest(url: url, method: "PUT", timeout: timeout ?? configuration.timeoutInterval)
        req.setValue(contentType, forHTTPHeaderField: "Content-Type")
        req.httpBody = data

        let (_, http) = try await performRequest(req)
        try validateHTTPStatus(http, path: path, allowedCodes: [200, 201, 204])
    }

    /// Executes WebDAV `MKCOL` to create a single collection directory.
    /// Treats `201 Created`, `200`, `204`, and `405 Method Not Allowed` (already exists) as success.
    public func mkcol(path: String, timeout: TimeInterval? = nil) async throws {
        let normalized = NASMatcher.normalizePath(path)
        guard normalized != "/" else { return }

        let url = try resourceURL(for: normalized, isCollection: true)
        let req = makeRequest(url: url, method: "MKCOL", timeout: timeout ?? configuration.timeoutInterval)
        let (_, http) = try await performRequest(req)
        // 405 is standard RFC 4918 when the collection already exists; some NAS return 301/409
        if http.statusCode == 405 || (200...299).contains(http.statusCode) {
            return
        }
        try validateHTTPStatus(http, path: normalized, allowedCodes: [200, 201, 204, 405])
    }

    /// Ensures every directory component along `path` exists by issuing `MKCOL` top-down.
    public func ensureDirectoryHierarchy(path: String, timeout: TimeInterval? = nil) async throws {
        let normalized = NASMatcher.normalizePath(path)
        let parts = normalized.split(separator: "/").map(String.init)
        guard !parts.isEmpty else { return }

        var current = ""
        for part in parts {
            current += "/\(part)"
            try await mkcol(path: current, timeout: timeout)
        }
    }

    /// Recursively scans `rootPath` (defaults to `configuration.rootPath`) via WebDAV `PROPFIND Depth: 1`.
    /// Strictly uses `isCollection` to recurse into folders (including folders whose names end with `.MP3`),
    /// returning `[WebDAVFileItem]` ready for `NASMatcher.reconcileScan`.
    public func scanRecursively(
        rootPath: String? = nil,
        maxDepth: Int = 12,
        ignoreHiddenPrefixes: [String] = [".", "@", "#"],
        onProgress: (@Sendable (_ foldersScanned: Int, _ filesFound: Int, _ currentPath: String) -> Void)? = nil
    ) async throws -> [WebDAVFileItem] {
        let startPath = NASMatcher.normalizePath(rootPath ?? configuration.rootPath)
        var queue: [(path: String, depth: Int)] = [(startPath, 0)]
        var visitedFolders: Set<String> = [startPath]
        var collectedItems: [WebDAVFileItem] = []
        var foldersScanned = 0
        var filesFound = 0

        while !queue.isEmpty {
            try Task.checkCancellation()
            let (currentFolder, depth) = queue.removeFirst()

            let resources = try await propfind(path: currentFolder, depth: 1)
            foldersScanned += 1

            for res in resources {
                let normPath = NASMatcher.normalizePath(res.relativePath)
                // Skip the directory itself returned in PROPFIND Depth: 1
                if normPath == currentFolder {
                    continue
                }

                // Skip hidden/system entries early to avoid scanning Synology @eaDir / #recycle
                let lastComponent = NASMatcher.extractFilename(from: normPath)
                if ignoreHiddenPrefixes.contains(where: { lastComponent.hasPrefix($0) }) {
                    continue
                }

                collectedItems.append(res.toWebDAVFileItem())

                if res.isCollection {
                    if depth < maxDepth && !visitedFolders.contains(normPath) {
                        visitedFolders.insert(normPath)
                        queue.append((normPath, depth + 1))
                    }
                } else {
                    filesFound += 1
                }
            }

            onProgress?(foldersScanned, filesFound, currentFolder)
        }

        return collectedItems
    }

    // MARK: - Private Request & Auth Helpers

    private func makeRequest(url: URL, method: String, timeout: TimeInterval) -> URLRequest {
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        req.httpMethod = method
        req.setValue("XiaoXiangTing/1.0", forHTTPHeaderField: "User-Agent")
        if let auth = basicAuthorizationHeader() {
            req.setValue(auth, forHTTPHeaderField: "Authorization")
        }
        return req
    }

    private func performRequest(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await transport.data(for: request)
            // Support Digest Auth challenge fallback when server rejects Basic with 401 + WWW-Authenticate: Digest
            if response.statusCode == 401,
               let rawChallenge = response.value(forHTTPHeaderField: "WWW-Authenticate"),
               let digestChallenge = Self.extractDigestChallenge(from: rawChallenge),
               let username = configuration.username, !username.isEmpty,
               let password = configuration.password,
               let digestHeader = Self.buildDigestAuthHeader(
                   challenge: digestChallenge,
                   method: request.httpMethod ?? "GET",
                   uri: Self.digestRequestURI(for: request.url),
                   username: username,
                   password: password
               ) {
                var retryReq = request
                retryReq.setValue(digestHeader, forHTTPHeaderField: "Authorization")
                return try await transport.data(for: retryReq)
            }
            return (data, response)
        } catch let err as WebDAVError {
            throw err
        } catch is CancellationError {
            throw WebDAVError.cancelled
        } catch let urlErr as URLError {
            if urlErr.code == .cancelled {
                throw WebDAVError.cancelled
            }
            throw WebDAVError.networkError(urlErr.localizedDescription)
        } catch {
            throw WebDAVError.networkError(error.localizedDescription)
        }
    }

    private func performDownload(_ request: URLRequest, to destinationURL: URL) async throws -> (Int64, HTTPURLResponse) {
        do {
            let (written, response) = try await transport.download(for: request, to: destinationURL)
            if response.statusCode == 401,
               let rawChallenge = response.value(forHTTPHeaderField: "WWW-Authenticate"),
               let digestChallenge = Self.extractDigestChallenge(from: rawChallenge),
               let username = configuration.username, !username.isEmpty,
               let password = configuration.password,
               let digestHeader = Self.buildDigestAuthHeader(
                   challenge: digestChallenge,
                   method: request.httpMethod ?? "GET",
                   uri: Self.digestRequestURI(for: request.url),
                   username: username,
                   password: password
               ) {
                var retryReq = request
                retryReq.setValue(digestHeader, forHTTPHeaderField: "Authorization")
                return try await transport.download(for: retryReq, to: destinationURL)
            }
            return (written, response)
        } catch let err as WebDAVError {
            throw err
        } catch is CancellationError {
            throw WebDAVError.cancelled
        } catch let urlErr as URLError {
            if urlErr.code == .cancelled {
                throw WebDAVError.cancelled
            }
            throw WebDAVError.networkError(urlErr.localizedDescription)
        } catch {
            throw WebDAVError.networkError(error.localizedDescription)
        }
    }

    private func validateHTTPStatus(
        _ response: HTTPURLResponse,
        path: String,
        allowedCodes: Set<Int>
    ) throws {
        if allowedCodes.contains(response.statusCode) {
            return
        }
        switch response.statusCode {
        case 401, 403:
            throw WebDAVError.authenticationFailed(statusCode: response.statusCode)
        case 404:
            throw WebDAVError.notFound(path)
        default:
            let msg = HTTPURLResponse.localizedString(forStatusCode: response.statusCode)
            throw WebDAVError.httpError(statusCode: response.statusCode, message: msg)
        }
    }

    private func basicAuthorizationHeader() -> String? {
        guard let username = configuration.username, !username.isEmpty else { return nil }
        let password = configuration.password ?? ""
        let raw = "\(username):\(password)"
        guard let data = raw.data(using: .utf8) else { return nil }
        return "Basic \(data.base64EncodedString())"
    }

    private static func digestRequestURI(for url: URL?) -> String {
        guard let url, let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return "/"
        }
        let path = comps.percentEncodedPath.isEmpty ? "/" : comps.percentEncodedPath
        if let query = comps.percentEncodedQuery, !query.isEmpty {
            return "\(path)?\(query)"
        }
        return path
    }

    private static func extractDigestChallenge(from header: String) -> String? {
        guard let range = header.range(of: "Digest ", options: .caseInsensitive) else {
            return nil
        }
        return String(header[range.lowerBound...])
    }

    // Minimal RFC 2617/7616 Digest Auth support for NAS servers requiring Digest
    private static func buildDigestAuthHeader(
        challenge: String,
        method: String,
        uri: String,
        username: String,
        password: String
    ) -> String? {
        let params = parseDigestChallenge(challenge)
        guard let realm = params["realm"], let nonce = params["nonce"] else { return nil }
        let algorithm = (params["algorithm"] ?? "MD5").uppercased()
        let qopRaw = params["qop"]
        let qop: String? = qopRaw?.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.first(where: { $0 == "auth" })
        let opaque = params["opaque"]

        func hashHex(_ input: String) -> String {
            let data = Data(input.utf8)
            if algorithm.hasPrefix("SHA-256") {
                return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            } else {
                return Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
            }
        }

        let ha1 = hashHex("\(username):\(realm):\(password)")
        let ha2 = hashHex("\(method):\(uri)")
        let cnonce = String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(16)).lowercased()
        let nc = "00000001"

        let responseHash: String
        if let qop {
            responseHash = hashHex("\(ha1):\(nonce):\(nc):\(cnonce):\(qop):\(ha2)")
        } else {
            responseHash = hashHex("\(ha1):\(nonce):\(ha2)")
        }

        var parts = [
            "username=\"\(username)\"",
            "realm=\"\(realm)\"",
            "nonce=\"\(nonce)\"",
            "uri=\"\(uri)\"",
            "response=\"\(responseHash)\""
        ]
        if let rawAlgo = params["algorithm"], !rawAlgo.isEmpty {
            parts.append("algorithm=\(rawAlgo)")
        }
        if let qop {
            parts.append("qop=\(qop)")
            parts.append("nc=\(nc)")
            parts.append("cnonce=\"\(cnonce)\"")
        }
        if let opaque {
            parts.append("opaque=\"\(opaque)\"")
        }
        return "Digest " + parts.joined(separator: ", ")
    }

    private static func parseDigestChallenge(_ header: String) -> [String: String] {
        var result: [String: String] = [:]
        let body = header.dropFirst("Digest ".count)
        let pattern = #"([a-zA-Z0-9_-]+)=(?:"([^"]*)"|([^,\s]+))"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return result }
        let str = String(body)
        let range = NSRange(str.startIndex..<str.endIndex, in: str)
        for match in regex.matches(in: str, range: range) {
            guard let kRange = Range(match.range(at: 1), in: str) else { continue }
            let key = String(str[kRange]).lowercased()
            if let vRange = Range(match.range(at: 2), in: str) {
                result[key] = String(str[vRange])
            } else if let vRange = Range(match.range(at: 3), in: str) {
                result[key] = String(str[vRange])
            }
        }
        return result
    }
}
