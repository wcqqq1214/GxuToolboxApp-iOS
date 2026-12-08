import GxuAuth
import GxuStorage
import Observation
import ScheduleKit
import SwiftUI
import UIKit
import WidgetKit

@MainActor
public enum WidgetBridge {
    private static var refreshIDs: [ObjectIdentifier: UUID] = [:]

    public static func run(services: AppServices) async {
        await run(services: services, syncActivity: ClassActivityController.shared.sync)
    }

    static func run(services: AppServices, syncActivity: (NextCourses, Date) async -> Void) async {
        #if DEBUG
        if let directory = WidgetGallery.outputDirectory() { WidgetGallery.run(into: directory); return }
        if ProcessInfo.processInfo.arguments.contains("-GxuWidgetDemo") { await runDemo(services: services); return }
        #endif
        let (triggers, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let foreground = Task {
            for await _ in NotificationCenter.default.notifications(named: UIApplication.didBecomeActiveNotification) {
                continuation.yield(())
            }
        }
        let (accountChanges, accountContinuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        func observeAccount() {
            withObservationTracking {
                _ = services.accounts.studentId
                _ = services.accounts.unifiedUsername
            } onChange: {
                accountContinuation.yield(())
            }
        }
        observeAccount()
        let accountObserver = Task {
            for await _ in accountChanges {
                observeAccount()
                if clearActiveAccountIfChanged(services: services) { WidgetCenter.shared.reloadAllTimelines() }
                continuation.yield(())
            }
        }
        defer {
            foreground.cancel()
            continuation.finish()
            accountObserver.cancel()
            accountContinuation.finish()
        }
        await refresh(services: services, now: .now, syncActivity: syncActivity)
        for await _ in triggers {
            await refresh(services: services, now: .now, syncActivity: syncActivity)
        }
    }

    public static func refresh(services: AppServices, now: Date = .now) async {
        await refresh(services: services, now: now, syncActivity: ClassActivityController.shared.sync)
    }

    private static func refresh(services: AppServices, now: Date, syncActivity: (NextCourses, Date) async -> Void) async {
        guard !Task.isCancelled else { return }
        let key = ObjectIdentifier(services.accounts)
        let refreshID = UUID()
        refreshIDs[key] = refreshID
        defer { if refreshIDs[key] == refreshID { refreshIDs[key] = nil } }
        if clearActiveAccountIfChanged(services: services) { WidgetCenter.shared.reloadAllTimelines() }
        guard let studentId = services.accounts.studentId else {
            await ClassActivityController.shared.endAll()
            return
        }
        let unifiedUsername = services.accounts.unifiedUsername
        let (snapshot, hasClassesToday) = await SnapshotProvider.dailySnapshot(studentId: studentId, database: services.database, unifiedUsername: unifiedUsername, now: now)
        guard !Task.isCancelled, refreshIDs[key] == refreshID, services.accounts.studentId == studentId,
              services.accounts.unifiedUsername == unifiedUsername else { return }
        let newHadClassesDay: Date? = hasClassesToday ? Calendar.current.startOfDay(for: now) : nil
        let isUnchanged = services.shared.value(WidgetShared.activeStudentIdKey) == studentId
            && services.shared.value(WidgetShared.hadClassesDayKey) == newHadClassesDay
            && (services.shared.value(ScheduleKit.widgetSnapshotKey(studentId: studentId)).map { prev in
                Calendar.current.isDate(prev.refreshedAt, inSameDayAs: now)
                    && (prev.state, prev.today, prev.tomorrow, prev.next, prev.nextRefreshAt)
                    == (snapshot.state, snapshot.today, snapshot.tomorrow, snapshot.next, snapshot.nextRefreshAt)
            } ?? false)
        if !isUnchanged {
            services.shared.set(snapshot, for: ScheduleKit.widgetSnapshotKey(studentId: studentId))
            services.shared.set(newHadClassesDay, for: WidgetShared.hadClassesDayKey)
            services.shared.set(studentId, for: WidgetShared.activeStudentIdKey)
            WidgetCenter.shared.reloadAllTimelines()
        }
        await syncActivity(snapshot, now)
    }

    private static func clearActiveAccountIfChanged(services: AppServices) -> Bool {
        guard services.shared.value(WidgetShared.activeStudentIdKey) != services.accounts.studentId else { return false }
        services.shared.set(nil, for: WidgetShared.activeStudentIdKey)
        services.shared.set(nil, for: WidgetShared.hadClassesDayKey)
        return true
    }
}

public enum WidgetShared {
    public static let activeStudentIdKey = SharedKey<String>("widget.activeStudentId")
    public static let hadClassesDayKey = SharedKey<Date>("widget.hadClassesDay")

    public static func currentSnapshot(store: any SharedStore) -> NextCourses? {
        guard let studentId = store.value(activeStudentIdKey) else { return nil }
        return store.value(ScheduleKit.widgetSnapshotKey(studentId: studentId))
    }
}

#if DEBUG
extension WidgetBridge {
    static func runDemo(services: AppServices) async {
        let cal = Calendar.current
        let now = Date.now
        func course(_ name: String, _ room: String, _ teacher: String = "", base: Date = now, from start: TimeInterval, length: TimeInterval = 100 * 60) -> WidgetCourse {
            WidgetCourse.make(name: name, room: room, teacher: teacher, startsAt: base.addingTimeInterval(start), endsAt: base.addingTimeInterval(start + length))
        }
        let tomorrowStart = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now))!
        let tomorrow = [
            course("英语", "东1-102", base: tomorrowStart, from: 8 * 3600),
            course("数据结构", "西3-406", base: tomorrowStart, from: 10 * 3600),
        ]
        let today = [
            course("高等数学", "西3-406", "张老师", from: -25 * 60),
            course("大学物理", "东2-201", "李老师", from: 3 * 3600),
            course("计算机网络", "西1-305", "王老师", from: 5 * 3600),
        ]
        let snapshot = NextCourses.make(today: today, tomorrow: tomorrow, next: today[1], refreshedAt: now)
        services.shared.set("demo", for: WidgetShared.activeStudentIdKey)
        services.shared.set(snapshot, for: ScheduleKit.widgetSnapshotKey(studentId: "demo"))
        WidgetCenter.shared.reloadAllTimelines()
        await ClassActivityController.shared.sync(snapshot: snapshot, now: now)
    }
}
#endif
