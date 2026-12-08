import ExamUI
import FeatureAccount
import FeatureCampus
import FeatureCourse
import FeatureMisc
import Foundation
import GxuAuth
import GxuNetworking
import GxuStorage
import ScheduleUI
import SwiftUI

enum FeatureRegistry {
    static let migrations: [FeatureMigrations] = [
        AccountFeature.migrations,
        ScheduleFeature.migrations,
        CampusFeature.migrations,
        ExamFeature.migrations,
        CourseFeature.migrations,
        MiscFeature.migrations,
    ]
}

@MainActor
enum AppComposition {
    static var databaseFileURL: URL {
        #if DEBUG
        if let url = DebugDatabaseFailure.fileURL { return url }
        #endif
        return AppDatabase.fileURL
    }

    private static func infoString(_ key: String) -> String? {
        Bundle.main.object(forInfoDictionaryKey: key) as? String
    }

    private static var campusCredentials: KeychainCredentialStore {
        let shared = infoString("GxuKeychainAccessGroup")
        let campus = infoString("GxuCampusKeychainAccessGroup")
        let accessGroup: String? = if shared == "", campus == "" {
            nil
        } else if let campus, !campus.isEmpty, campus != shared {
            campus
        } else {
            "invalid.campus-network-access-group"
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
        let legacyGroup = infoString("GxuKeychainAccessGroup").flatMap { $0.isEmpty ? nil : $0 }
        let legacyCampus = KeychainCredentialStore(accessGroup: legacyGroup)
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
            tokenProvider: { $0 == .attendance ? attendance.token : nil }
        )
        let accounts = AccountCenter(
            credentials: credentials, jw: jw, attendance: attendance, unified: UnifiedAuthSession(credentials: credentials),
            oa: OASession(credentials: credentials, tokens: KeychainTokenStore(system: .oa)),
            wjxt: WjxtSession(credentials: credentials)
        )
        let shared = UserDefaultsSharedStore()
        #if !DEBUG
        let tracker = AnalyticsTracker(backend: backend, shared: shared)
        accounts.onLogin = { system in
            guard system == .jw else { return }
            Task { await tracker.track("login_jw_success", feature: "login") }
        }
        #endif
        return AppServices(backend: backend, database: database, shared: shared, accounts: accounts)
    }
}
