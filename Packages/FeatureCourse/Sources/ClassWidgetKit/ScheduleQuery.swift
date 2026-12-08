import CampusKit
import ExamKit
import Foundation
import GxuAuth
import GxuFoundation
import GxuNetworking
import GxuStorage
import ScheduleKit

struct UnavailableBackend: BackendAPI {
    func get<T: Decodable & Sendable>(_ path: String, query: [String: String], auth: AuthSystem?, as type: T.Type) async throws -> T {
        throw GxuError.network("offline")
    }

    func post<T: Decodable & Sendable, Body: Encodable & Sendable>(_ path: String, body: Body, auth: AuthSystem?, as type: T.Type) async throws -> T {
        throw GxuError.network("offline")
    }
}

private enum CachedSchedule {
    enum Outcome {
        case snapshot(ScheduleSnapshot)
        case missingSchedule
        case missingStartDay
    }

    static func load(studentId: String, database: AppDatabase, unifiedUsername: String?, now: Date, calendar: Calendar) async -> Outcome {
        let repo = ScheduleRepository(backend: UnavailableBackend(), database: database)
        let overrides = await PhyExpOverrides.cached(database: database, unifiedUsername: unifiedUsername, calendar: calendar)
        if let snapshot = await repo.cachedSnapshot(studentId: studentId, now: now, calendar: calendar, overrides: overrides) {
            return .snapshot(snapshot)
        }
        guard let days = try? await repo.cachedStartDays(), TermResolver.current(in: days, now: now, calendar: calendar) != nil else {
            return .missingStartDay
        }
        return .missingSchedule
    }
}

public enum SnapshotProvider {
    public static func compute(studentId: String, database: AppDatabase, unifiedUsername: String? = nil, now: Date = .now, calendar: Calendar = .current) async -> NextCourses {
        await dailySnapshot(studentId: studentId, database: database, unifiedUsername: unifiedUsername, now: now, calendar: calendar).courses
    }

    static func dailySnapshot(studentId: String, database: AppDatabase, unifiedUsername: String?, now: Date, calendar: Calendar = .current) async -> (courses: NextCourses, hasClassesToday: Bool) {
        switch await CachedSchedule.load(studentId: studentId, database: database, unifiedUsername: unifiedUsername, now: now, calendar: calendar) {
        case .snapshot(let snapshot):
            let occurrences = ConflictResolver.resolve(snapshot.occurrences, choices: snapshot.choices)
            let calendar = snapshot.termCalendar.calendar
            let today = calendar.startOfDay(for: now)
            return (NextCourseCalculator.compute(occurrences: occurrences, now: now, calendar: calendar), occurrences.contains { $0.date == today })
        case .missingSchedule:
            return (.empty(.missingSchedule, now: now), false)
        case .missingStartDay:
            return (.empty(.missingStartDay, now: now), false)
        }
    }

    public static func hasScheduledClasses(on day: Date, studentId: String, database: AppDatabase, unifiedUsername: String? = nil, calendar: Calendar = .current) async -> Bool {
        ((try? await ScheduleQuery.courses(on: day, studentId: studentId, database: database, unifiedUsername: unifiedUsername, calendar: calendar)) ?? []).isEmpty == false
    }
}

public enum ScheduleQuery {
    public enum Failure: Error, Equatable, Sendable {
        case notSignedIn, noSchedule, noTermCalendar
    }

    public static func courses(
        on day: Date, schedule: Schedule, term: TermCalendar, campus: CampusCalendar = .empty, choices: [String: String] = [:],
        overrides: [OccurrenceOverride] = [], adjustments: [ManualCourseAdjustment] = []
    ) -> [WidgetCourse] {
        let base = OccurrenceOverrides.apply(overrides, to: ScheduleExpander.occurrences(of: schedule, in: term))
        let overlaid = CalendarOverlay.apply(to: base, calendar: campus, term: term).occurrences
        return courses(
            on: term.calendar.startOfDay(for: day), occurrences: ManualCourseAdjustment.apply(adjustments, to: overlaid, term: term),
            choices: choices, calendar: term.calendar
        )
    }

    public static func courses(
        on day: Date, studentId: String, database: AppDatabase, unifiedUsername: String? = nil, calendar: Calendar = .current
    ) async throws -> [WidgetCourse] {
        switch await CachedSchedule.load(studentId: studentId, database: database, unifiedUsername: unifiedUsername, now: day, calendar: calendar) {
        case .snapshot(let snapshot):
            let calendar = snapshot.termCalendar.calendar
            return courses(on: calendar.startOfDay(for: day), occurrences: snapshot.occurrences, choices: snapshot.choices, calendar: calendar)
        case .missingSchedule:
            throw Failure.noSchedule
        case .missingStartDay:
            throw Failure.noTermCalendar
        }
    }

    public static func describe(dayName: String, courses: [WidgetCourse]) -> String {
        guard !courses.isEmpty else { return "\(dayName)没有课。" }
        let lines = courses.map { "\($0.beginTime) \($0.name)" + ($0.room.isEmpty ? "" : "（\($0.room)）") }
        return "\(dayName)有 \(courses.count) 节课：" + lines.joined(separator: "；") + "。"
    }

    private static func courses(on dayStart: Date, occurrences: [CourseOccurrence], choices: [String: String], calendar: Calendar) -> [WidgetCourse] {
        ConflictResolver.resolve(occurrences.filter { $0.date == dayStart }, choices: choices)
            .map { WidgetCourse($0, calendar: calendar) }
    }
}

public enum NextExamSpeech {
    public static func describe(_ item: ExamItem?, now: Date = .now, calendar: Calendar = .current) -> String {
        guard let item, let date = item.date else {
            return "没有查到还没结束的考试。在西大工具箱里打开「考试信息」可以同步最新安排。"
        }
        let formatter = DateFormatter()
        formatter.calendar = calendar.gregorianEquivalent
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        var text = "下一场考试是\(item.exam.course)，\(formatter.string(from: date))"
        if !item.exam.classroom.isEmpty { text += "，在\(item.exam.classroom)" }
        if let countdown = item.countdownText(now: now, calendar: calendar) { text += "（\(countdown)）" }
        return text + "。"
    }
}
