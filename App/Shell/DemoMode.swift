#if DEBUG
import ExamKit
import Foundation
import GxuAuth
import GxuFoundation
import GxuNetworking
import GxuStorage
import ScheduleKit
import Synchronization

@MainActor
enum DemoMode {
    nonisolated static func attendanceMarks(now: Date = .now) -> [AttendanceMark] { DemoBackend.attendanceMarks(now: now) }
    static var isEnabled: Bool { DebugLaunch.flag("-GxuDemo") }
    static var simulatesOffline: Bool { DebugLaunch.flag("-GxuDemoOffline") }

    static let services: AppServices = {
        let client = BackendClient(session: BackendClient.makeSession(configuration: .ephemeral))
        let credentials = InMemoryCredentialStore([.jw: Credential(username: "2025000000", password: "demo")])
        let jw = JwSessionManager(credentials: credentials, transport: client)
        return AppServices(
            backend: simulatesOffline ? OfflineAfterBackend(wrapped: DemoBackend(), allowedCalls: 2) : DemoBackend(),
            database: try! AppDatabase.inMemory(features: FeatureRegistry.migrations),
            shared: UserDefaultsSharedStore(suiteName: nil),
            accounts: AccountCenter(credentials: credentials, jw: jw, states: [.jw: .authenticated], studentId: "2025000000")
        )
    }()
}

private final class OfflineAfterBackend: BackendAPI {
    private let wrapped: any BackendAPI
    private let remaining: Mutex<Int>

    init(wrapped: any BackendAPI, allowedCalls: Int) {
        self.wrapped = wrapped
        self.remaining = Mutex(allowedCalls)
    }

    private func consumeCall() throws {
        let allowed = remaining.withLock { value -> Bool in
            guard value > 0 else { return false }
            value -= 1
            return true
        }
        if !allowed { throw GxuError.network("") }
    }

    func get<T: Decodable & Sendable>(_ path: String, query: [String: String], auth: AuthSystem?, as type: T.Type) async throws -> T {
        try consumeCall()
        return try await wrapped.get(path, query: query, auth: auth, as: type)
    }

    func post<T: Decodable & Sendable, Body: Encodable & Sendable>(_ path: String, body: Body, auth: AuthSystem?, as type: T.Type) async throws -> T {
        try consumeCall()
        return try await wrapped.post(path, body: body, auth: auth, as: type)
    }
}

private struct DemoBackend: BackendAPI {
    private static func respond<V: Encodable, T: Decodable>(_ value: V, as type: T.Type) throws -> T {
        try GxuJSON.decode(type, from: try GxuJSON.encode(["data": value]))
    }

    private static func decodeData<T: Decodable>(_ body: String, as type: T.Type) throws -> T {
        try GxuJSON.decode(type, from: Data(#"{"data":\#(body)}"#.utf8))
    }

    private static func dayText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.string(from: date)
    }

    func get<T: Decodable & Sendable>(_ path: String, query: [String: String], auth: AuthSystem?, as type: T.Type) async throws -> T {
        switch path {
        case "/jw/profile/startDay":
            return try Self.respond(Self.startDays, as: type)
        case "/jw/schedule/personal":
            return try Self.respond(Self.schedule, as: type)
        case "/jw/exam":
            return try Self.respond(Self.exams, as: type)
        case "/jw/score":
            return try Self.respond(["items": Self.scores(query: query)], as: type)
        case "/jw/score/usual":
            return try Self.decodeData(#"[{"name":"平时成绩","ratio":"30","score":"90"}]"#, as: type)
        case "/feedback/public" where DebugLaunch.flag("-GxuDemoFeedbackPages"):
            let start = ((Int(query["page"] ?? "1") ?? 1) - 1) * 10 + 1
            let items = (start..<(start + 10)).map { id in
                #"{"id":\#(id),"type":"bug","feature":"score","content":"分页演示反馈第\#(id)条","status":"pending","adminNote":null,"createdAt":"2026-11-01T08:00:00Z","updatedAt":"2026-11-01T08:00:00Z"}"#
            }
            return try Self.decodeData(#"{"list":[\#(items.joined(separator: ","))],"meta":{"totalPages":3}}"#, as: type)
        case "/feedback/public", "/feedback/mine/2025000000":
            return try Self.decodeData(#"{"list":[{"id":1,"userId":"20******01","type":"bug","feature":"class_schedule","content":"演示反馈：希望考试详情可以复制。","status":"accept","adminNote":"演示回复：已支持复制考试信息。","createdAt":"2026-11-01T08:00:00Z","updatedAt":"2026-11-02T08:00:00Z"}],"meta":{"totalPages":1}}"#, as: type)
        case "/teachers/search":
            return try Self.decodeData(#"{"list":[{"id":"t1","name":"教师甲","unit":"数学与信息科学学院","picUrl":""}],"pages":1,"total":1}"#, as: type)
        default:
            throw GxuError.network("演示模式不支持 \(path)")
        }
    }

    func post<T: Decodable & Sendable, Body: Encodable & Sendable>(_ path: String, body: Body, auth: AuthSystem?, as type: T.Type) async throws -> T {
        switch path {
        case "/feedback":
            return try Self.decodeData(#"{"id":1}"#, as: type)
        case "/jw/profile":
            return try Self.decodeData(#"{"student_id":"2025000000","name":"演示同学","college":"土木建筑工程学院","major":"土木工程","class_name":"土木251","grade":"2025","study_years":"4"}"#, as: type)
        default:
            throw GxuError.network("演示模式不支持 \(path)")
        }
    }

    private static func scores(query: [String: String]) -> [Score] {
        let year = Calendar.current.component(.year, from: .now)
        let all = [
            Score(id: "demo-math-first", year: year - 1, term: 1, courseName: "高等数学", credit: 4, score: 58, teacherName: "教师甲"),
            Score(id: "demo-math-retake", year: year, term: 1, courseName: "高等数学", credit: 4, score: 86, teacherName: "教师乙"),
            Score(id: "demo-writing", year: year - 1, term: 2, courseName: "学术写作", credit: 2, score: 92, teacherName: "教师甲"),
            Score(id: "demo-unspecified", year: year - 1, term: 0, courseName: "创新实践", credit: 1, score: 90),
        ]
        let requestedYear = query["year"].flatMap(Int.init)
        let requestedTerm = query["term"].flatMap(Int.init)
        return all.filter { (requestedYear == nil || $0.year == requestedYear) && (requestedTerm == nil || $0.term == requestedTerm) }
    }

    private static var startDays: [TermStartDay] {
        let calendar = Calendar.current
        let weekStart = calendar.dateInterval(of: .weekOfYear, for: .now)!.start
        let monday = calendar.date(byAdding: .day, value: calendar.component(.weekday, from: weekStart) == 1 ? 1 : 0, to: weekStart)!
        let current = calendar.date(byAdding: .day, value: -5 * 7, to: monday)!
        let previous = calendar.date(byAdding: .day, value: -26 * 7, to: current)!
        let year = calendar.component(.year, from: current)
        return [
            TermStartDay(year: year, term: 1, day: dayText(current), week: 18, isCurrent: true),
            TermStartDay(year: year - 1, term: 2, day: dayText(previous), week: 18, isCurrent: false),
        ]
    }

    nonisolated static func attendanceMarks(now: Date = .now) -> [AttendanceMark] {
        let calendar = Calendar.current
        let slots: [(weekday: Int, periods: String)] = [(2, "1,2"), (3, "1,2"), (4, "3,4")]
        var marks: [AttendanceMark] = []
        for offset in -21...7 {
            guard let date = calendar.date(byAdding: .day, value: offset, to: now),
                  let slot = slots.first(where: { $0.weekday == calendar.component(.weekday, from: date) }) else { continue }
            let past = date < calendar.startOfDay(for: now)
            marks.append(AttendanceMark(date: dayText(date), periodRange: slot.periods, statusCode: past ? [1, 2, 4][marks.count % 3] : 5))
        }
        return marks
    }

    private static var exams: [Exam] {
        func day(_ offset: Int) -> String { dayText(Calendar.current.date(byAdding: .day, value: offset, to: .now)!) }
        return [
            Exam(id: "e1", course: "高等数学", classroom: "西3-406", time: "\(day(1))(09:00-11:00)", type: "期末考试", seat: "23"),
            Exam(id: "e2", course: "大学英语", classroom: "西2-302", time: "\(day(5))(14:30-16:30)", type: "期末考试", seat: "8"),
        ]
    }

    private static let schedule = Schedule(
        theoryList: [
            course("高等数学", 1, "1-2", Array(1...16), "西3-406", "教师甲", building: "西三教"),
            course("程序设计基础", 1, "1-2", [1, 3, 5, 7, 9, 11, 13, 15], "西3-501", "教师乙", building: "西三教"),
            course("高等数学", 3, "3-4", Array(1...16), "西3-406", "教师甲", building: "西三教"),
            course("大学英语", 2, "1-2", Array(1...16), "西2-302", "教师丙", building: "西二教"),
            course("数据结构", 2, "5-6", Array(1...16), "东1-201", "教师丁", building: "东一教"),
            course("数据结构", 4, "5-6", Array(1...16), "东1-201", "教师丁", building: "东一教"),
            course("线性代数", 4, "1-3", Array(1...12), "西3-407", "教师戊", building: "西三教"),
            course("大学物理实验", 3, "5-8", [3, 5, 7, 9, 11, 13], "物理实验室", "教师己", building: "实验楼"),
            course("体育", 5, "3-4", Array(1...16), "西体育馆", "教师庚", building: "体育学院"),
            course("马克思主义基本原理", 5, "1-2", Array(1...16), "西2-101", "教师辛", building: "西二教"),
            course("计算机网络", 4, "7-8", Array(1...16), "东1-305", "教师壬", building: "东一教"),
            course("大学生心理健康", 3, "9-11", Array(1...8), "网络教室", "网络教师", building: ""),
            course("摄影艺术", 6, "5-6", Array(1...12), "艺术楼A201", "教师癸", building: ""),
        ],
        practiceList: [PracticeCourse(courseName: "计算机网络原理实践", time: "1-16周", teacher: "教师丁")]
    )

    private static func course(_ name: String, _ weekday: Int, _ sections: String, _ weeks: [Int], _ venue: String, _ teacher: String, building: String) -> TheoryCourse {
        let parts = sections.split(separator: "-").map { Int($0)! }
        return TheoryCourse(
            building: building, venueName: venue, sectionRange: sections, begin: parts[0], end: parts[1],
            courseName: name, weeks: weeks, teacher: teacher, credits: "3", courseCategory: "专业必修",
            examMethod: "考试", weekday: weekday, enrollmentCount: 60, seatCount: 80
        )
    }
}
#endif
