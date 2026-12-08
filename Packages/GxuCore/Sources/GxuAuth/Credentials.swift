import Foundation
import GxuFoundation
import os
import Security

public struct Credential: Codable, Sendable, Equatable {
    public var username: String
    public var password: String
    public init(username: String, password: String) {
        self.username = username
        self.password = password
    }
}

public protocol CredentialStore: Sendable {
    func load(_ system: AuthSystem) -> Credential?
    func save(_ credential: Credential, for system: AuthSystem) throws
    func delete(_ system: AuthSystem)
}

public final class KeychainCredentialStore: CredentialStore {
    private let service: String
    private let accessGroup: String?
    private let cache = OSAllocatedUnfairLock(initialState: [AuthSystem: Credential?]())

    public init(service: String = "com.gxutool.ios.credentials", accessGroup: String? = GxuConfig.keychainAccessGroup) {
        self.service = service
        self.accessGroup = accessGroup
    }

    private func query(_ system: AuthSystem) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: system.rawValue,
        ]
        if let accessGroup { query[kSecAttrAccessGroup as String] = accessGroup }
        return query
    }

    public func load(_ system: AuthSystem) -> Credential? {
        if let cached = cache.withLock({ $0[system] }) { return cached }
        var query = query(system)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let loaded: Credential? = SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess
            ? (result as? Data).flatMap { try? GxuJSON.decode(Credential.self, from: $0) }
            : nil
        cache.withLock { _ = $0.updateValue(loaded, forKey: system) }
        return loaded
    }

    public func save(_ credential: Credential, for system: AuthSystem) throws {
        let data = try GxuJSON.encode(credential)
        let status = SecItemUpdate(query(system) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status != errSecSuccess {
            guard status == errSecItemNotFound else { throw GxuError.invalidData("无法保存账号（Keychain \(status)）") }
            var add = query(system)
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            let addStatus = SecItemAdd(add as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw GxuError.invalidData("无法保存账号（Keychain \(addStatus)）") }
        }
        cache.withLock { _ = $0.updateValue(credential, forKey: system) }
    }

    public func delete(_ system: AuthSystem) {
        SecItemDelete(query(system) as CFDictionary)
        cache.withLock { _ = $0.updateValue(nil, forKey: system) }
    }
}

public final class InMemoryCredentialStore: CredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [AuthSystem: Credential]

    public init(_ items: [AuthSystem: Credential] = [:]) { self.items = items }

    public func load(_ system: AuthSystem) -> Credential? { lock.withLock { items[system] } }
    public func save(_ credential: Credential, for system: AuthSystem) throws { lock.withLock { items[system] = credential } }
    public func delete(_ system: AuthSystem) { lock.withLock { items[system] = nil } }
}

public protocol TokenStore: Sendable {
    func load() -> String?
    func save(_ token: String?)
}

public final class KeychainTokenStore: TokenStore {
    private let store: KeychainCredentialStore
    private let system: AuthSystem

    public init(system: AuthSystem = .attendance, accessGroup: String? = GxuConfig.keychainAccessGroup) {
        self.system = system
        store = KeychainCredentialStore(service: "com.gxutool.ios.tokens", accessGroup: accessGroup)
    }

    public func load() -> String? { store.load(system)?.password }
    public func save(_ token: String?) {
        if let token { try? store.save(Credential(username: "token", password: token), for: system) } else { store.delete(system) }
    }
}

public final class InMemoryTokenStore: TokenStore, @unchecked Sendable {
    private let lock = NSLock()
    private var token: String?
    public init(_ token: String? = nil) { self.token = token }
    public func load() -> String? { lock.withLock { token } }
    public func save(_ token: String?) { lock.withLock { self.token = token } }
}
