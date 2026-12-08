import Foundation
import GxuFoundation
import GxuStorage

public struct ManualCourseAdjustment: Codable, Sendable, Hashable, Identifiable {
    public let id: String
    public let week: Int
    public let weekday: Int
    public let begin: Int
    public let end: Int
    public let location: String

    public init(sourceID: String, week: Int, weekday: Int, begin: Int, end: Int, location: String) {
        id = sourceID
        self.week = week
        self.weekday = weekday
        self.begin = begin
        self.end = end
        self.location = location.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var validationMessage: String? {
        if id.isEmpty { return "找不到原课次，请重新打开课程详情" }
        if !(1...TermCalendar.maximumWeeks).contains(week) { return "请选择有效的教学周" }
        if !(1...7).contains(weekday) { return "请选择星期" }
        if !(1...ClassPeriods.count).contains(begin) || !(1...ClassPeriods.count).contains(end) || end < begin {
            return "请选择有效的开始和结束节次"
        }
        if location.count > 200 { return "地点最多 200 字" }
        return nil
    }

    public static func apply(_ adjustments: [Self], to occurrences: [CourseOccurrence], term: TermCalendar) -> [CourseOccurrence] {
        guard !adjustments.isEmpty else { return occurrences }
        let byID = Dictionary(adjustments.filter { $0.validationMessage == nil }.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        guard !byID.isEmpty else { return occurrences }
        return occurrences.map { original in
            guard !original.course.isCustom, let adjustment = byID[original.id] else { return original }
            let date = term.date(week: adjustment.week, weekday: adjustment.weekday)
            guard let range = ClassPeriods.timeRange(begin: adjustment.begin, end: adjustment.end, on: date, calendar: term.calendar) else {
                return original
            }
            var course = original.course
            course.begin = adjustment.begin
            course.end = adjustment.end
            course.sectionRange = "\(adjustment.begin)-\(adjustment.end)"
            course.weekday = adjustment.weekday
            course.weeks = [adjustment.week]
            course.building = ""
            course.venueName = adjustment.location
            return CourseOccurrence(
                course: course, week: adjustment.week, date: date, startsAt: range.start, endsAt: range.end,
                weekday: adjustment.weekday, manualAdjustmentID: original.id, displayNameOverride: original.displayNameOverride
            )
        }.sorted { ($0.startsAt, $0.id) < ($1.startsAt, $1.id) }
    }
}

extension ScheduleRepository {
    public func manualCourseAdjustments(studentId: String, term: AcademicTerm) async -> [ManualCourseAdjustment] {
        await database.readJSON(
            ManualCourseAdjustment.self,
            sql: "SELECT json FROM schedule_manual_adjustment WHERE studentId = ? AND year = ? AND term = ? ORDER BY id",
            arguments: [studentId, term.year, term.term],
            readContext: "读取本地调课失败", decodeContext: "解码本地调课失败"
        )
    }

    static func manualCourseAdjustments(in db: Database, studentId: String, term: AcademicTerm, decoder: JSONDecoder = JSONDecoder()) throws -> [ManualCourseAdjustment] {
        try decodeTermJSON(
            ManualCourseAdjustment.self, in: db, table: "schedule_manual_adjustment", orderBy: "id",
            studentId: studentId, term: term, decodeContext: "解码本地调课失败", decoder: decoder
        )
    }

    public func saveManualCourseAdjustments(_ adjustments: [ManualCourseAdjustment], studentId: String, term: AcademicTerm) async throws {
        if let message = adjustments.compactMap(\.validationMessage).first { throw GxuError.invalidData(message) }
        try await upsertTermJSON(table: "schedule_manual_adjustment", studentId: studentId, term: term, items: adjustments.map { ($0.id, $0) })
    }

    public func deleteManualCourseAdjustment(id: String, studentId: String, term: AcademicTerm) async throws {
        try await deleteTermRow(table: "schedule_manual_adjustment", studentId: studentId, term: term, id: id)
    }
}
