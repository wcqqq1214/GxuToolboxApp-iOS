import Foundation
import GxuFoundation

public struct AttendanceMark: Sendable, Hashable {
    public var date: String
    public var periodRange: String
    public var statusCode: Int?

    public init(date: String, periodRange: String, statusCode: Int?) {
        self.date = date
        self.periodRange = periodRange
        self.statusCode = statusCode
    }
}

public enum AttendanceStatus: Sendable, Hashable {
    case normal, late, absent, notStarted, noNeed

    init?(code: Int?) {
        switch code {
        case 1: self = .normal
        case 2: self = .late
        case 4: self = .absent
        case 5: self = .notStarted
        case 100: self = .noNeed
        default: return nil
        }
    }

    public var label: String {
        switch self {
        case .normal: "考勤正常"
        case .late: "迟到"
        case .absent: "缺勤"
        case .notStarted: "考勤未开始"
        case .noNeed: "无需打卡"
        }
    }
}

public struct AttendanceIndex: Sendable {
    private struct Key: Hashable { var day: Date; var begin: Int; var end: Int }
    private var statuses: [Key: AttendanceStatus] = [:]
    public let calendar: Calendar

    public init(_ marks: [AttendanceMark], calendar: Calendar) {
        self.calendar = calendar
        for mark in marks {
            guard let day = TermCalendar.parseDay(mark.date, calendar: calendar),
                  let (begin, end) = Self.periods(mark.periodRange),
                  let status = AttendanceStatus(code: mark.statusCode)
            else { continue }
            statuses[Key(day: day, begin: begin, end: end)] = status
        }
    }

    public var isEmpty: Bool { statuses.isEmpty }

    public func status(for occurrence: CourseOccurrence) -> AttendanceStatus? {
        guard !occurrence.course.isCustom, occurrence.manualAdjustmentID == nil else { return nil }
        return statuses[Key(day: calendar.startOfDay(for: occurrence.date), begin: occurrence.course.begin, end: occurrence.course.end)]
    }

    static func periods(_ text: String) -> (Int, Int)? {
        let parts = text.split(separator: ",", omittingEmptySubsequences: false).map { $0.trimmingCharacters(in: .whitespaces) }
        let numbers = parts.compactMap { $0.allSatisfy { $0.isASCII && $0.isNumber } ? Int($0) : nil }
        guard !parts.isEmpty, numbers.count == parts.count, numbers.allSatisfy({ (1...ClassPeriods.count).contains($0) }),
              let first = numbers.first, let last = numbers.last, last >= first else { return nil }
        return (first, last)
    }
}
