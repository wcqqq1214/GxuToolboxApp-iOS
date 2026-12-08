#if DEBUG
import FeatureAccount
import FeatureCourse
import FeatureMisc
import Foundation
import GxuAuth
import GxuFoundation
import SwiftUI

enum DebugLaunch {
    static func flag(_ name: String) -> Bool {
        ProcessInfo.processInfo.arguments.contains(name)
    }

    static func value(for name: String) -> String? {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: name), index + 1 < args.count else { return nil }
        return args[index + 1]
    }
}

enum DebugDatabaseFailure {
    static var fileURL: URL? {
        guard DebugLaunch.flag("-GxuDatabaseFailure") else { return nil }
        return FileManager.default.temporaryDirectory
            .appending(path: "DatabaseRecoveryDemo", directoryHint: .isDirectory)
            .appending(path: "gxu_tool.sqlite")
    }

    static func prepare() throws {
        guard let fileURL else { return }
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: fileURL.path) {
            try Data("Synthetic damaged database for recovery testing".utf8).write(to: fileURL)
        }
    }
}

enum DebugAutoLogin {
    @MainActor
    static func runIfRequested(_ accounts: AccountCenter) async {
        let env = ProcessInfo.processInfo.environment
        guard let user = env["GXU_TEST_USER"], let pass = env["GXU_TEST_PASS"], !user.isEmpty, !pass.isEmpty else { return }
        if accounts.studentId == user, accounts.states[.jw] == .authenticated {
            NSLog("[DebugAutoLogin] 已登录，跳过")
            return
        }
        do {
            try await accounts.login(.jw, username: user, password: pass)
            NSLog("[DebugAutoLogin] 登录成功")
        } catch let error as GxuError {
            NSLog("[DebugAutoLogin] 登录失败：%@", error.userMessage)
        } catch {
            NSLog("[DebugAutoLogin] 登录失败")
        }
    }
}

enum DebugScreens {
    static var requested: String? { DebugLaunch.value(for: "-GxuScreen") }

    @MainActor @ViewBuilder
    static func view(for name: String) -> some View {
        NavigationStack {
            switch name {
            case "feedback": AccountFeature.makeFeedbackView()
            case "feedbackList": FeedbackListView()
            case "profile": AccountFeature.makePersonalInfoView()
            case "attendance": AccountFeature.makeAttendanceAccountView()
            case "unified": AccountFeature.makeUnifiedAccountView()
            case "oaFiles": AccountFeature.makeOAFilesView()
            case "oaFilesDemo": AccountFeature.makeOAFilesDemoView()
            case "oaDetailDemo": AccountFeature.makeOAFileDetailDemoView()
            case "oaAccount": AccountFeature.makeOAAccountView()
            case "errorLog":
                let _ = {
                    ErrorLog.shared.record("network", "GET /jw/exam?year=2025&term=1 → HTTP 500")
                    ErrorLog.shared.record("auth", "login failed for 2200000000 password=hunter2 Authorization: Bearer abc.def.ghi")
                }()
                AccountFeature.makeErrorLogView()
            case let name where CourseDebugScreens.handles(name): CourseDebugScreens.view(for: name)
            case let name where MiscDebugScreens.handles(name): MiscDebugScreens.view(for: name)
            default:
                AccountFeature.makeWebView(url: URL(string: DebugLaunch.value(for: "-GxuWebURL") ?? "https://www.gxu.edu.cn")!)
            }
        }
    }
}
#endif
