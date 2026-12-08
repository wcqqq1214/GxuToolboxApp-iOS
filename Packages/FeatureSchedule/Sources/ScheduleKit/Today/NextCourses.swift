import GxuFoundation
import Foundation

public enum ScheduleDataState: String, Codable, Sendable {
    case ready, missingSchedule, missingStartDay, error
}

public struct WidgetCourse: Codable, Sendable, Hashable, Identifiable {
    public var name: String
    public var beginTime: String
    public var endTime: String
    public var index: String
    public var teacher: String
    public var room: String
    public var date: String
    public var startsAt: Date
    public var endsAt: Date

    public var id: String { "\(name)|\(date)|\(index)|\(room)" }

    public init(
        name: String, beginTime: String, endTime: String, index: String,
        teacher: String, room: String, date: String, startsAt: Date, endsAt: Date
    ) {
        self.name = name
        self.beginTime = beginTime
        self.endTime = endTime
        self.index = index
        self.teacher = teacher
        self.room = room
        self.date = date
        self.startsAt = startsAt
        self.endsAt = endsAt
    }

    public init(_ occurrence: CourseOccurrence, calendar: Calendar) {
        let course = occurrence.course
        name = occurrence.displayName
        beginTime = ClassPeriods.period(course.begin)?.startText ?? ""
        endTime = ClassPeriods.period(course.end)?.endText ?? ""
        index = course.sectionRange
        teacher = course.teacher
        room = course.locationText
        date = Self.dateKey(occurrence.date, calendar: calendar)
        startsAt = occurrence.startsAt
        endsAt = occurrence.endsAt
    }

    static func dateKey(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.gregorianEquivalent.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

public struct NextCourses: Codable, Sendable, Equatable {
    public var state: ScheduleDataState
    public var today: [WidgetCourse]
    public var tomorrow: [WidgetCourse]
    public var next: WidgetCourse?
    public var nextRefreshAt: Date?
    public var refreshedAt: Date

    public init(
        state: ScheduleDataState, today: [WidgetCourse], tomorrow: [WidgetCourse],
        next: WidgetCourse?, nextRefreshAt: Date?, refreshedAt: Date
    ) {
        self.state = state
        self.today = today
        self.tomorrow = tomorrow
        self.next = next
        self.nextRefreshAt = nextRefreshAt
        self.refreshedAt = refreshedAt
    }

    public static func empty(_ state: ScheduleDataState, now: Date) -> NextCourses {
        NextCourses(state: state, today: [], tomorrow: [], next: nil, nextRefreshAt: nil, refreshedAt: now)
    }
}

public enum NextCourseCalculator {
    public static func compute(occurrences: [CourseOccurrence], now: Date, calendar: Calendar = .current) -> NextCourses {
        let isSorted = zip(occurrences, occurrences.dropFirst()).allSatisfy { $0.startsAt <= $1.startsAt }
        let sorted = isSorted ? occurrences : occurrences.sorted { $0.startsAt < $1.startsAt }
        let todayStart = calendar.startOfDay(for: now)
        let tomorrowStart = calendar.date(byAdding: .day, value: 1, to: todayStart) ?? todayStart

        let today = sorted.filter { $0.date == todayStart && $0.endsAt > now }
        let tomorrow = sorted.filter { $0.date == tomorrowStart }
        let next = sorted.first { $0.startsAt > now }

        var earliest: Date?
        for item in sorted {
            if item.startsAt > now, earliest == nil || item.startsAt < earliest! { earliest = item.startsAt }
            if item.endsAt > now, earliest == nil || item.endsAt < earliest! { earliest = item.endsAt }
        }
        let nextBoundary = earliest?.addingTimeInterval(1)
        let midnight = tomorrowStart.addingTimeInterval(1)
        let refresh = min(nextBoundary ?? .distantFuture, midnight)

        return NextCourses(
            state: .ready,
            today: today.map { WidgetCourse($0, calendar: calendar) },
            tomorrow: tomorrow.map { WidgetCourse($0, calendar: calendar) },
            next: next.map { WidgetCourse($0, calendar: calendar) },
            nextRefreshAt: refresh,
            refreshedAt: now
        )
    }

    public static func compute(schedule: Schedule?, term: TermCalendar?, campus: CampusCalendar = .empty, choices: [String: String] = [:], overrides: [OccurrenceOverride] = [], adjustments: [ManualCourseAdjustment] = [], now: Date) -> NextCourses {
        guard let schedule else { return .empty(.missingSchedule, now: now) }
        guard let term else { return .empty(.missingStartDay, now: now) }
        let overlaid = CalendarOverlay.apply(to: OccurrenceOverrides.apply(overrides, to: ScheduleExpander.occurrences(of: schedule, in: term)), calendar: campus, term: term).occurrences
        let occurrences = ConflictResolver.resolve(ManualCourseAdjustment.apply(adjustments, to: overlaid, term: term), choices: choices)
        return compute(occurrences: occurrences, now: now, calendar: term.calendar)
    }
}
