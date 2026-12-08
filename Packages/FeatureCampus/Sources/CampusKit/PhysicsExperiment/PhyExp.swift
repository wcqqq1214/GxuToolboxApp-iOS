import Foundation
import GxuAuth
import GxuFoundation
import GxuStorage
import ScheduleKit

package enum PracticeCache {
    package static func key(for unifiedUsername: String) -> String {
        "unified:" + unifiedUsername
    }

    package static func read<T: Decodable>(
        _ type: T.Type, table: String, unifiedUsername: String, label: String, in database: AppDatabase
    ) async -> [T] {
        await database.readJSON(
            type, sql: "SELECT json FROM \(table) WHERE studentId = ?", arguments: [key(for: unifiedUsername)],
            readContext: "读取\(label)缓存失败", decodeContext: "解码\(label)缓存失败"
        )
    }

    package static func replace<T: Encodable>(
        _ items: [(id: String, value: T)], table: String, unifiedUsername: String, in database: AppDatabase
    ) async throws {
        try await database.replaceJSON(table: table, studentId: key(for: unifiedUsername), items: items)
    }

    package static func validated(_ result: (Data, HTTPURLResponse)) throws -> Data {
        guard (200..<300).contains(result.1.statusCode) else { throw GxuError.http(status: result.1.statusCode, message: nil) }
        return result.0
    }
}

public struct PhyExperiment: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var week: String
    public var className: String
    public var dateText: String
    public var timeText: String
    public var courseName: String
    public var experimentName: String
    public var teacher: String
    public var location: String
    public var labName: String

    public func date(calendar: Calendar = .current) -> Date? {
        guard dateText.count == 8, let year = Int(dateText.prefix(4)), let month = Int(dateText.dropFirst(4).prefix(2)), let day = Int(dateText.suffix(2))
        else { return nil }
        let calendar = calendar.gregorianEquivalent
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else { return nil }
        let actual = calendar.dateComponents([.year, .month, .day], from: date)
        return actual.year == year && actual.month == month && actual.day == day ? date : nil
    }

    public var title: String { experimentName.isEmpty ? courseName : experimentName }
    public var place: String { location.isEmpty ? labName : location }
}

public enum PhyExpParser {
    public static func parse(_ data: Data) throws -> [PhyExperiment] { try parseRows(data).items }

    public static func parseRows(_ data: Data) throws -> (rowCount: Int, items: [PhyExperiment]) {
        guard let outer = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GxuError.decoding("物理实验数据格式不正确")
        }
        let inner: Any
        if let text = outer["d"] as? String, let innerData = text.data(using: .utf8),
           let parsed = try? JSONSerialization.jsonObject(with: innerData) {
            inner = parsed
        } else if let object = outer["d"] {
            inner = object
        } else {
            inner = outer
        }
        let rows: [[String: Any]]
        if let object = inner as? [String: Any], let list = object["data"] as? [[String: Any]] {
            rows = list
        } else if let list = inner as? [[String: Any]] {
            rows = list
        } else {
            throw GxuError.decoding("物理实验数据格式不正确")
        }
        return (rows.count, rows.compactMap(experiment(from:)))
    }

    private static func experiment(from row: [String: Any]) -> PhyExperiment? {
        let lowered = Dictionary(row.map { ($0.key.lowercased(), $0.value is NSNull ? "" : "\($0.value)") }, uniquingKeysWith: { first, _ in first })
        func value(_ key: String) -> String { (lowered[key] ?? "").trimmingCharacters(in: .whitespaces) }
        let date = value("skrq")
        guard !date.isEmpty else { return nil }
        return PhyExperiment(
            id: value("id").isEmpty ? "\(date)-\(value("sksj"))-\(value("xmmc"))" : value("id"),
            week: value("zc"), className: value("bjmc"), dateText: date, timeText: value("sksj"),
            courseName: value("kcmc"), experimentName: value("xmmc"),
            teacher: value("zjjsxm"), location: value("fjbh"), labName: value("sysmc")
        )
    }
}

public protocol PECClient: Sendable {
    func ruleManage() async throws -> Data
}

public struct LivePECClient: PECClient {
    let unified: UnifiedAuthSession?
    let username: String

    public init(unified: UnifiedAuthSession?, username: String) {
        self.unified = unified
        self.username = username
    }

    public func ruleManage() async throws -> Data {
        guard let unified else { throw GxuError.notLoggedIn(.unified) }
        var request = URLRequest(url: URL(string: "https://pec.gxu.edu.cn/LMSmini/teacher/UI/wxInterface/syjx.asmx/getRuleManage")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["page": 1, "limit": 100])
        return try PracticeCache.validated(try await unified.pecData(for: request, username: username))
    }
}

public struct PhyExpRepository: Sendable {
    private let database: AppDatabase
    private let client: any PECClient

    public init(database: AppDatabase, client: any PECClient) {
        self.database = database
        self.client = client
    }

    public func cached(unifiedUsername: String) async -> [PhyExperiment] {
        await Self.cached(database: database, unifiedUsername: unifiedUsername)
    }

    static func cached(database: AppDatabase, unifiedUsername: String) async -> [PhyExperiment] {
        Self.sorted(await PracticeCache.read(PhyExperiment.self, table: "phy_experiment", unifiedUsername: unifiedUsername, label: "物理实验", in: database))
    }

    @discardableResult
    public func refresh(unifiedUsername: String) async throws -> [PhyExperiment] {
        let parsed = try PhyExpParser.parseRows(try await client.ruleManage())
        if parsed.rowCount > 0, parsed.items.isEmpty { throw GxuError.decoding("物理实验数据格式不正确") }
        let list = Self.sorted(parsed.items)
        try await PracticeCache.replace(list.map { ($0.id, $0) }, table: "phy_experiment", unifiedUsername: unifiedUsername, in: database)
        return list
    }

    static func sorted(_ list: [PhyExperiment]) -> [PhyExperiment] {
        list.sorted { ($0.dateText, $0.timeText, $0.id) < ($1.dateText, $1.timeText, $1.id) }
    }
}

public enum PhyExpOverrides {
    public static let courseNameKeyword = "物理实验"

    public static func cached(database: AppDatabase, unifiedUsername: String?, calendar: Calendar = .current) async -> [OccurrenceOverride] {
        guard let unifiedUsername else { return [] }
        return overrides(for: await PhyExpRepository.cached(database: database, unifiedUsername: unifiedUsername), calendar: calendar)
    }

    static func overrides(for labs: [PhyExperiment], calendar: Calendar) -> [OccurrenceOverride] {
        labs.compactMap { lab in
            lab.date(calendar: calendar).map {
                OccurrenceOverride(date: $0, courseNameContains: courseNameKeyword, teacher: lab.teacher, venue: lab.place, displayName: lab.experimentName)
            }
        }
    }
}
