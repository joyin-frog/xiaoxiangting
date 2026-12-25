import Foundation

// MARK: - Baidu Pan Official OpenAPI Models

public struct BaiduPanUserInfo: Codable, Sendable, Equatable, Hashable {
    public var uk: Int64
    public var baiduName: String
    public var netdiskName: String
    public var vipType: Int

    public init(uk: Int64, baiduName: String, netdiskName: String, vipType: Int) {
        self.uk = uk
        self.baiduName = baiduName
        self.netdiskName = netdiskName
        self.vipType = vipType
    }

    public var displayName: String {
        if !netdiskName.isEmpty { return netdiskName }
        if !baiduName.isEmpty { return baiduName }
        return "百度网盘用户"
    }

    /// 0 = normal user, 1 = VIP, 2 = SVIP
    public var isVIP: Bool {
        vipType >= 1
    }

    enum CodingKeys: String, CodingKey {
        case uk
        case baiduName = "baidu_name"
        case netdiskName = "netdisk_name"
        case vipType = "vip_type"
    }
}

public struct BaiduPanFileItem: Codable, Sendable, Equatable, Hashable, Identifiable {
    public var id: UInt64 { fsId }
    public var fsId: UInt64
    public var path: String
    public var serverFilename: String
    public var size: Int64
    public var isDir: Bool

    public init(
        fsId: UInt64,
        path: String,
        serverFilename: String,
        size: Int64 = 0,
        isDir: Bool = false
    ) {
        self.fsId = fsId
        self.path = path
        self.serverFilename = serverFilename
        self.size = size
        self.isDir = isDir
    }
}

public struct BaiduPanOAuthResult: Sendable, Equatable {
    public var accessToken: String
    public var expiresIn: Int?
    public var scope: String?
    public var state: String?

    public init(accessToken: String, expiresIn: Int? = nil, scope: String? = nil, state: String? = nil) {
        self.accessToken = accessToken
        self.expiresIn = expiresIn
        self.scope = scope
        self.state = state
    }
}

public enum BaiduPanError: Error, LocalizedError, Sendable, Equatable {
    case missingAppKey
    case missingAccessToken
    case invalidCallback(String)
    case apiError(errno: Int, message: String)
    case invalidResponse
    case downloadLinkUnavailable

    public var errorDescription: String? {
        switch self {
        case .missingAppKey:
            return "请先填写百度网盘开放平台 AppKey"
        case .missingAccessToken:
            return "百度网盘未授权或登录已过期，请重新登录"
        case .invalidCallback(let detail):
            return "百度网盘授权回调无效：\(detail)"
        case .apiError(let errno, let message):
            if errno == -6 || errno == 111 {
                return "百度网盘登录已过期，请重新授权登录"
            }
            return "百度网盘接口返回异常（\(errno)）：\(message)"
        case .invalidResponse:
            return "百度网盘返回数据格式无法解析"
        case .downloadLinkUnavailable:
            return "暂未获取到该音频的播放地址，请稍后重试"
        }
    }
}

// MARK: - BaiduPanClient (Official OpenAPI: pan.baidu.com/rest/2.0/xpan)

/// Official Baidu Netdisk OpenAPI client supporting OAuth 2.0 login, directory browsing,
/// recursive audio library indexing (reusing `NASMatcher`), and authenticated dlink streaming/caching.
public final class BaiduPanClient: Sendable {
    public static let defaultRedirectURI = "xiaoxiangting://oauth/baidu"
    public static let requiredUserAgent = "pan.baidu.com"

    public let transport: HTTPTransport
    public let timeoutInterval: TimeInterval

    public init(
        transport: HTTPTransport = URLSessionHTTPTransport(),
        timeoutInterval: TimeInterval = 12.0
    ) {
        self.transport = transport
        self.timeoutInterval = timeoutInterval
    }

    // MARK: - OAuth 2.0 URL & Callback Parser

    public static func authorizationURL(
        appKey: String,
        redirectURI: String = BaiduPanClient.defaultRedirectURI,
        state: String = UUID().uuidString.prefix(8).lowercased()
    ) -> URL? {
        let trimmed = appKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var comps = URLComponents(string: "https://openapi.baidu.com/oauth/2.0/authorize")
        comps?.queryItems = [
            URLQueryItem(name: "response_type", value: "token"),
            URLQueryItem(name: "client_id", value: trimmed),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "scope", value: "basic,netdisk"),
            URLQueryItem(name: "display", value: "mobile"),
            URLQueryItem(name: "state", value: state)
        ]
        return comps?.url
    }

    public static func parseOAuthCallback(url: URL) throws -> BaiduPanOAuthResult {
        var params: [String: String] = [:]

        if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            for item in comps.queryItems ?? [] {
                if let val = item.value {
                    params[item.name] = val
                }
            }
            if let fragment = comps.fragment, !fragment.isEmpty {
                var fragComps = URLComponents()
                fragComps.query = fragment
                for item in fragComps.queryItems ?? [] {
                    if let val = item.value {
                        params[item.name] = val
                    }
                }
            }
        }

        if let err = params["error"], !err.isEmpty {
            let desc = params["error_description"] ?? err
            throw BaiduPanError.invalidCallback(desc)
        }

        guard let token = params["access_token"], !token.isEmpty else {
            throw BaiduPanError.invalidCallback("未返回 access_token")
        }

        return BaiduPanOAuthResult(
            accessToken: token,
            expiresIn: params["expires_in"].flatMap(Int.init),
            scope: params["scope"],
            state: params["state"]
        )
    }

    // MARK: - User Info

    public func fetchUserInfo(accessToken: String) async throws -> BaiduPanUserInfo {
        guard !accessToken.isEmpty else { throw BaiduPanError.missingAccessToken }
        var comps = URLComponents(string: "https://pan.baidu.com/rest/2.0/xpan/nas")!
        comps.queryItems = [
            URLQueryItem(name: "method", value: "uinfo"),
            URLQueryItem(name: "access_token", value: accessToken)
        ]
        let data = try await sendGET(url: comps.url!)
        let obj = try parseJSONObject(data)
        try validateErrno(obj)

        let uk = (obj["uk"] as? NSNumber)?.int64Value ?? 0
        let baiduName = obj["baidu_name"] as? String ?? ""
        let netdiskName = obj["netdisk_name"] as? String ?? ""
        let vipType = (obj["vip_type"] as? NSNumber)?.intValue ?? 0
        return BaiduPanUserInfo(uk: uk, baiduName: baiduName, netdiskName: netdiskName, vipType: vipType)
    }

    // MARK: - Browse Single Directory

    public func listDirectory(
        path: String,
        accessToken: String,
        start: Int = 0,
        limit: Int = 200
    ) async throws -> [BaiduPanFileItem] {
        guard !accessToken.isEmpty else { throw BaiduPanError.missingAccessToken }
        let normalizedDir = NASMatcher.normalizePath(path)
        var comps = URLComponents(string: "https://pan.baidu.com/rest/2.0/xpan/file")!
        comps.queryItems = [
            URLQueryItem(name: "method", value: "list"),
            URLQueryItem(name: "access_token", value: accessToken),
            URLQueryItem(name: "dir", value: normalizedDir),
            URLQueryItem(name: "order", value: "name"),
            URLQueryItem(name: "start", value: "\(start)"),
            URLQueryItem(name: "limit", value: "\(limit)")
        ]

        let data = try await sendGET(url: comps.url!)
        let obj = try parseJSONObject(data)
        try validateErrno(obj)

        let rawList = obj["list"] as? [[String: Any]] ?? []
        return rawList.compactMap(parseFileItem)
    }

    // MARK: - Recursive Audio Scan (listall)

    public func scanAudioRecursively(
        rootPath: String,
        accessToken: String,
        onProgress: (@Sendable (_ scannedCount: Int) -> Void)? = nil
    ) async throws -> [BaiduPanFileItem] {
        guard !accessToken.isEmpty else { throw BaiduPanError.missingAccessToken }
        let normalizedRoot = NASMatcher.normalizePath(rootPath)
        var cursor = 0
        var hasMore = true
        var results: [BaiduPanFileItem] = []

        while hasMore {
            var comps = URLComponents(string: "https://pan.baidu.com/rest/2.0/xpan/file")!
            comps.queryItems = [
                URLQueryItem(name: "method", value: "listall"),
                URLQueryItem(name: "access_token", value: accessToken),
                URLQueryItem(name: "path", value: normalizedRoot),
                URLQueryItem(name: "recursion", value: "1"),
                URLQueryItem(name: "start", value: "\(cursor)"),
                URLQueryItem(name: "limit", value: "1000")
            ]

            let data = try await sendGET(url: comps.url!)
            let obj = try parseJSONObject(data)
            try validateErrno(obj)

            let rawList = obj["list"] as? [[String: Any]] ?? []
            for dict in rawList {
                if let item = parseFileItem(dict), !item.isDir {
                    results.append(item)
                }
            }
            onProgress?(results.count)

            let moreFlag = (obj["has_more"] as? NSNumber)?.intValue ?? 0
            let nextCursor = (obj["cursor"] as? NSNumber)?.intValue ?? (cursor + rawList.count)
            hasMore = (moreFlag == 1) && !rawList.isEmpty && nextCursor > cursor
            cursor = nextCursor
        }

        return results
    }

    // MARK: - Resolve Authenticated Stream / Download URL

    public func resolveDownloadLink(
        fsId: UInt64,
        accessToken: String
    ) async throws -> (url: URL, headers: [String: String]) {
        guard !accessToken.isEmpty else { throw BaiduPanError.missingAccessToken }
        var comps = URLComponents(string: "https://pan.baidu.com/rest/2.0/xpan/multimedia")!
        comps.queryItems = [
            URLQueryItem(name: "method", value: "filemetas"),
            URLQueryItem(name: "access_token", value: accessToken),
            URLQueryItem(name: "fsids", value: "[\(fsId)]"),
            URLQueryItem(name: "dlink", value: "1")
        ]

        let data = try await sendGET(url: comps.url!)
        let obj = try parseJSONObject(data)
        try validateErrno(obj)

        guard let list = obj["list"] as? [[String: Any]],
              let first = list.first,
              let rawDlink = first["dlink"] as? String,
              !rawDlink.isEmpty,
              var dlinkComps = URLComponents(string: rawDlink) else {
            throw BaiduPanError.downloadLinkUnavailable
        }

        var items = dlinkComps.queryItems ?? []
        items.append(URLQueryItem(name: "access_token", value: accessToken))
        dlinkComps.queryItems = items

        guard let finalURL = dlinkComps.url else {
            throw BaiduPanError.downloadLinkUnavailable
        }
        return (url: finalURL, headers: ["User-Agent": Self.requiredUserAgent])
    }

    public func downloadFile(
        fsId: UInt64,
        accessToken: String,
        to destinationURL: URL
    ) async throws -> Int64 {
        let resolved = try await resolveDownloadLink(fsId: fsId, accessToken: accessToken)
        var req = URLRequest(url: resolved.url, timeoutInterval: max(30, timeoutInterval))
        req.httpMethod = "GET"
        for (k, v) in resolved.headers {
            req.setValue(v, forHTTPHeaderField: k)
        }
        let (written, response) = try await transport.download(for: req, to: destinationURL)
        guard (200..<300).contains(response.statusCode) else {
            try? FileManager.default.removeItem(at: destinationURL)
            throw BaiduPanError.apiError(errno: response.statusCode, message: "下载音频失败")
        }
        let contentType = response.value(forHTTPHeaderField: "Content-Type")?.lowercased() ?? ""
        if contentType.contains("application/json") || contentType.contains("text/json") || written < 4096 {
            if let smallData = try? Data(contentsOf: destinationURL),
               smallData.first == UInt8(ascii: "{"),
               let json = try? JSONSerialization.jsonObject(with: smallData) as? [String: Any],
               let errno = json["errno"] as? Int, errno != 0 {
                try? FileManager.default.removeItem(at: destinationURL)
                let errmsg = (json["errmsg"] as? String) ?? "下载链接已失效或受限"
                throw BaiduPanError.apiError(errno: errno, message: errmsg)
            }
        }
        return written
    }

    // MARK: - Reconcile Baidu Pan Files via Shared NASMatcher

    public static func reconcileScan(
        existingTracks: [TrackRecord],
        baiduItems: [BaiduPanFileItem],
        matcher: NASMatcher,
        folderBindings: [FolderBinding] = [],
        nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)
    ) -> ScanReconcileResult {
        let existingBaidu = existingTracks.filter { $0.sourceKind == .baiduPan }
        var fsIdByNormalizedPath: [String: UInt64] = [:]
        let proxyItems: [WebDAVFileItem] = baiduItems.map { item in
            let norm = NASMatcher.normalizePath(item.path)
            fsIdByNormalizedPath[norm] = item.fsId
            return WebDAVFileItem(
                relativePath: norm,
                isCollection: item.isDir,
                fileSizeBytes: item.size
            )
        }

        var reconciled = matcher.reconcileScan(
            existingTracks: existingBaidu,
            scannedItems: proxyItems,
            folderBindings: folderBindings,
            nowMs: nowMs
        )

        reconciled.tracks = reconciled.tracks.map { track in
            var copy = track
            copy.sourceKind = .baiduPan
            let norm = NASMatcher.normalizePath(track.relativePath)
            if let fsId = fsIdByNormalizedPath[norm] {
                copy.remoteFileId = "\(fsId)"
            }
            return copy
        }
        return reconciled
    }

    // MARK: - Private JSON & HTTP Helpers

    private func sendGET(url: URL) async throws -> Data {
        var req = URLRequest(url: url, timeoutInterval: timeoutInterval)
        req.httpMethod = "GET"
        req.setValue(Self.requiredUserAgent, forHTTPHeaderField: "User-Agent")
        let (data, response) = try await transport.data(for: req)
        guard (200..<300).contains(response.statusCode) else {
            throw BaiduPanError.apiError(errno: response.statusCode, message: "HTTP \(response.statusCode)")
        }
        return data
    }

    private func parseJSONObject(_ data: Data) throws -> [String: Any] {
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw BaiduPanError.invalidResponse
        }
        return obj
    }

    private func validateErrno(_ obj: [String: Any]) throws {
        if let errno = (obj["errno"] as? NSNumber)?.intValue, errno != 0 {
            let msg = (obj["errmsg"] as? String) ?? (obj["show_msg"] as? String) ?? "未知错误"
            throw BaiduPanError.apiError(errno: errno, message: msg)
        }
    }

    private func parseFileItem(_ dict: [String: Any]) -> BaiduPanFileItem? {
        guard let fsId = (dict["fs_id"] as? NSNumber)?.uint64Value,
              let path = dict["path"] as? String else {
            return nil
        }
        let name = (dict["server_filename"] as? String) ?? (path as NSString).lastPathComponent
        let size = (dict["size"] as? NSNumber)?.int64Value ?? 0
        let isDir = ((dict["isdir"] as? NSNumber)?.intValue ?? 0) == 1
        return BaiduPanFileItem(
            fsId: fsId,
            path: path,
            serverFilename: name,
            size: size,
            isDir: isDir
        )
    }
}
