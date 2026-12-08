import Foundation
import GxuFoundation
import GxuStorage

public struct CourseOccurrence: Sendable, Hashable, Identifiable, Codable {
    public let course: TheoryCourse
    public let week: Int
    public let date: Date
    public let startsAt: Date
    public let endsAt: Date
    public let weekday: Int
    public let shiftedFrom: Date?
    public let manualAdjustmentID: String?
    public let displayNameOverride: String?

    public init(
        course: TheoryCourse, week: Int, date: Date, startsAt: Date, endsAt: Date, weekday: Int? = nil,
        shiftedFrom: Date? = nil, manualAdjustmentID: String? = nil, displayNameOverride: String? = nil
    ) {
        self.course = course
        self.week = week
        self.date = date
        self.startsAt = startsAt
        self.endsAt = endsAt
        self.weekday = weekday ?? course.weekday
        self.shiftedFrom = shiftedFrom
        self.manualAdjustmentID = manualAdjustmentID
        self.displayNameOverride = displayNameOverride
    }

    public var id: String {
        if let manualAdjustmentID { return "manual:\(manualAdjustmentID)" }
        return shiftedFrom == nil ? "\(course.id)#\(week)" : "\(course.id)#\(week)@\(weekday)"
    }
    public var isMakeup: Bool { shiftedFrom != nil }
    public var displayName: String { displayNameOverride ?? course.courseName }
    public var begin: Int { course.begin }
    public var end: Int { course.end }
}

public struct ConflictGroup: Sendable, Hashable, Identifiable {
    public let items: [CourseOccurrence]
    public let begin: Int
    public let end: Int
    public let id: String
    public var isConflict: Bool { items.count > 1 }

    public init(items: [CourseOccurrence]) {
        self.items = items
        self.begin = items.map(\.begin).min() ?? 1
        self.end = items.map(\.end).max() ?? 1
        self.id = items.count == 1 ? items[0].id : items.map(\.id).joined(separator: "&")
    }
}

public enum ScheduleExpander {
    public static func occurrences(of schedule: Schedule, in term: TermCalendar) -> [CourseOccurrence] {
        var result: [(occurrence: CourseOccurrence, id: String)] = []
        for course in schedule.theoryList where course.isValid {
            for week in Set(course.weeks) where (1...TermCalendar.maximumWeeks).contains(week) {
                let day = term.date(week: week, weekday: course.weekday)
                guard let range = ClassPeriods.timeRange(begin: course.begin, end: course.end, on: day, calendar: term.calendar) else { continue }
                let occurrence = CourseOccurrence(course: course, week: week, date: day, startsAt: range.start, endsAt: range.end)
                result.append((occurrence, occurrence.id))
            }
        }
        return result.sorted { ($0.occurrence.startsAt, $0.id) < ($1.occurrence.startsAt, $1.id) }.map(\.occurrence)
    }

    public static func conflictGroups(_ items: [CourseOccurrence]) -> [ConflictGroup] {
        var groups: [[CourseOccurrence]] = []
        var currentEnd = 0
        for (item, _) in items.map({ ($0, $0.id) }).sorted(by: { ($0.0.begin, $0.0.end, $0.1) < ($1.0.begin, $1.0.end, $1.1) }) {
            if !groups.isEmpty, item.begin <= currentEnd {
                groups[groups.count - 1].append(item)
                currentEnd = max(currentEnd, item.end)
            } else {
                groups.append([item])
                currentEnd = item.end
            }
        }
        return groups.map(ConflictGroup.init)
    }

    public static func conflictKey(_ group: ConflictGroup) -> [String] {
        group.items.map { selectionKey($0.course) }.sorted()
    }

    public static func selectionKey(_ course: TheoryCourse) -> String { course.id }
}

public struct OccurrenceOverride: Sendable, Hashable {
    public var date: Date
    public var courseNameContains: String
    public var teacher: String?
    public var venue: String?
    public var displayName: String?

    public init(date: Date, courseNameContains: String, teacher: String? = nil, venue: String? = nil, displayName: String? = nil) {
        self.date = date
        self.courseNameContains = courseNameContains
        self.teacher = teacher
        self.venue = venue
        self.displayName = displayName
    }
}

public enum OccurrenceOverrides {
    public static func apply(_ overrides: [OccurrenceOverride], to occurrences: [CourseOccurrence]) -> [CourseOccurrence] {
        guard !overrides.isEmpty else { return occurrences }
        let byDate = Dictionary(grouping: overrides, by: \.date)
        return occurrences.map { occurrence in
            guard !occurrence.course.isCustom,
                  let match = byDate[occurrence.date]?.first(where: { occurrence.course.courseName.contains($0.courseNameContains) })
            else { return occurrence }
            var course = occurrence.course
            if let teacher = match.teacher, !teacher.isEmpty { course.teacher = teacher }
            if let venue = match.venue, !venue.isEmpty { course.venueName = venue }
            let displayName = match.displayName?.trimmingCharacters(in: .whitespacesAndNewlines)
            return CourseOccurrence(
                course: course, week: occurrence.week, date: occurrence.date, startsAt: occurrence.startsAt, endsAt: occurrence.endsAt,
                weekday: occurrence.weekday, shiftedFrom: occurrence.shiftedFrom, manualAdjustmentID: occurrence.manualAdjustmentID,
                displayNameOverride: displayName.flatMap { $0.isEmpty ? nil : $0 } ?? occurrence.displayNameOverride
            )
        }
    }
}

public struct ScheduleIndex: Sendable {
    private struct WeekDay: Hashable { let week: Int; let weekday: Int }

    public let occurrences: [CourseOccurrence]
    public let dayBlocks: [DayBlock]
    public let examBlocks: [ExamBlock]
    public let maxWeek: Int
    private let byWeek: [Int: [CourseOccurrence]]
    private let byWeekDay: [WeekDay: [CourseOccurrence]]
    private let blocksByWeek: [Int: [DayBlock]]
    private let examsByWeekDay: [WeekDay: [ExamBlock]]

    public init(occurrences: [CourseOccurrence], dayBlocks: [DayBlock] = [], examBlocks: [ExamBlock] = []) {
        self.occurrences = occurrences
        self.dayBlocks = dayBlocks
        self.examBlocks = examBlocks
        let groupedByWeek = Dictionary(grouping: occurrences, by: \.week)
        self.byWeek = groupedByWeek
        self.maxWeek = groupedByWeek.keys.max() ?? 0
        self.byWeekDay = Dictionary(grouping: occurrences) { WeekDay(week: $0.week, weekday: $0.weekday) }
        self.blocksByWeek = Dictionary(grouping: dayBlocks, by: \.week)
        self.examsByWeekDay = Dictionary(grouping: examBlocks) { WeekDay(week: $0.week, weekday: $0.weekday) }
    }

    public func examBlocks(inWeek week: Int, weekday: Int) -> [ExamBlock] { examsByWeekDay[WeekDay(week: week, weekday: weekday)] ?? [] }
    public func dayBlocks(inWeek week: Int) -> [DayBlock] { blocksByWeek[week] ?? [] }
    public func items(inWeek week: Int) -> [CourseOccurrence] { byWeek[week] ?? [] }
    public func items(inWeek week: Int, weekday: Int) -> [CourseOccurrence] { byWeekDay[WeekDay(week: week, weekday: weekday)] ?? [] }
}

extension ConflictGroup {
    public var key: String { ScheduleExpander.conflictKey(self).joined(separator: "\u{1F}") }

    public func selected(choices: [String: String]) -> CourseOccurrence {
        guard isConflict, !choices.isEmpty else { return items[0] }
        if let choice = choices[key] {
            return items.first { ScheduleExpander.selectionKey($0.course) == choice } ?? items[0]
        }
        let legacyKey = items.map(\.course.legacyID).sorted().joined(separator: "\u{1F}")
        guard let choice = choices[legacyKey] else { return items[0] }
        let matches = items.filter { $0.course.legacyID == choice }
        return matches.count == 1 ? matches[0] : items[0]
    }
}

public enum ConflictResolver {
    public static func resolve(_ occurrences: [CourseOccurrence], choices: [String: String]) -> [CourseOccurrence] {
        struct Domain: Hashable { var date: Date; var isMakeup: Bool }
        return Dictionary(grouping: occurrences, by: { Domain(date: $0.date, isMakeup: $0.isMakeup) }).values
            .flatMap { ScheduleExpander.conflictGroups($0).map { $0.selected(choices: choices) } }
            .sorted { ($0.startsAt, $0.id) < ($1.startsAt, $1.id) }
    }
}

extension ScheduleRepository {
    public func conflictChoices(studentId: String, term: AcademicTerm) async -> [String: String] {
        await ErrorLog.shared.attempt("cache", "读取冲突课程选择失败") {
            try await database.writer.read { try Self.conflictChoices(in: $0, studentId: studentId, term: term) }
        } ?? [:]
    }

    static func conflictChoices(in db: Database, studentId: String, term: AcademicTerm) throws -> [String: String] {
        Dictionary(
            try Row.fetchAll(
                db, sql: "SELECT groupKey, choice FROM schedule_conflict_choice WHERE studentId = ? AND year = ? AND term = ?",
                arguments: [studentId, term.year, term.term]
            ).map { ($0["groupKey"] as String, $0["choice"] as String) },
            uniquingKeysWith: { _, last in last }
        )
    }

    public func setConflictChoice(_ choice: String, groupKey: String, studentId: String, term: AcademicTerm) async throws {
        try await database.writer.write { db in
            try db.execute(
                sql: """
                INSERT INTO schedule_conflict_choice (studentId, year, term, groupKey, choice) VALUES (?, ?, ?, ?, ?)
                ON CONFLICT(studentId, year, term, groupKey) DO UPDATE SET choice = excluded.choice
                """,
                arguments: [studentId, term.year, term.term, groupKey, choice]
            )
        }
    }
}
