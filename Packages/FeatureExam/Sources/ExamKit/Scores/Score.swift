import Foundation
import GxuFoundation

public struct Score: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var year: Int
    public var term: Int
    public var courseName: String
    public var credit: Double?
    public var score: Double?
    public var teacherName: String
    public var uploadAt: String

    public init(
        id: String, year: Int, term: Int, courseName: String,
        credit: Double?, score: Double?, teacherName: String = "", uploadAt: String = ""
    ) {
        self.id = id
        self.year = year
        self.term = term
        self.courseName = courseName
        self.credit = credit
        self.score = score
        self.teacherName = teacherName
        self.uploadAt = uploadAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, year, term, credit, score
        case courseName = "course_name"
        case teacherName = "teacher_name"
        case uploadAt = "upload_at"
        case courseNameCamel = "courseName"
        case teacherNameCamel = "teacherName"
        case uploadAtCamel = "uploadAt"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        year = try c.decode(Int.self, forKey: .year)
        term = try c.decodeIfPresent(Int.self, forKey: .term) ?? 0
        courseName = try c.decodeIfPresent(String.self, forKey: .courseName)
            ?? c.decodeIfPresent(String.self, forKey: .courseNameCamel) ?? ""
        credit = try c.decodeIfPresent(Double.self, forKey: .credit)
        score = try c.decodeIfPresent(Double.self, forKey: .score)
        teacherName = try c.decodeIfPresent(String.self, forKey: .teacherName)
            ?? c.decodeIfPresent(String.self, forKey: .teacherNameCamel) ?? ""
        uploadAt = try c.decodeIfPresent(String.self, forKey: .uploadAt)
            ?? c.decodeIfPresent(String.self, forKey: .uploadAtCamel) ?? ""
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(year, forKey: .year)
        try c.encode(term, forKey: .term)
        try c.encode(courseName, forKey: .courseName)
        try c.encodeIfPresent(credit, forKey: .credit)
        try c.encodeIfPresent(score, forKey: .score)
        try c.encode(teacherName, forKey: .teacherName)
        try c.encode(uploadAt, forKey: .uploadAt)
    }
}

struct ScorePage: Decodable, Sendable {
    var totalCount: Int?
    var totalPage: Int?
    var currentPage: Int?
    var items: [Score]
}

public struct UsualScoreItem: Codable, Hashable, Sendable {
    public var name: String
    public var ratio: String
    public var score: String

    public init(name: String, ratio: String, score: String) {
        self.name = name
        self.ratio = ratio
        self.score = score
    }

    public var hasRatio: Bool { ratio != "N/A" }
}

public struct ScoreGroup: Equatable, Identifiable, Sendable {
    public var year: Int
    public var term: Int
    public var scores: [Score]
    public var id: String { "\(year)-\(term)" }

    public var title: String {
        "\(year)–\(year + 1) " + (term == 1 ? "秋季" : term == 2 ? "春季" : "小学期")
    }

    private var order: Int { year * 10 + (term == 0 ? 3 : term) }

    public static func group(_ scores: [Score]) -> [ScoreGroup] {
        Dictionary(grouping: scores) { "\($0.year)-\($0.term)" }
            .values.map { ScoreGroup(year: $0[0].year, term: $0[0].term, scores: $0) }
            .sorted { $0.order > $1.order }
    }
}

public struct GpaResult: Equatable, Sendable {
    public var gpa: Double
    public var wam: Double
    public static let zero = GpaResult(gpa: 0, wam: 0)
}

public enum GpaCalculator {
    public static func calculate(_ scores: [Score]) -> GpaResult {
        var denominator = 0.0, gpaNumerator = 0.0, wamNumerator = 0.0
        for item in scores {
            guard let score = item.score, let credit = item.credit, score.isFinite, credit.isFinite else { continue }
            if score >= 60 { gpaNumerator += (score / 10 - 5) * credit }
            denominator += credit
            wamNumerator += credit * score
        }
        guard denominator > 0 else { return .zero }
        return GpaResult(gpa: gpaNumerator / denominator, wam: wamNumerator / denominator)
    }

    public static func format(_ value: Double) -> String {
        guard value.isFinite else { return "N/A" }
        let eps = value < 0 ? -1e-9 : 1e-9
        return String(format: "%.2f", ((value + eps) * 100).rounded(.toNearestOrAwayFromZero) / 100)
    }

    public static func pointText(for score: Double?) -> String {
        guard let score, score.isFinite else { return "N/A" }
        if score < 60 { return "0" }
        return format((score - 50) / 10)
    }
}

public struct RetakeResolution: Equatable, Sendable {
    public var counted: [Score]
    public var overridden: [Score]
    public var retakeIDs: Set<String>
}

public enum RetakeRule {
    public static func resolve(_ scores: [Score]) -> RetakeResolution {
        struct Key: Hashable { var name: String; var credit: Double? }
        var groups: [Key: [(index: Int, score: Score)]] = [:]
        for (index, score) in scores.enumerated() {
            groups[Key(name: score.courseName, credit: score.credit), default: []].append((index, score))
        }
        var kept = Set<String>()
        var retake = Set<String>()
        for group in groups.values {
            let scored = group.filter { $0.score.score != nil }
            guard let best = scored.max(by: { a, b in
                let (sa, sb) = (a.score.score ?? 0, b.score.score ?? 0)
                if sa != sb { return sa < sb }
                let (oa, ob) = (order(a.score), order(b.score))
                return oa == ob ? a.index < b.index : oa < ob
            }) else {
                group.forEach { kept.insert($0.score.id) }
                continue
            }
            kept.insert(best.score.id)
            if scored.count > 1 { retake.insert(best.score.id) }
        }
        return RetakeResolution(
            counted: scores.filter { kept.contains($0.id) },
            overridden: scores.filter { !kept.contains($0.id) },
            retakeIDs: retake
        )
    }

    private static func order(_ s: Score) -> (Int, Int, String) {
        (s.year, s.term == 0 ? 3 : s.term, s.uploadAt)
    }
}

public struct PendingCourse: Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var isLab: Bool
    public var courseId: String

    public init(id: String, name: String, isLab: Bool = false, courseId: String = "") {
        self.id = id
        self.name = name
        self.isLab = isLab
        self.courseId = courseId
    }

    public var displayName: String { name }

    public static func diff(selected: [PendingCourse], scoredIds: Set<String>) -> [PendingCourse] {
        let theoryCourseIds = Set(selected.filter { !$0.isLab && !$0.courseId.isEmpty }.map(\.courseId))
        return selected.filter { course in
            if scoredIds.contains(course.id) { return false }
            if course.isLab && theoryCourseIds.contains(course.courseId) { return false }
            return true
        }
    }
}

public protocol PendingCourseSource: Sendable {
    func pendingCourses(studentId: String, term: AcademicTerm, scoredClassIds: Set<String>) async -> [PendingCourse]
}
