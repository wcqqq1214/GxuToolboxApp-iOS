import Foundation
import GxuFoundation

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
        do {
            return try await database.writer.read { db in
                let decoder = JSONDecoder()
                let schedule = try Self.cachedSchedule(in: db, studentId: studentId, term: term, decoder: decoder)
                let choices = (try? Self.conflictChoices(in: db, studentId: studentId, term: term)) ?? [:]
                let activities = (try? Self.customActivities(in: db, studentId: studentId, term: term, decoder: decoder)) ?? []
                let adjustments = (try? Self.manualCourseAdjustments(in: db, studentId: studentId, term: term, decoder: decoder)) ?? []
                return CachedTermDetails(schedule: schedule, choices: choices, activities: activities, adjustments: adjustments)
            }
        } catch {
            return CachedTermDetails(schedule: nil, choices: [:], activities: [], adjustments: [])
        }
    }

    public func cachedSnapshot(studentId: String, now: Date = .now, calendar: Calendar = .current, overrides: [OccurrenceOverride] = []) async -> ScheduleSnapshot? {
        let loaded: (current: TermStartDay, termCalendar: TermCalendar, cached: CachedSchedule, campus: CampusCalendar, choices: [String: String], activities: [CustomActivity], adjustments: [ManualCourseAdjustment])?
        do {
            loaded = try await database.writer.read { db in
                let decoder = JSONDecoder()
                let startDays = try Self.cachedStartDays(in: db)
                guard
                    let current = TermResolver.current(in: startDays, now: now, calendar: calendar),
                    let termCalendar = TermCalendar(current, calendar: calendar),
                    let cached = try Self.cachedSchedule(in: db, studentId: studentId, term: current.academicTerm, decoder: decoder)
                else { return nil }
                let term = current.academicTerm
                let campus = CampusCalendarRepository.current(in: db)
                let choices = (try? Self.conflictChoices(in: db, studentId: studentId, term: term)) ?? [:]
                let activities = (try? Self.customActivities(in: db, studentId: studentId, term: term, decoder: decoder)) ?? []
                let adjustments = (try? Self.manualCourseAdjustments(in: db, studentId: studentId, term: term, decoder: decoder)) ?? []
                return (current, termCalendar, cached, campus, choices, activities, adjustments)
            }
        } catch {
            return nil
        }
        guard let loaded else { return nil }
        var schedule = loaded.cached.schedule
        schedule.theoryList += loaded.activities.filter(\.isValid).map(\.course)
        let base = OccurrenceOverrides.apply(overrides, to: ScheduleExpander.occurrences(of: schedule, in: loaded.termCalendar))
        let overlaid = CalendarOverlay.apply(to: base, calendar: loaded.campus, term: loaded.termCalendar)
        return ScheduleSnapshot(
            term: loaded.current.academicTerm, termCalendar: loaded.termCalendar, schedule: schedule, campus: loaded.campus,
            choices: loaded.choices, activities: loaded.activities,
            occurrences: ManualCourseAdjustment.apply(loaded.adjustments, to: overlaid.occurrences, term: loaded.termCalendar),
            dayBlocks: overlaid.dayBlocks, updatedAt: loaded.cached.updatedAt
        )
    }
}
