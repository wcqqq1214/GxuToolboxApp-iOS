import CampusKit
import ClassWidgetKit
import ExamKit
import FeatureAccount
import FeatureCampus
import FeatureMisc
import GxuAuth
import GxuDesign
import GxuFoundation
import GxuStorage
import ScheduleKit
import ScheduleUI
import SwiftUI

enum AppTab: String, Hashable {
    case home, schedule, toolbox, settings

    var showsNextEventAccessory: Bool { self == .schedule }

    var title: String {
        switch self {
        case .home: "今天"
        case .schedule: "课表"
        case .toolbox: "工具箱"
        case .settings: "设置"
        }
    }

    var systemImage: String {
        switch self {
        case .home: "sun.horizon"
        case .schedule: "calendar"
        case .toolbox: "square.grid.2x2"
        case .settings: "gearshape"
        }
    }
}

struct RootView: View {
    private struct AccountKey: Hashable {
        var studentId: String?
        var state: AuthState?
        var sessionID: UUID
    }

    private struct HomeCacheKey: Hashable {
        var account: AccountKey
        var unifiedUsername: String?
        var day: Date
    }

    static let mapPlan: ScheduleMapPlanProvider = { MapNavigation.plan(text: $0.text, keyword: $0.mapKeyword) }

    @State private var theme = GxuTheme()
    @State private var selection: AppTab = Self.initialTab
    @State private var home: HomeModel
    @State private var scheduleRefresh: ScheduleRefreshCoordinator
    @State private var currentDay = Calendar.current.startOfDay(for: .now)
    @State private var hasNextEvent = false
    @State private var preferences = SchedulePreferencesStore(shared: RootView.makeSharedStore())
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.services) private var services

    init() {
        let refresh = ScheduleRefreshCoordinator(refreshPhysicsExperiments: { services, username in
            let client = LivePECClient(unified: services.accounts.unified, username: username)
            try await PhyExpRepository(database: services.database, client: client).refresh(unifiedUsername: username)
        })
        _scheduleRefresh = State(initialValue: refresh)
        _home = State(initialValue: HomeModel(refreshCoordinator: refresh))
    }

    private static var initialTab: AppTab {
        #if DEBUG
        DebugLaunch.value(for: "-GxuTab").flatMap(AppTab.init(rawValue:)) ?? .home
        #else
        .home
        #endif
    }

    var body: some View {
        TabView(selection: $selection) {
            Tab(AppTab.home.title, systemImage: AppTab.home.systemImage, value: AppTab.home) {
                HomeView(model: home, onRequestLogin: { selection = .settings }).gxuAccessoryInset()
            }
            Tab(AppTab.schedule.title, systemImage: AppTab.schedule.systemImage, value: AppTab.schedule) {
                ScheduleRootView(
                    onRequestLogin: { selection = .settings },
                    layers: layersProvider,
                    exportDestination: { AnyView(ScheduleExportView()) },
                    refreshCoordinator: scheduleRefresh,
                    onCustomActivitiesChanged: { await WidgetBridge.refresh(services: $0) }
                ) { studentId, term in
                    let services = resolvedServices
                    guard services.accounts.studentId == studentId, (1...2).contains(term.term) else { return }
                    await AttendanceRecordCache.refresh(services: services, year: term.year, term: term.term)
                }
                .gxuAccessoryInset()
            }
            Tab(AppTab.toolbox.title, systemImage: AppTab.toolbox.systemImage, value: AppTab.toolbox) {
                ToolboxView(onSelectTab: { selection = $0 }).gxuAccessoryInset()
            }
            Tab(AppTab.settings.title, systemImage: AppTab.settings.systemImage, value: AppTab.settings) {
                SettingsHomeView().gxuAccessoryInset()
            }
        }
        .gxuTabBarFixed()
        .gxuTabAccessory(isEnabled: selection.showsNextEventAccessory && hasNextEvent) { NextEventAccessory(model: home) }
        .gxuTheme(theme)
        .environment(preferences)
        .environment(\.scheduleMapPlan, Self.mapPlan)
        .environment(\.scheduleTeacherSupport, TeacherLookup.support(services: resolvedServices))
        .task {
            updateAccessoryAndDay()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                updateAccessoryAndDay()
            }
        }
        .onChange(of: selection) { updateAccessoryAndDay() }
        .onChange(of: home.eventRevision) { updateAccessoryAndDay() }
        .task(id: accountKey) { await home.load(services: resolvedServices) }
        .task(id: HomeCacheKey(account: accountKey, unifiedUsername: resolvedServices.accounts.unifiedUsername, day: currentDay)) {
            await home.observeCache(services: resolvedServices)
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            updateAccessoryAndDay()
            Task { await home.load(services: resolvedServices) }
        }
        #if DEBUG
        .environment(\.services, resolvedServices)
        #endif
    }

    private func updateAccessoryAndDay() {
        let now = Date.now
        let day = Calendar.current.startOfDay(for: now)
        if day != currentDay { currentDay = day }
        let next = selection.showsNextEventAccessory && home.hasNextEvent(now: now)
        if next != hasNextEvent { hasNextEvent = next }
    }

    private var layersProvider: ScheduleExtraLayersProvider {
        let services = resolvedServices
        return { studentId, term in
            let unifiedUsername = await MainActor.run { services.accounts.unifiedUsername }
            async let examsTask = ((try? await ExamRepository(database: services.database).exams(studentId: studentId, term: term)) ?? [])
            async let overridesTask = PhyExpOverrides.cached(database: services.database, unifiedUsername: unifiedUsername)
            let (rawExams, overrides) = await (examsTask, overridesTask)
            let exams = rawExams.compactMap { raw -> GridExam? in
                let item = ExamItem(raw)
                guard let start = item.date, let end = Self.examEnd(raw.time, start: start) else { return nil }
                return GridExam(id: item.id, title: raw.course, location: raw.classroom, seat: raw.seatText, kind: raw.type, start: start, end: end, term: term)
            }
            #if DEBUG
            if DebugLaunch.flag("-GxuDemo") { return ScheduleExtraLayers(exams: exams, overrides: overrides, attendance: DemoMode.attendanceMarks()) }
            #endif
            let attendance: [AttendanceMark] = if let userId = await MainActor.run(body: {
                services.accounts.studentId == studentId ? services.accounts.attendance?.loginInfo?.userId : nil
            }) {
                AttendanceRecordCache.cached(
                    store: services.shared, studentId: studentId, year: term.year, term: term.term, attendanceUserId: userId
                ).map { AttendanceMark(date: $0.date, periodRange: $0.periodRange, statusCode: $0.statusCode) }
            } else {
                []
            }
            return ScheduleExtraLayers(exams: exams, overrides: overrides, attendance: attendance)
        }
    }

    private nonisolated static func examEnd(_ time: String, start: Date) -> Date? {
        guard let match = time.firstMatch(of: /\((\d{2}):(\d{2})-(\d{2}):(\d{2})\)/), let h = Int(match.3), let m = Int(match.4) else { return nil }
        return Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: start)
    }

    static func makeSharedStore() -> any SharedStore {
        #if DEBUG
        if DemoMode.isEnabled { return UserDefaultsSharedStore(suiteName: nil) }
        #endif
        return UserDefaultsSharedStore()
    }

    private var accountKey: AccountKey {
        let accounts = resolvedServices.accounts
        return AccountKey(studentId: accounts.studentId, state: accounts.states[.jw], sessionID: accounts.jwSessionID)
    }

    private var resolvedServices: AppServices {
        #if DEBUG
        DemoMode.isEnabled ? DemoMode.services : services
        #else
        services
        #endif
    }
}

#Preview { RootView() }
