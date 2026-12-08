import Foundation
import GxuFoundation
import GxuNetworking
import GxuStorage
import SwiftUI

public struct AppServices: Sendable {
    public let backend: any BackendAPI
    public let database: AppDatabase
    public let shared: any SharedStore
    public let accounts: AccountCenter

    public var profiles: ProfileRepository { ProfileRepository(backend: backend, shared: shared) }
    public var analytics: AnalyticsTracker { AnalyticsTracker(backend: backend, shared: shared) }

    public init(backend: any BackendAPI, database: AppDatabase, shared: any SharedStore, accounts: AccountCenter) {
        self.backend = backend
        self.database = database
        self.shared = shared
        self.accounts = accounts
    }

    @MainActor
    public func track(_ eventName: String, feature: String) {
        let tracker = analytics
        Task { await tracker.track(eventName, feature: feature) }
    }
}

private struct UnconfiguredBackend: BackendAPI {
    func get<T: Decodable & Sendable>(_ path: String, query: [String: String], auth: AuthSystem?, as type: T.Type) async throws -> T {
        throw GxuError.network("服务未配置")
    }
    func post<T: Decodable & Sendable, Body: Encodable & Sendable>(_ path: String, body: Body, auth: AuthSystem?, as type: T.Type) async throws -> T {
        throw GxuError.network("服务未配置")
    }
}

extension AppServices {
    public static var unconfigured: AppServices {
        MainActor.assumeIsolated {
            let client = BackendClient(session: BackendClient.makeSession(configuration: .ephemeral))
            let store = InMemoryCredentialStore()
            let jw = JwSessionManager(credentials: store, transport: client)
            return AppServices(
                backend: UnconfiguredBackend(),
                database: try! AppDatabase.inMemory(features: []),
                shared: UserDefaultsSharedStore(suiteName: nil),
                accounts: AccountCenter(credentials: store, jw: jw)
            )
        }
    }
}

extension EnvironmentValues {
    @Entry public var services: AppServices = .unconfigured
}

public struct AnalyticsTracker: Sendable {
    private let backend: any BackendAPI
    private let shared: any SharedStore
    private static let enabledKey = SharedKey<Bool>("privacy.analytics.enabled")

    public var isEnabled: Bool {
        get { shared.value(Self.enabledKey) ?? false }
        nonmutating set { shared.set(newValue, for: Self.enabledKey) }
    }

    public init(backend: any BackendAPI, shared: any SharedStore) {
        self.backend = backend
        self.shared = shared
    }

    public static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    public func track(_ eventName: String, feature: String) async {
        guard isEnabled else { return }
        let body = ["userId": "0", "eventName": eventName, "feature": feature, "appVersion": Self.appVersion]
        _ = try? await backend.post("/event", body: body, auth: nil, as: [String: String].self)
    }
}
