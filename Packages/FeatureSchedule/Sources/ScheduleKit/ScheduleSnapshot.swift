import Foundation
import GxuFoundation
import GxuStorage

public struct ScheduleSnapshot: Sendable {
    public var term: AcademicTerm
    public var termCalendar: TermCalendar
    public var schedule: Schedule
    public var campus: CampusCalendar
    public var choices: [String: String]
    public var activities: [CustomActivity]
    public var occurrences: [CourseOccurrence]
    public var dayBlocks: [DayBlock]
    public var updatedAt: Date

    public var customColors: [String: UInt32] { Dictionary(activities.map { ($0.name, $0.colorHex) }, uniquingKeysWith: { first, _ in first }) }

    public func todayPlan(now: Date = .now) -> TodayPlan {
        TodayPlan.make(occurrences: occurrences, dayBlocks: dayBlocks, term: termCalendar, choices: choices, now: now)
    }
}

public struct CachedTermDetails: Sendable {
    public var schedule: CachedSchedule?
    public var choices: [String: String]
    public var activities: [CustomActivity]
    public var adjustments: [ManualCourseAdjustment]
}

extension ScheduleRepository {
    public func cachedTermDetails(studentId: String, term: AcademicTerm) async -> CachedTermDetails {
        (try? await database.writer.read { try Self.termDetails(in: $0, studentId: studentId, term: term, decoder: JSONDecoder()) })
            ?? CachedTermDetails(schedule: nil, choices: [:], activities: [], adjustments: [])
    }

    private static func termDetails(in db: Database, studentId: String, term: AcademicTerm, decoder: JSONDecoder) throws -> CachedTermDetails {
        CachedTermDetails(
            schedule: try cachedSchedule(in: db, studentId: studentId, term: term, decoder: decoder),
            choices: (try? conflictChoices(in: db, studentId: studentId, term: term)) ?? [:],
            activities: (try? customActivities(in: db, studentId: studentId, term: term, decoder: decoder)) ?? [],
            adjustments: (try? manualCourseAdjustments(in: db, studentId: studentId, term: term, decoder: decoder)) ?? []
        )
    }

    public func cachedSnapshot(studentId: String, now: Date = .now, calendar: Calendar = .current, overrides: [OccurrenceOverride] = []) async -> ScheduleSnapshot? {
        guard let loaded = try? await database.writer.read({ db -> (TermStartDay, TermCalendar, CachedTermDetails, CampusCalendar)? in
            let startDays = try Self.cachedStartDays(in: db)
            guard let current = TermResolver.current(in: startDays, now: now, calendar: calendar),
                  let termCalendar = TermCalendar(current, calendar: calendar) else { return nil }
            let details = try Self.termDetails(in: db, studentId: studentId, term: current.academicTerm, decoder: JSONDecoder())
            guard details.schedule != nil else { return nil }
            return (current, termCalendar, details, CampusCalendarRepository.current(in: db))
        }), let cached = loaded.2.schedule else { return nil }
        let (current, termCalendar, details, campus) = loaded
        var schedule = cached.schedule
        schedule.theoryList += details.activities.filter(\.isValid).map(\.course)
        let base = OccurrenceOverrides.apply(overrides, to: ScheduleExpander.occurrences(of: schedule, in: termCalendar))
        let overlaid = CalendarOverlay.apply(to: base, calendar: campus, term: termCalendar)
        return ScheduleSnapshot(
            term: current.academicTerm, termCalendar: termCalendar, schedule: schedule, campus: campus,
            choices: details.choices, activities: details.activities,
            occurrences: ManualCourseAdjustment.apply(details.adjustments, to: overlaid.occurrences, term: termCalendar),
            dayBlocks: overlaid.dayBlocks, updatedAt: cached.updatedAt
        )
    }
}
