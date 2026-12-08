import FeatureCampus
import Foundation
import SwiftUI
import GxuAuth
import GxuNetworking
import GxuStorage

@MainActor
enum AppComposition {
    static var databaseFileURL: URL {
        #if DEBUG
        if let url = DebugDatabaseFailure.fileURL { return url }
        #endif
        return AppDatabase.fileURL
    }

    private static var campusCredentials: KeychainCredentialStore {
        let shared = Bundle.main.object(forInfoDictionaryKey: "GxuKeychainAccessGroup") as? String
        let campus = Bundle.main.object(forInfoDictionaryKey: "GxuCampusKeychainAccessGroup") as? String
        let accessGroup: String?
        if shared == "", campus == "" {
            accessGroup = nil
        } else if let campus, !campus.isEmpty, campus != shared {
            accessGroup = campus
        } else {
            accessGroup = "invalid.campus-network-access-group"
        }
        return KeychainCredentialStore(service: "com.gxutool.ios.campus-network.credentials", accessGroup: accessGroup)
    }

    static func makeCampusNetworkView() -> some View {
        #if DEBUG
        let credentials: any CredentialStore = DemoMode.isEnabled ? InMemoryCredentialStore() : campusCredentials
        #else
        let credentials = campusCredentials
        #endif
        return CampusFeature.makeCampusNetworkView(credentials: credentials)
    }

    private static func migrateCampusCredentials() {
        #if DEBUG
        guard !DemoMode.isEnabled else { return }
        #endif
        let migratedKey = "gxu.campusCredentialsMigrated.v1"
        guard !UserDefaults.standard.bool(forKey: migratedKey) else { return }
        let legacyGroup = Bundle.main.object(forInfoDictionaryKey: "GxuKeychainAccessGroup") as? String
        let legacyCampus = KeychainCredentialStore(accessGroup: legacyGroup.flatMap { $0.isEmpty ? nil : $0 })
        let campus = campusCredentials
        if let legacy = legacyCampus.load(.campusNetwork), campus.load(.campusNetwork) == nil {
            try? campus.save(legacy, for: .campusNetwork)
        }
        legacyCampus.delete(.campusNetwork)
        UserDefaults.standard.set(true, forKey: migratedKey)
    }

    static func live() async throws -> AppServices {
        let features = FeatureRegistry.migrations
        let databaseURL = databaseFileURL
        let database = try await Task.detached {
            #if DEBUG
            try DebugDatabaseFailure.prepare()
            #endif
            return try AppDatabase.open(features: features, at: databaseURL)
        }.value
        migrateCampusCredentials()
        let session = BackendClient.makeSession(configuration: .default)
        let credentials = KeychainCredentialStore()
        let plain = BackendClient(session: session)
        let jw = JwSessionManager(credentials: credentials, transport: plain)
        let attendance = AttendanceSession(transport: plain, tokens: KeychainTokenStore())
        let backend = BackendClient(
            session: session, renewer: SessionRenewers(jw: jw, attendance: attendance),
            tokenProvider: { system in system == .attendance ? attendance.token : nil }
        )
        let accounts = AccountCenter(credentials: credentials, jw: jw, attendance: attendance, unified: UnifiedAuthSession(credentials: credentials),
            oa: OASession(credentials: credentials, tokens: KeychainTokenStore(system: .oa)),
            wjxt: WjxtSession(credentials: credentials)
        )
        let shared = UserDefaultsSharedStore()
        let tracker = AnalyticsTracker(backend: backend, shared: shared)
        #if !DEBUG
        accounts.onLogin = { system in
            guard system == .jw else { return }
            Task { await tracker.track("login_jw_success", feature: "login") }
        }
        #endif
        return AppServices(backend: backend, database: database, shared: shared, accounts: accounts)
    }
}
