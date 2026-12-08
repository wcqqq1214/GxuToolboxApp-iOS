import Foundation

public enum ClassPeriods {
    public struct Period: Sendable, Hashable {
        public let number: Int
        public let start: (hour: Int, minute: Int)
        public let end: (hour: Int, minute: Int)

        public var startText: String { String(format: "%02d:%02d", start.hour, start.minute) }
        public var endText: String { String(format: "%02d:%02d", end.hour, end.minute) }
        var startMinutes: Double { Double(start.hour * 60 + start.minute) }
        var endMinutes: Double { Double(end.hour * 60 + end.minute) }

        public static func == (lhs: Period, rhs: Period) -> Bool { lhs.number == rhs.number }
        public func hash(into hasher: inout Hasher) { hasher.combine(number) }
    }

    public static let all: [Period] = [
        (8, 0, 8, 45), (8, 55, 9, 40), (10, 0, 10, 45), (10, 55, 11, 40),
        (14, 30, 15, 15), (15, 20, 16, 5), (16, 25, 17, 10), (17, 15, 18, 0),
        (18, 10, 18, 55), (18, 45, 19, 30), (19, 40, 20, 25), (20, 30, 21, 15), (21, 20, 22, 5),
    ].enumerated().map { Period(number: $0 + 1, start: ($1.0, $1.1), end: ($1.2, $1.3)) }

    public static var count: Int { all.count }

    public static func period(_ number: Int) -> Period? {
        (1...count).contains(number) ? all[number - 1] : nil
    }

    public static func position(at date: Date, calendar: Calendar = .current) -> Double {
        timelinePosition(at: date, calendar: calendar, slots: all.map { ($0.startMinutes, $0.endMinutes) })
    }

    static func timeRange(begin: Int, end: Int, on day: Date, calendar: Calendar) -> (start: Date, end: Date)? {
        guard let first = period(begin), let last = period(end),
              let start = calendar.date(bySettingHour: first.start.hour, minute: first.start.minute, second: 0, of: day),
              let end = calendar.date(bySettingHour: last.end.hour, minute: last.end.minute, second: 0, of: day)
        else { return nil }
        return (start, end)
    }
}

public enum PeriodRows {
    public struct Row: Sendable, Hashable {
        public let index: Int
        public let first: Int
        public let last: Int
        public var isMerged: Bool { first != last }
        public var label: String { isMerged ? "\(first) - \(last)" : "\(first)" }
        public var startText: String { ClassPeriods.period(first)?.startText ?? "" }
        public var endText: String { ClassPeriods.period(last)?.endText ?? "" }
        var startMinutes: Double { ClassPeriods.period(first)?.startMinutes ?? 0 }
        var endMinutes: Double { ClassPeriods.period(last)?.endMinutes ?? 0 }
    }

    public static let all: [Row] = {
        var rows: [Row] = []
        var period = 1
        while period <= ClassPeriods.count {
            let last = period == 9 ? 10 : period
            rows.append(Row(index: rows.count + 1, first: period, last: last))
            period = last + 1
        }
        return rows
    }()

    public static var count: Int { all.count }

    public static func row(ofPeriod period: Int) -> Int {
        all.first { period >= $0.first && period <= $0.last }?.index ?? (period < 1 ? 1 : count)
    }

    public static func rows(begin: Int, end: Int) -> ClosedRange<Int> {
        row(ofPeriod: begin)...max(row(ofPeriod: begin), row(ofPeriod: end))
    }

    public static func position(at date: Date, calendar: Calendar = .current) -> Double {
        timelinePosition(at: date, calendar: calendar, slots: all.map { ($0.startMinutes, $0.endMinutes) })
    }
}

private func timelinePosition(at date: Date, calendar: Calendar, slots: [(start: Double, end: Double)]) -> Double {
    let c = calendar.dateComponents([.hour, .minute, .second], from: date)
    let minutes = Double((c.hour ?? 0) * 60 + (c.minute ?? 0)) + Double(c.second ?? 0) / 60
    guard let index = slots.lastIndex(where: { $0.start <= minutes }) else { return 0 }
    let slot = slots[index]
    if minutes >= slot.end { return Double(index + 1) }
    return Double(index) + (minutes - slot.start) / (slot.end - slot.start)
}
