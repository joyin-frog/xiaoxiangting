import Foundation
import Security

// MARK: - Keychain Accounts & Credential Models

public enum KeychainAccount: Sendable, Equatable, Hashable {
    case webdavPassword
    case xiaoMusicPassword
    case baiduPanAccessToken
    case baiduPanRefreshToken
    case custom(String)

    public var rawKey: String {
        switch self {
        case .webdavPassword:
            return "webdav_password"
        case .xiaoMusicPassword:
            return "xiaomusic_password"
        case .baiduPanAccessToken:
            return "baidupan_access_token"
        case .baiduPanRefreshToken:
            return "baidupan_refresh_token"
        case .custom(let key):
            return key
        }
    }
}

public struct WebDAVCredentials: Codable, Sendable, Equatable, Hashable {
    public var username: String
    public var password: String

    public init(username: String, password: String) {
        self.username = username
        self.password = password
    }
}

public struct XiaoMusicCredentials: Codable, Sendable, Equatable, Hashable {
    public var username: String
    public var password: String

    public init(username: String, password: String) {
        self.username = username
        self.password = password
    }
}

// MARK: - Errors & Protocol

public enum KeychainError: Error, LocalizedError, Sendable, Equatable {
    case unexpectedStatus(OSStatus)
    case invalidData

    public var errorDescription: String? {
        switch self {
        case .unexpectedStatus(let status):
            return "钥匙串访问失败 (OSStatus: \(status))"
        case .invalidData:
            return "钥匙串数据格式无效"
        }
    }
}

public protocol CredentialStoring: Sendable {
    func save(_ value: String, for account: KeychainAccount) throws
    func read(for account: KeychainAccount) throws -> String?
    func delete(for account: KeychainAccount) throws
}

public extension CredentialStoring {
    func saveWebDAVPassword(_ password: String) throws {
        try save(password, for: .webdavPassword)
    }

    func readWebDAVPassword() throws -> String? {
        try read(for: .webdavPassword)
    }

    func deleteWebDAVPassword() throws {
        try delete(for: .webdavPassword)
    }

    func saveXiaoMusicPassword(_ password: String) throws {
        try save(password, for: .xiaoMusicPassword)
    }

    func readXiaoMusicPassword() throws -> String? {
        try read(for: .xiaoMusicPassword)
    }

    func deleteXiaoMusicPassword() throws {
        try delete(for: .xiaoMusicPassword)
    }

    func saveBaiduPanAccessToken(_ token: String) throws {
        try save(token, for: .baiduPanAccessToken)
    }

    func readBaiduPanAccessToken() throws -> String? {
        try read(for: .baiduPanAccessToken)
    }

    func deleteBaiduPanAccessToken() throws {
        try delete(for: .baiduPanAccessToken)
    }

    func saveBaiduPanRefreshToken(_ token: String) throws {
        try save(token, for: .baiduPanRefreshToken)
    }

    func readBaiduPanRefreshToken() throws -> String? {
        try read(for: .baiduPanRefreshToken)
    }

    func deleteBaiduPanRefreshToken() throws {
        try delete(for: .baiduPanRefreshToken)
    }
}

// MARK: - In-Memory Mock Store (for macOS Tests & Previews)

public final class InMemoryKeychainStore: CredentialStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [String: String] = [:]

    public init(initialValues: [KeychainAccount: String] = [:]) {
        for (k, v) in initialValues {
            storage[k.rawKey] = v
        }
    }

    public func save(_ value: String, for account: KeychainAccount) throws {
        lock.lock()
        defer { lock.unlock() }
        storage[account.rawKey] = value
    }

    public func read(for account: KeychainAccount) throws -> String? {
        lock.lock()
        defer { lock.unlock() }
        return storage[account.rawKey]
    }

    public func delete(for account: KeychainAccount) throws {
        lock.lock()
        defer { lock.unlock() }
        storage.removeValue(forKey: account.rawKey)
    }

    public func clearAll() {
        lock.lock()
        defer { lock.unlock() }
        storage.removeAll()
    }
}

// MARK: - System Security.framework Keychain Store

/// Securely reads and writes WebDAV and XiaoMusic credentials via Security.framework.
/// Automatically falls back to thread-safe in-memory storage when running under XCTest
/// or macOS sandboxed environments without keychain entitlements.
public final class KeychainStore: CredentialStoring, @unchecked Sendable {
    public static let defaultService = "com.xiaoxiangting.credentials"

    public let service: String
    public let allowMemoryFallback: Bool
    private let forceInMemory: Bool
    private let memoryFallback: InMemoryKeychainStore

    public init(
        service: String = KeychainStore.defaultService,
        useInMemoryFallback: Bool? = nil,
        allowMemoryFallback: Bool = true
    ) {
        self.service = service
        self.allowMemoryFallback = allowMemoryFallback
        if let explicit = useInMemoryFallback {
            self.forceInMemory = explicit
        } else {
            self.forceInMemory = Self.isRunningInTestEnvironment()
        }
        self.memoryFallback = InMemoryKeychainStore()
    }

    public func save(_ value: String, for account: KeychainAccount) throws {
        if forceInMemory {
            try memoryFallback.save(value, for: account)
            return
        }

        guard let encoded = value.data(using: .utf8) else {
            throw KeychainError.invalidData
        }

        let query = baseQuery(for: account)
        let attributesToUpdate: [String: Any] = [
            kSecValueData as String: encoded
        ]

        let updateStatus = SecItemUpdate(query as CFDictionary, attributesToUpdate as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }

        if updateStatus == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = encoded
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            if addStatus == errSecSuccess {
                return
            }
            if allowMemoryFallback && Self.shouldFallbackToMemory(status: addStatus) {
                try memoryFallback.save(value, for: account)
                return
            }
            throw KeychainError.unexpectedStatus(addStatus)
        }

        if allowMemoryFallback && Self.shouldFallbackToMemory(status: updateStatus) {
            try memoryFallback.save(value, for: account)
            return
        }
        throw KeychainError.unexpectedStatus(updateStatus)
    }

    public func read(for account: KeychainAccount) throws -> String? {
        if forceInMemory {
            return try memoryFallback.read(for: account)
        }

        var query = baseQuery(for: account)
        query[kSecReturnData as String] = kCFBooleanTrue
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)

        if status == errSecItemNotFound {
            return allowMemoryFallback ? try memoryFallback.read(for: account) : nil
        }

        if status == errSecSuccess {
            guard let data = result as? Data, let value = String(data: data, encoding: .utf8) else {
                throw KeychainError.invalidData
            }
            return value
        }

        if allowMemoryFallback && Self.shouldFallbackToMemory(status: status) {
            return try memoryFallback.read(for: account)
        }
        throw KeychainError.unexpectedStatus(status)
    }

    public func delete(for account: KeychainAccount) throws {
        if forceInMemory {
            try memoryFallback.delete(for: account)
            return
        }

        let query = baseQuery(for: account)
        let status = SecItemDelete(query as CFDictionary)
        try? memoryFallback.delete(for: account)

        if status == errSecSuccess || status == errSecItemNotFound {
            return
        }
        if allowMemoryFallback && Self.shouldFallbackToMemory(status: status) {
            return
        }
        throw KeychainError.unexpectedStatus(status)
    }

    // MARK: - Helpers

    private func baseQuery(for account: KeychainAccount) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account.rawKey
        ]
    }

    private static func isRunningInTestEnvironment() -> Bool {
        if NSClassFromString("XCTestCase") != nil {
            return true
        }
        let env = ProcessInfo.processInfo.environment
        if env["XCTestConfigurationFilePath"] != nil || env["XCTestSessionIdentifier"] != nil {
            return true
        }
        return false
    }

    private static func shouldFallbackToMemory(status: OSStatus) -> Bool {
        switch status {
        case errSecMissingEntitlement, errSecNotAvailable, errSecInteractionNotAllowed, errSecAuthFailed:
            return true
        default:
            return false
        }
    }
}
