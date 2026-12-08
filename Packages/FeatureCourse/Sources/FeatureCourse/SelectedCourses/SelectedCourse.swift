import Foundation
import GxuAuth
import GxuFoundation
import GxuNetworking
import GxuStorage

public struct SelectedCourse: Codable, Hashable, Sendable, Identifiable {
    public var classId: String
    public var courseId: String
    public var courseName: String
    public var type: String
    public var selectionType: String
    public var classification: String
    public var belongTo: String
    public var system: String
    public var teacher: String
    public var teacherId: String
    public var credit: Double
    public var year: Int
    public var term: Int
    public var location: String

    public var id: String { "\(year)-\(term)-\(classId)" }
    public var isOnline: Bool { belongTo.contains("网络") || teacher == "网络教师" || teacherId == "000000" }
    public var isLab: Bool { type == "实验" }

    public init(
        classId: String, courseId: String = "", courseName: String, type: String = "", selectionType: String = "",
        classification: String = "", belongTo: String = "", system: String = "", teacher: String = "", teacherId: String = "",
        location: String = "", credit: Double, year: Int, term: Int
    ) {
        self.classId = classId
        self.courseId = courseId
        self.courseName = courseName
        self.type = type
        self.selectionType = selectionType
        self.classification = classification
        self.belongTo = belongTo
        self.system = system
        self.teacher = teacher
        self.teacherId = teacherId
        self.location = location
        self.credit = credit
        self.year = year
        self.term = term
    }

    private enum CodingKeys: String, CodingKey {
        case classId, courseId, courseName, type, selectionType, classification, belongTo, system, teacher, teacherId, location, credit, year, term
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        classId = c.lenientText(.classId)
        courseId = c.lenientText(.courseId)
        courseName = c.lenientText(.courseName)
        type = c.lenientText(.type)
        selectionType = c.lenientText(.selectionType)
        classification = c.lenientText(.classification)
        belongTo = c.lenientText(.belongTo)
        system = c.lenientText(.system)
        teacher = c.lenientText(.teacher)
        teacherId = c.lenientText(.teacherId)
        location = c.lenientText(.location)
        credit = c.lenientNumber(.credit) ?? 0
        year = c.lenientInt(.year) ?? 0
        term = c.lenientInt(.term) ?? 0
    }
}

private extension KeyedDecodingContainer {
    func lenientText(_ key: Key) -> String {
        if let v = try? decodeIfPresent(String.self, forKey: key) { return v.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let v = try? decodeIfPresent(Int.self, forKey: key) { return String(v) }
        if let v = try? decodeIfPresent(Double.self, forKey: key) { return String(v) }
        return ""
    }

    func lenientInt(_ key: Key) -> Int? {
        guard let v = lenientNumber(key), abs(v) < 1e15 else { return nil }
        return Int(v)
    }

    func lenientNumber(_ key: Key) -> Double? {
        if let v = try? decodeIfPresent(Double.self, forKey: key), v.isFinite { return v }
        if let v = try? decodeIfPresent(String.self, forKey: key), let d = Double(v.trimmingCharacters(in: .whitespaces)), d.isFinite { return d }
        return nil
    }
}

public enum SelectedCourseScope: Hashable, Sendable {
    case all
    case term(AcademicTerm)
}

public struct SelectedCourseAPI: Sendable {
    private struct Page: Decodable, Sendable { var items: [SelectedCourse] }

    let backend: any BackendAPI

    public init(backend: any BackendAPI) { self.backend = backend }

    public func list(_ scope: SelectedCourseScope) async throws -> [SelectedCourse] {
        var query: [String: String] = [:]
        if case .term(let t) = scope { query = ["year": String(t.year), "term": String(t.term)] }
        return try await backend.getData("/jw/selected-courses", query: query, as: Page?.self)?.items ?? []
    }
}

public struct SelectedCourseRepository: Sendable {
    let database: AppDatabase

    public init(database: AppDatabase) { self.database = database }

    static func registerMigrations(_ migrator: inout DatabaseMigrator) {
        migrator.registerMigration("course.v1.createSelectedCourse") { db in
            try db.create(table: "selected_course") { t in
                for col in ["studentId", "classId", "courseId", "courseName", "type", "selectionType", "classification", "belongTo", "system", "teacher", "teacherId"] {
                    t.column(col, .text).notNull()
                }
                t.column("year", .integer).notNull()
                t.column("term", .integer).notNull()
                t.column("credit", .double).notNull()
                t.column("updatedAt", .datetime).notNull()
                t.primaryKey(["studentId", "year", "term", "classId"])
            }
        }
        migrator.registerMigration("course.v2.addSelectedCourseLocation") { db in
            try db.alter(table: "selected_course") { t in
                t.add(column: "location", .text).notNull().defaults(to: "")
            }
        }
    }

    public func list(studentId: String, scope: SelectedCourseScope) async throws -> [SelectedCourse] {
        try await database.writer.read { db in
            let (whereSQL, args): (String, StatementArguments) = switch scope {
            case .all: ("studentId = ?", [studentId])
            case .term(let t): ("studentId = ? AND year = ? AND term = ?", [studentId, t.year, t.term])
            }
            return try Row.fetchAll(db, sql: "SELECT * FROM selected_course WHERE \(whereSQL) ORDER BY year DESC, term DESC, courseName", arguments: args).map { r in
                SelectedCourse(
                    classId: r["classId"], courseId: r["courseId"], courseName: r["courseName"], type: r["type"],
                    selectionType: r["selectionType"], classification: r["classification"], belongTo: r["belongTo"],
                    system: r["system"], teacher: r["teacher"], teacherId: r["teacherId"], location: r["location"],
                    credit: r["credit"], year: r["year"], term: r["term"]
                )
            }
        }
    }

    public func replaceAll(_ items: [SelectedCourse], studentId: String, now: Date = .now) async throws {
        try await replace(items, studentId: studentId, term: nil, now: now)
    }

    public func replaceTerm(_ items: [SelectedCourse], studentId: String, term: AcademicTerm, now: Date = .now) async throws {
        if let bad = items.first(where: { $0.year != term.year || $0.term != term.term }) {
            throw GxuError.invalidData("已选课程返回范围不一致：请求 \(term.year)/\(term.term)，实际 \(bad.year)/\(bad.term)")
        }
        try await replace(items, studentId: studentId, term: term, now: now)
    }

    private func replace(_ items: [SelectedCourse], studentId: String, term: AcademicTerm?, now: Date) async throws {
        var index: [String: Int] = [:]
        var deduped: [SelectedCourse] = []
        for c in items {
            guard !c.classId.isEmpty else { throw GxuError.invalidData("已选课程缺少教学班标识") }
            guard (1...3).contains(c.term), c.year > 0 else { throw GxuError.invalidData("已选课程学年学期无效：\(c.year)/\(c.term)") }
            if let i = index[c.id] { deduped[i] = c } else { index[c.id] = deduped.count; deduped.append(c) }
        }
        try await database.writer.write { [deduped] db in
            if let term {
                try db.execute(sql: "DELETE FROM selected_course WHERE studentId = ? AND year = ? AND term = ?", arguments: [studentId, term.year, term.term])
            } else {
                try db.execute(sql: "DELETE FROM selected_course WHERE studentId = ?", arguments: [studentId])
            }
            let insertSQL = """
                INSERT OR REPLACE INTO selected_course
                (studentId, year, term, classId, courseId, courseName, type, selectionType, classification, belongTo, system, teacher, teacherId, location, credit, updatedAt)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """
            for c in deduped {
                try db.execute(
                    sql: insertSQL,
                    arguments: [
                        studentId, c.year, c.term, c.classId, c.courseId, c.courseName, c.type, c.selectionType,
                        c.classification, c.belongTo, c.system, c.teacher, c.teacherId, c.location, c.credit, now,
                    ]
                )
            }
        }
    }
}
