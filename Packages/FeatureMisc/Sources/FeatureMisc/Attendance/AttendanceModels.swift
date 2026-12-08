import Foundation
import GxuAuth
import GxuFoundation
import GxuNetworking
import GxuStorage

public enum AttendanceCalendarID {
    public static func id(year: Int, term: Int) -> Int { 2 * year + term - 4033 }
}

public enum AttendanceState: Int, Sendable, Hashable {
    case normal = 1, late = 2, absent = 4, notStarted = 5, noNeed = 100, unknown = 0

    public init(id: Int?) { self = id.flatMap(AttendanceState.init(rawValue:)) ?? .unknown }

    public var label: String {
        switch self {
        case .normal: "正常"
        case .late: "迟到"
        case .absent: "缺勤"
        case .notStarted: "未开始"
        case .noNeed: "无需打卡"
        case .unknown: "状态未知"
        }
    }
}

public struct AttendanceRecord: Codable, Sendable, Hashable, Identifiable {
    public var date: String
    public var courseName: String
    public var roomName: String
    public var statusCode: Int?
    public var statusName: String
    public var periodText: String
    public var periodRange: String

    public var state: AttendanceState { AttendanceState(id: statusCode) }
    public var id: String { "\(date)|\(courseName)|\(periodRange)|\(statusName)" }
    public var isAbnormal: Bool { statusCode == 2 || statusCode == 4 }

    public init(date: String, courseName: String, roomName: String = "", statusCode: Int?, statusName: String = "", periodText: String = "", periodRange: String = "") {
        self.date = date
        self.courseName = courseName
        self.roomName = roomName
        self.statusCode = statusCode
        self.statusName = statusName
        self.periodText = periodText
        self.periodRange = periodRange
    }

    private enum CodingKeys: String, CodingKey { case date, courseName, roomName, statusCode, statusName, periodLabel, periodRange }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        date = c.lenientText(.date)
        courseName = c.lenientText(.courseName)
        roomName = c.lenientText(.roomName)
        statusCode = c.lenientInt(.statusCode)
        statusName = c.lenientText(.statusName)
        let label = c.lenientText(.periodLabel)
        periodRange = c.lenientText(.periodRange)
        periodText = label.isEmpty ? periodRange : label
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(date, forKey: .date)
        try c.encode(courseName, forKey: .courseName)
        try c.encode(roomName, forKey: .roomName)
        try c.encodeIfPresent(statusCode, forKey: .statusCode)
        try c.encode(statusName, forKey: .statusName)
        try c.encode(periodText, forKey: .periodLabel)
        try c.encode(periodRange, forKey: .periodRange)
    }
}

struct AttendanceRecordPage: Decodable, Sendable {
    var items: [AttendanceRecord]

    private enum CodingKeys: String, CodingKey { case items }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = (try? c.decodeIfPresent([AttendanceRecord].self, forKey: .items)) ?? []
    }
}

public struct AttendanceCourse: Sendable, Hashable, Identifiable {
    public var day: String
    public var name: String
    public var room: String
    public var firstPeriod: Int
    public var lastPeriod: Int
    public var id: String { "\(day)-\(firstPeriod),\(lastPeriod)" }
}

struct AttendanceSchedule: Decodable, Sendable {
    struct Row: Decodable, Sendable {
        struct Cell: Decodable, Sendable {
            var date: String
            var subjectId: Int?
            var subjectName: String
            var periods: [Int]
            var connectedCount: Int
            var roomName: String

            private enum CodingKeys: String, CodingKey { case date, subjectId, subjectName, periods, connectedCount, roomName }

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                date = c.lenientText(.date)
                subjectId = c.lenientInt(.subjectId)
                subjectName = c.lenientText(.subjectName)
                periods = (try? c.decodeIfPresent([Int].self, forKey: .periods)) ?? []
                connectedCount = c.lenientInt(.connectedCount) ?? 0
                roomName = c.lenientText(.roomName)
            }
        }

        var date: String
        var courses: [Cell]

        private enum CodingKeys: String, CodingKey { case date, courses }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            date = c.lenientText(.date)
            courses = (try? c.decodeIfPresent([Cell].self, forKey: .courses)) ?? []
        }
    }

    var totalWeeks: Int
    var rows: [Row]

    private enum CodingKeys: String, CodingKey { case totalWeeks, rows }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        totalWeeks = c.lenientInt(.totalWeeks) ?? 20
        rows = (try? c.decodeIfPresent([Row].self, forKey: .rows)) ?? []
    }

    func courses() -> [AttendanceCourse] {
        var result: [AttendanceCourse] = []
        for (rowIndex, row) in rows.enumerated() {
            for cell in row.courses {
                if (cell.subjectId == nil || cell.subjectId == 0) && cell.subjectName.isEmpty { continue }
                let day = String((cell.date.isEmpty ? row.date : cell.date).prefix(10))
                guard !day.isEmpty, !cell.subjectName.isEmpty else { continue }
                let begin = cell.periods.first ?? rowIndex + 1
                let end = cell.periods.last ?? begin + min(max(cell.connectedCount, 0), 100)
                guard begin != end else { continue }
                result.append(AttendanceCourse(day: day, name: cell.subjectName, room: cell.roomName, firstPeriod: begin, lastPeriod: end))
            }
        }
        return result
    }
}

enum AttendanceDay {
    static func parse(_ text: String, calendar: Calendar = .current) -> Date? {
        let calendar = calendar.gregorianEquivalent
        let parts = text.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let comps = DateComponents(year: parts[0], month: parts[1], day: parts[2])
        guard let date = calendar.date(from: comps) else { return nil }
        let back = calendar.dateComponents([.year, .month, .day], from: date)
        guard back.year == parts[0], back.month == parts[1], back.day == parts[2] else { return nil }
        return date
    }
}

public struct AttendanceSummary: Equatable, Sendable {
    public var normal = 0, late = 0, absent = 0, other = 0
    public var total: Int { normal + late + absent + other }

    public init(_ records: [AttendanceRecord]) {
        for r in records {
            switch r.state {
            case .normal: normal += 1
            case .late: late += 1
            case .absent: absent += 1
            case .notStarted, .noNeed, .unknown: other += 1
            }
        }
    }
}

public struct AttendanceAPI: Sendable {
    let backend: any BackendAPI

    public init(backend: any BackendAPI) { self.backend = backend }

    public func records(year: Int, term: Int) async throws -> [AttendanceRecord] {
        try await backend.getData(
            "/attendance/v2/personal",
            query: ["calendarId": String(AttendanceCalendarID.id(year: year, term: term)), "pageSize": "500", "orderBy": "day DESC"],
            auth: .attendance, as: AttendanceRecordPage?.self
        )?.items ?? []
    }

    func schedule(year: Int, term: Int, week: Int, userId: Int) async throws -> (courses: [AttendanceCourse], totalWeeks: Int)? {
        try await backend.getData(
            "/attendance/v2/schedule",
            query: ["calendarId": String(AttendanceCalendarID.id(year: year, term: term)), "currentWeek": String(week), "userId": String(userId)],
            auth: .attendance, as: AttendanceSchedule?.self
        ).map { ($0.courses(), $0.totalWeeks) }
    }
}

public enum AttendanceRecordCache {
    private static func key(_ studentId: String, _ year: Int, _ term: Int, _ attendanceUserId: Int?) -> SharedKey<[AttendanceRecord]> {
        SharedKey("attendance.records.v2.\(studentId).\(year).\(term).\(attendanceUserId.map(String.init) ?? "unknown")")
    }

    public static func cached(store: any SharedStore, studentId: String?, year: Int, term: Int, attendanceUserId: Int? = nil) -> [AttendanceRecord] {
        guard let studentId = clean(studentId) else { return [] }
        return store.value(key(studentId, year, term, attendanceUserId)) ?? []
    }

    @MainActor static func save(_ services: AppServices, _ records: [AttendanceRecord], year: Int, term: Int) {
        guard let studentId = clean(services.accounts.studentId) else { return }
        services.shared.set(records, for: key(studentId, year, term, services.accounts.attendance?.loginInfo?.userId))
    }

    @discardableResult
    @MainActor public static func refresh(services: AppServices, year: Int, term: Int) async -> [AttendanceRecord] {
        let studentId = clean(services.accounts.studentId)
        let attendanceUserId = services.accounts.attendance?.loginInfo?.userId
        let token = services.accounts.attendance?.token
        guard services.accounts.states[.attendance] == .authenticated, studentId != nil else { return [] }
        if let records = try? await AttendanceAPI(backend: services.backend).records(year: year, term: term),
           !Task.isCancelled, clean(services.accounts.studentId) == studentId,
           services.accounts.attendance?.loginInfo?.userId == attendanceUserId,
           services.accounts.attendance?.token == token {
            save(services, records, year: year, term: term)
            return records
        }
        return cached(store: services.shared, studentId: studentId, year: year, term: term, attendanceUserId: attendanceUserId)
    }

    private static func clean(_ id: String?) -> String? {
        guard let id = id?.trimmingCharacters(in: .whitespaces), !id.isEmpty else { return nil }
        return id
    }
}
