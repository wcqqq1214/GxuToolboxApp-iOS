import Foundation
import GxuFoundation
import GxuStorage

struct ExamInfoRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "exam_info"
    var studentId: String
    var id: String
    var year: Int
    var term: Int
    var course: String
    var classroom: String
    var time: String
    var type: String
    var seat: String
    var updatedAt: Date

    var model: Exam {
        Exam(id: id, course: course, classroom: classroom, time: time, type: type, seat: seat)
    }
}

struct ScoreRecord: Codable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "score"
    var studentId: String
    var id: String
    var year: Int
    var term: Int
    var courseName: String
    var credit: Double?
    var score: Double?
    var teacherName: String
    var uploadAt: String
    var usualScoreJSON: String?
    var updatedAt: Date

    var model: Score {
        Score(
            id: id, year: year, term: term, courseName: courseName, credit: credit,
            score: score, teacherName: teacherName, uploadAt: uploadAt
        )
    }
}

public struct ExamRepository: Sendable {
    let database: AppDatabase

    public init(database: AppDatabase) { self.database = database }

    public static let migrations = FeatureMigrations(feature: "exam") { migrator in
        migrator.registerMigration("exam.v1.createExamInfo") { db in
            try db.create(table: "exam_info") { t in
                t.column("studentId", .text).notNull()
                t.column("id", .text).notNull()
                t.column("year", .integer).notNull()
                t.column("term", .integer).notNull()
                t.column("course", .text).notNull()
                t.column("classroom", .text).notNull()
                t.column("time", .text).notNull()
                t.column("type", .text).notNull()
                t.column("seat", .text).notNull()
                t.column("updatedAt", .datetime).notNull()
                t.primaryKey(["studentId", "year", "term", "id"])
            }
        }
        migrator.registerMigration("exam.v1.createScore") { db in
            try db.create(table: "score") { t in
                t.column("studentId", .text).notNull()
                t.column("id", .text).notNull()
                t.column("year", .integer).notNull()
                t.column("term", .integer).notNull()
                t.column("courseName", .text).notNull()
                t.column("credit", .double)
                t.column("score", .double)
                t.column("teacherName", .text).notNull()
                t.column("uploadAt", .text).notNull()
                t.column("usualScoreJSON", .text)
                t.column("updatedAt", .datetime).notNull()
                t.primaryKey(["studentId", "id"])
            }
            try db.create(index: "score_slice", on: "score", columns: ["studentId", "year", "term"])
        }
    }

    public func exams(studentId: String, term: AcademicTerm) async throws -> [Exam] {
        try await readExams(studentId: studentId, term: term)
    }

    public func replaceExams(_ exams: [Exam], studentId: String, term: AcademicTerm, now: Date = .now) async throws {
        try await database.writer.write { db in
            try ExamInfoRecord
                .filter(Column("studentId") == studentId && Column("year") == term.year && Column("term") == term.term)
                .deleteAll(db)
            for e in exams {
                try ExamInfoRecord(
                    studentId: studentId, id: e.id, year: term.year, term: term.term, course: e.course,
                    classroom: e.classroom, time: e.time, type: e.type, seat: e.seat, updatedAt: now
                ).save(db)
            }
        }
    }

    public func scores(studentId: String, year: Int, term: Int?) async throws -> [Score] {
        try await fetchScores(studentId: studentId, year: year, term: term)
    }

    public func lastSyncedAt(studentId: String, year: Int, term: Int?) async throws -> Date? {
        try await fetchLastSyncedAt(studentId: studentId, year: year, term: term)
    }

    public func replaceScores(_ scores: [Score], studentId: String, year: Int, term: Int, now: Date = .now) async throws {
        try await saveScores(scores, studentId: studentId, year: year, term: term, now: now)
    }

    public func allScores(studentId: String) async throws -> [Score] {
        try await fetchScores(studentId: studentId, year: nil, term: nil)
    }

    public func allLastSyncedAt(studentId: String) async throws -> Date? {
        try await fetchLastSyncedAt(studentId: studentId, year: nil, term: nil)
    }

    public func replaceAllScores(_ scores: [Score], studentId: String, now: Date = .now) async throws {
        try await saveScores(scores, studentId: studentId, year: nil, term: nil, now: now)
    }

    public func usualScores(studentId: String, scoreId: String) async throws -> [UsualScoreItem]? {
        let json = try await database.writer.read { db in
            try ScoreRecord.filter(Column("studentId") == studentId && Column("id") == scoreId).fetchOne(db)?.usualScoreJSON
        }
        guard let json,
              let items = ErrorLog.shared.attempt("cache", "解码平时成绩缓存失败", { try GxuJSON.decode([UsualScoreItem].self, from: Data(json.utf8)) }),
              !items.isEmpty
        else { return nil }
        return items
    }

    public func saveUsualScores(_ items: [UsualScoreItem], studentId: String, scoreId: String) async throws {
        guard !items.isEmpty else { return }
        let json = String(decoding: try GxuJSON.encode(items), as: UTF8.self)
        try await database.writer.write { db in
            _ = try ScoreRecord
                .filter(Column("studentId") == studentId && Column("id") == scoreId)
                .updateAll(db, Column("usualScoreJSON").set(to: json))
        }
    }

    public func allExams(studentId: String, now: Date = .now, calendar: Calendar = .current) async throws -> [ExamItem] {
        try await readExams(studentId: studentId, term: nil).map { ExamItem($0, now: now, calendar: calendar) }
    }

    public func nextExam(studentId: String, now: Date = .now, calendar: Calendar = .current) async throws -> ExamItem? {
        NextExam.pick(from: try await allExams(studentId: studentId, now: now, calendar: calendar))
    }

    public func examsNotEnded(studentId: String, limit: Int = 3, now: Date = .now, calendar: Calendar = .current) async throws -> [ExamItem] {
        Array(NextExam.notEnded(in: try await allExams(studentId: studentId, now: now, calendar: calendar)).prefix(limit))
    }

    private func readExams(studentId: String, term: AcademicTerm?) async throws -> [Exam] {
        try await database.writer.read { db in
            var request = ExamInfoRecord.filter(Column("studentId") == studentId)
            if let term {
                request = request.filter(Column("year") == term.year && Column("term") == term.term).order(Column("time"))
            }
            return try request.fetchAll(db).map(\.model)
        }
    }

    private static func scoreFilter(studentId: String, year: Int?, term: Int?) -> QueryInterfaceRequest<ScoreRecord> {
        var request = ScoreRecord.filter(Column("studentId") == studentId)
        if let year { request = request.filter(Column("year") == year) }
        if let term { request = request.filter(Column("term") == term) }
        return request
    }

    private func fetchScores(studentId: String, year: Int?, term: Int?) async throws -> [Score] {
        try await database.writer.read { db in
            try Self.scoreFilter(studentId: studentId, year: year, term: term)
                .order(Column("uploadAt").desc).fetchAll(db).map(\.model)
        }
    }

    private func fetchLastSyncedAt(studentId: String, year: Int?, term: Int?) async throws -> Date? {
        try await database.writer.read { db in
            try Self.scoreFilter(studentId: studentId, year: year, term: term)
                .select(max(Column("updatedAt")), as: Date?.self).fetchOne(db) ?? nil
        }
    }

    private func saveScores(_ scores: [Score], studentId: String, year: Int?, term: Int?, now: Date) async throws {
        try await database.writer.write { db in
            let rows = try Row.fetchAll(
                db,
                sql: "SELECT id, usualScoreJSON FROM score WHERE studentId = ? AND usualScoreJSON IS NOT NULL",
                arguments: [studentId]
            )
            let existingUsual = Dictionary(
                rows.map { ($0["id"] as String, $0["usualScoreJSON"] as String) },
                uniquingKeysWith: { first, _ in first }
            )
            try Self.scoreFilter(studentId: studentId, year: year, term: term).deleteAll(db)
            for s in scores {
                try ScoreRecord(
                    studentId: studentId, id: s.id, year: s.year, term: s.term, courseName: s.courseName,
                    credit: s.credit, score: s.score, teacherName: s.teacherName, uploadAt: s.uploadAt,
                    usualScoreJSON: existingUsual[s.id], updatedAt: now
                ).save(db)
            }
        }
    }
}
