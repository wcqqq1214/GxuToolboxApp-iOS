import Foundation

public enum WeekParser {
    public static func parse(_ text: String) -> [Int] {
        parse(text, within: nil)
    }

    static func parse(_ text: String, within bounds: ClosedRange<Int>?) -> [Int] {
        var result = Set<Int>()
        for segment in text.split(separator: ",") {
            let clean = stripNoise(segment)
            guard !clean.isEmpty else { continue }
            if clean.contains("-") {
                let endpoints = clean.split(separator: "-", omittingEmptySubsequences: false).map { Int($0.trimmingCharacters(in: .whitespaces)) }
                guard endpoints.count == 2, let start = endpoints[0], let end = endpoints[1], start <= end,
                      bounds?.contains(start) != false, bounds?.contains(end) != false else { continue }
                if segment.contains("(单)") {
                    for w in start...end where w % 2 == 1 { result.insert(w) }
                } else if segment.contains("(双)") {
                    for w in start...end where w % 2 == 0 { result.insert(w) }
                } else {
                    result.formUnion(start...end)
                }
            } else if let week = Int(clean), bounds?.contains(week) != false {
                result.insert(week)
            }
        }
        return result.sorted()
    }

    private static func stripNoise(_ segment: Substring) -> String {
        var out = ""
        out.reserveCapacity(segment.count)
        var i = segment.startIndex
        while i < segment.endIndex {
            let ch = segment[i]
            if ch == "周" {
                i = segment.index(after: i)
                continue
            }
            if ch == "(" {
                var j = segment.index(after: i)
                var closed = false
                while j < segment.endIndex {
                    let inner = segment[j]
                    if inner == ")" {
                        i = segment.index(after: j)
                        closed = true
                        break
                    }
                    if inner == "\n" || inner == "\r" {
                        break
                    }
                    j = segment.index(after: j)
                }
                if closed { continue }
            }
            out.append(ch)
            i = segment.index(after: i)
        }
        return out.trimmingCharacters(in: .whitespaces)
    }
}
