import Foundation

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
        var minBegin = items.first?.begin ?? 1
        var maxEnd = items.first?.end ?? 1
        for item in items.dropFirst() {
            if item.begin < minBegin { minBegin = item.begin }
            if item.end > maxEnd { maxEnd = item.end }
        }
        self.begin = minBegin
        self.end = maxEnd
        self.id = items.count == 1 ? items[0].id : items.map(\.id).joined(separator: "&")
    }
}

extension CourseOccurrence {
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
}

public enum ScheduleExpander {
    public static func occurrences(of schedule: Schedule, in term: TermCalendar) -> [CourseOccurrence] {
        let calendar = term.calendar
        var result: [(occurrence: CourseOccurrence, id: String)] = []
        for course in schedule.theoryList where course.isValid {
            guard let first = ClassPeriods.period(course.begin), let last = ClassPeriods.period(course.end) else { continue }
            for week in Set(course.weeks) where (1...TermCalendar.maximumWeeks).contains(week) {
                let day = term.date(week: week, weekday: course.weekday)
                guard
                    let start = calendar.date(bySettingHour: first.start.hour, minute: first.start.minute, second: 0, of: day),
                    let end = calendar.date(bySettingHour: last.end.hour, minute: last.end.minute, second: 0, of: day)
                else { continue }
                let occurrence = CourseOccurrence(course: course, week: week, date: day, startsAt: start, endsAt: end)
                result.append((occurrence, occurrence.id))
            }
        }
        return result.sorted { ($0.occurrence.startsAt, $0.id) < ($1.occurrence.startsAt, $1.id) }.map(\.occurrence)
    }

    public static func conflictGroups(_ items: [CourseOccurrence]) -> [ConflictGroup] {
        var groups: [[CourseOccurrence]] = []
        var currentEnd = 0
        let sorted = items.map { ($0, $0.id) }.sorted {
            ($0.0.begin, $0.0.end, $0.1) < ($1.0.begin, $1.0.end, $1.1)
        }
        for (item, _) in sorted {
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

public struct ScheduleIndex: Sendable {
    private struct WeekDay: Hashable {
        let week: Int
        let weekday: Int
    }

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
