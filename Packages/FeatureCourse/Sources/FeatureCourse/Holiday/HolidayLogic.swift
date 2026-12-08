import Foundation
import GxuFoundation
import ScheduleKit

enum DayText {
    static func parse(_ text: String, calendar: Calendar) -> Date? {
        let calendar = calendar.gregorianEquivalent
        let parts = text.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let date = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else { return nil }
        let back = calendar.dateComponents([.year, .month, .day], from: date)
        guard back.year == parts[0], back.month == parts[1], back.day == parts[2] else { return nil }
        return date
    }

    static func monthDay(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.gregorianEquivalent.dateComponents([.month, .day], from: date)
        return "\(c.month ?? 0)月\(c.day ?? 0)日"
    }

    static func monthDayWeekday(_ date: Date, calendar: Calendar) -> String {
        let calendar = calendar.gregorianEquivalent
        let weekday = (calendar.component(.weekday, from: date) + 5) % 7
        return "\(monthDay(date, calendar: calendar))（周\(["一", "二", "三", "四", "五", "六", "日"][weekday])）"
    }

    static func parsedShifts(in campus: CampusCalendar, calendar: Calendar) -> [(work: Date, rest: Date)] {
        campus.timeShift.compactMap { rule in
            guard let work = parse(rule.workDate, calendar: calendar), let rest = parse(rule.restDate, calendar: calendar) else { return nil }
            return (work, rest)
        }
    }
}

struct HolidayEntry: Equatable, Identifiable {
    enum Status: Equatable { case ongoing, upcoming, past }

    var holiday: HolidayRange
    var from: Date
    var to: Date
    var status: Status
    var days: Int
    var makeupDays: [Date]
    var daysUntil: Int?

    var id: String { "\(holiday.title)@\(holiday.from)" }

    private static let gregorian = Calendar(identifier: .gregorian)

    var rangeText: String {
        let start = DayText.monthDay(from, calendar: Self.gregorian)
        return from == to ? start : "\(start)–\(DayText.monthDay(to, calendar: Self.gregorian))"
    }
}

enum HolidayPresentation {
    static func build(_ campus: CampusCalendar, now: Date, calendar: Calendar = .current) -> (current: [HolidayEntry], past: [HolidayEntry]) {
        let today = calendar.startOfDay(for: now)
        let shifts = DayText.parsedShifts(in: campus, calendar: calendar)
        let entries: [HolidayEntry] = campus.holidays.compactMap { h in
            guard let from = DayText.parse(h.from, calendar: calendar), let to = DayText.parse(h.to, calendar: calendar), from <= to else { return nil }
            let days = (calendar.dateComponents([.day], from: from, to: to).day ?? 0) + 1
            let status: HolidayEntry.Status = to < today ? .past : (from <= today ? .ongoing : .upcoming)
            let makeup = shifts.filter { $0.rest >= from && $0.rest <= to }.map(\.work).sorted()
            let until = status == .upcoming ? calendar.dateComponents([.day], from: today, to: from).day : nil
            return HolidayEntry(holiday: h, from: from, to: to, status: status, days: days, makeupDays: makeup, daysUntil: until)
        }
        return (entries.filter { $0.status != .past }.sorted { $0.from < $1.from }, entries.filter { $0.status == .past }.sorted { $0.to > $1.to })
    }
}

struct TimeShiftEntry: Equatable, Identifiable {
    var workDay: Date
    var restDay: Date
    var isPast: Bool
    var id: String { "\(workDay.timeIntervalSince1970)-\(restDay.timeIntervalSince1970)" }
}

enum TimeShiftPresentation {
    static func build(_ campus: CampusCalendar, now: Date, calendar: Calendar = .current) -> (current: [TimeShiftEntry], past: [TimeShiftEntry]) {
        let today = calendar.startOfDay(for: now)
        let all = DayText.parsedShifts(in: campus, calendar: calendar).map { TimeShiftEntry(workDay: $0.work, restDay: $0.rest, isPast: $0.work < today) }
        return (all.filter { !$0.isPast }.sorted { $0.workDay < $1.workDay }, all.filter(\.isPast).sorted { $0.workDay > $1.workDay })
    }
}
