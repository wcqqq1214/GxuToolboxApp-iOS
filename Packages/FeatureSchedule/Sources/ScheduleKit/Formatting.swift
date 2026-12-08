import Foundation

public enum WeekFormatter {
    public static func describe(_ weeks: [Int]) -> String {
        let sorted = Array(Set(weeks)).sorted()
        guard !sorted.isEmpty else { return "" }
        if sorted.count >= 3, zip(sorted, sorted.dropFirst()).allSatisfy({ $1 - $0 == 2 }) {
            return "\(sorted[0])-\(sorted[sorted.count - 1])周(\(sorted[0] % 2 == 1 ? "单" : "双"))"
        }
        return ranges(sorted).joined(separator: "、") + "周"
    }

    static func ranges(_ sorted: [Int]) -> [String] {
        var parts: [String] = []
        var index = 0
        while index < sorted.count {
            var last = index
            while last + 1 < sorted.count, sorted[last + 1] == sorted[last] + 1 { last += 1 }
            parts.append(last == index ? "\(sorted[index])" : "\(sorted[index])-\(sorted[last])")
            index = last + 1
        }
        return parts
    }
}

public enum LocationFormatter {
    public static func display(building: String, venue: String) -> String {
        let room = venue.trimmingCharacters(in: .whitespacesAndNewlines)
        let hall = building.trimmingCharacters(in: .whitespacesAndNewlines)
        if room.isEmpty { return hall }
        return (hall + room).contains("体育学院") ? fullText(building: hall, venue: room) : room
    }

    public static func fullText(building: String, venue: String) -> String {
        let full = building + venue
        guard full.contains("体育学院"), let index = full.firstIndex(where: { "北西东".contains($0) }) else { return full }
        return String(full[index...])
    }

    public static func blockText(venue: String, singleLine: Bool) -> String {
        singleLine ? venue : venue.replacingOccurrences(of: "-", with: "\n")
    }
}

public enum WeekdayName {
    public static func short(_ weekday: Int) -> String { ["一", "二", "三", "四", "五", "六", "日"][(weekday - 1 + 7) % 7] }
    public static func full(_ weekday: Int) -> String { "周" + short(weekday) }
}

extension CourseOccurrence {
    public var timeRangeText: String {
        guard let first = ClassPeriods.period(begin), let last = ClassPeriods.period(end) else { return "" }
        return "\(first.startText)–\(last.endText)"
    }

    public var sectionText: String { begin == end ? "第\(begin)节" : "第\(begin)-\(end)节" }
}
