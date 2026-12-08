import ClassWidgetKit
import FeatureAccount
import Foundation
import GxuAuth
import GxuFoundation
import Observation
import SwiftUI

@MainActor @Observable
final class AppStartupModel {
    enum State {
        case idle
        case opening
        case ready(AppServices)
        case failed(String)
    }

    private(set) var state: State = .idle
    private let open: @MainActor () async throws -> AppServices

    init(open: @escaping @MainActor () async throws -> AppServices = AppComposition.live) {
        self.open = open
    }

    func start() async {
        switch state {
        case .opening, .ready: return
        case .idle, .failed: break
        }
        state = .opening
        do {
            state = .ready(try await open())
        } catch {
            let failure = error as NSError
            let code = "\(failure.domain) (\(failure.code))"
            ErrorLog.shared.record("database.open", code)
            state = .failed(code)
        }
    }
}

struct AppStartupView: View {
    @State private var model = AppStartupModel()

    var body: some View {
        Group {
            switch model.state {
            case .idle, .opening:
                ProgressView("正在打开本地数据")
            case .failed(let code):
                DatabaseFailureView(code: code) { await model.start() }
            case .ready(let services):
                content(services: services)
            }
        }
        .task { await model.start() }
    }

    private func content(services: AppServices) -> some View {
        Group {
            #if DEBUG
            if let name = DebugScreens.requested { DebugScreens.view(for: name) } else { RootView() }
            #else
            RootView()
            #endif
        }
        .environment(\.services, services)
        .promptForUpdates()
        #if !DEBUG
        .task { services.track("open_app", feature: "app") }
        #endif
        .task { await WidgetBridge.run(services: services) }
        #if DEBUG
        .task { await DebugAutoLogin.runIfRequested(services.accounts) }
        #endif
    }
}
