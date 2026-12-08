import Foundation
import GxuFoundation
import GxuNetworking

public enum TeacherAvatarURL {
    public static func url(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var components = URLComponents(string: trimmed), components.host != nil else { return nil }
        if components.scheme == "http", let host = components.host, host == "gxu.edu.cn" || host.hasSuffix(".gxu.edu.cn") {
            components.scheme = "https"
        }
        return components.url
    }
}

public struct TeacherSummary: Decodable, Sendable, Hashable, Identifiable {
    public var id: String
    public var name: String
    public var unit: String
    public var picURL: String {
        didSet { avatarURL = TeacherAvatarURL.url(picURL) }
    }
    public private(set) var avatarURL: URL?

    public static func leader(_ leader: SchoolLeader) -> TeacherSummary {
        TeacherSummary(id: leader.id, name: leader.name, unit: SchoolLeaders.unit, picURL: leader.photoURL?.absoluteString ?? "")
    }

    public init(id: String, name: String, unit: String, picURL: String = "") {
        self.id = id
        self.name = name
        self.unit = unit
        self.picURL = picURL
        self.avatarURL = TeacherAvatarURL.url(picURL)
    }

    private enum CodingKeys: String, CodingKey { case id, name, unit, picUrl }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: c.lenientText(.id), name: c.lenientText(.name), unit: c.lenientText(.unit), picURL: c.lenientText(.picUrl))
    }
}

public struct TeacherSearchPage: Decodable, Sendable {
    public var list: [TeacherSummary]
    public var pages: Int
    public var total: Int

    private enum CodingKeys: String, CodingKey { case list, pages, total }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        list = (try? c.decodeIfPresent([TeacherSummary].self, forKey: .list)) ?? []
        pages = c.lenientInt(.pages) ?? 0
        total = c.lenientInt(.total) ?? list.count
    }
}

public struct TeacherDetail: Decodable, Sendable, Hashable {
    public struct Discipline: Decodable, Sendable, Hashable {
        public var category: String
        public var primary: String
        public var secondary: String

        private enum CodingKeys: String, CodingKey { case disciplineCategory, primaryDiscipline, secondary }

        public init(category: String = "", primary: String = "", secondary: String = "") {
            self.category = category
            self.primary = primary
            self.secondary = secondary
        }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            category = c.lenientText(.disciplineCategory)
            primary = c.lenientText(.primaryDiscipline)
            secondary = c.lenientText(.secondary)
        }
    }

    public struct Base: Decodable, Sendable, Hashable {
        public var name = "", sex = "", pic = "", politicalAffiliation = "", title = "", position = "", highestEducation = "", highestDegree = ""
        public var updatedAt: Int64?
        public var telephone = "", postalCode = "", email = "", qq = "", wechat = "", address = "", supervisor = ""
        public var disciplines: [Discipline] = []

        private enum CodingKeys: String, CodingKey {
            case name, sex, pic, politicalAffiliation, title, position, highestEducation, highestDegree
            case telephone, postalCode, email, qq, wechat, address, supervisor, supervisedDisciplines, updatedAt
        }

        public init() {}

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let fields: [(WritableKeyPath<Self, String>, CodingKeys)] = [
                (\.name, .name), (\.sex, .sex), (\.pic, .pic), (\.politicalAffiliation, .politicalAffiliation),
                (\.title, .title), (\.position, .position), (\.highestEducation, .highestEducation), (\.highestDegree, .highestDegree),
                (\.telephone, .telephone), (\.postalCode, .postalCode), (\.email, .email), (\.qq, .qq),
                (\.wechat, .wechat), (\.address, .address), (\.supervisor, .supervisor),
            ]
            for (path, key) in fields { self[keyPath: path] = c.lenientText(key) }
            disciplines = (try? c.decodeIfPresent([Discipline].self, forKey: .supervisedDisciplines)) ?? []
            if let v = try? c.decodeIfPresent(Double.self, forKey: .updatedAt), v.isFinite, abs(v) < 1e15, v > 0 {
                updatedAt = Int64(v)
            }
        }
    }

    public struct Academic: Decodable, Sendable, Hashable {
        public var employeeNumber = "", biography = "", coursesTaught = "", researchProjects = "", researchDirections = ""
        public var papers = "", books = "", patents = ""
        public var honorsAndAwards = "", admissionsInformation = "", academicAppointments = ""

        private enum CodingKeys: String, CodingKey {
            case employeeNumber, biography, coursesTaught, researchProjects, researchDirections, achievements
            case honorsAndAwards, admissionsInformation, academicAppointments
        }

        private enum AchievementKeys: String, CodingKey { case papers, books, patents }

        public init() {}

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let fields: [(WritableKeyPath<Self, String>, CodingKeys)] = [
                (\.employeeNumber, .employeeNumber), (\.biography, .biography), (\.coursesTaught, .coursesTaught),
                (\.researchProjects, .researchProjects), (\.researchDirections, .researchDirections),
                (\.honorsAndAwards, .honorsAndAwards), (\.admissionsInformation, .admissionsInformation),
                (\.academicAppointments, .academicAppointments),
            ]
            for (path, key) in fields { self[keyPath: path] = c.lenientText(key) }
            if let a = try? c.nestedContainer(keyedBy: AchievementKeys.self, forKey: .achievements) {
                papers = a.lenientText(.papers)
                books = a.lenientText(.books)
                patents = a.lenientText(.patents)
            }
        }
    }

    public var base: Base
    public var academic: Academic

    public init(base: Base = Base(), academic: Academic = Academic()) {
        self.base = base
        self.academic = academic
    }

    private enum CodingKeys: String, CodingKey { case baseInfo, academicProfile }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        base = (try? c.decodeIfPresent(Base.self, forKey: .baseInfo)) ?? Base()
        academic = (try? c.decodeIfPresent(Academic.self, forKey: .academicProfile)) ?? Academic()
    }
}

public struct TeacherSection: Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var text: String
}

public struct TeacherHeader: Equatable, Sendable {
    public var name: String
    public var badges: [String]
    public var infoLine: [String]
    public var address: String
    public var updatedAt: String

    public static func make(_ d: TeacherDetail, fallbackName: String, calendar: Calendar = .current) -> TeacherHeader {
        let sex = d.base.sex == "1" ? "男" : d.base.sex == "2" ? "女" : ""
        let updated = d.base.updatedAt.map { ms in
            let date = Date(timeIntervalSince1970: TimeInterval(ms) / 1000)
            let c = calendar.gregorianEquivalent.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            return String(format: "%04d-%02d-%02d %02d:%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0)
        } ?? ""
        return TeacherHeader(
            name: d.base.name.isEmpty ? fallbackName : d.base.name,
            badges: [d.base.title, d.academic.employeeNumber].filter { !$0.isEmpty },
            infoLine: [sex, d.base.politicalAffiliation, d.base.position].filter { !$0.isEmpty },
            address: d.base.address,
            updatedAt: updated
        )
    }
}

public enum TeacherSections {
    public static func build(_ d: TeacherDetail) -> [TeacherSection] {
        func lines(_ pairs: [(String, String)]) -> String {
            pairs.filter { !$0.1.isEmpty }.map { "\($0.0)：\($0.1)" }.joined(separator: "\n")
        }
        let subjects = d.base.disciplines.compactMap { item -> String? in
            let parts = [("门类", item.category), ("一级学科", item.primary), ("二级学科", item.secondary)].filter { !$0.1.isEmpty }
            return parts.isEmpty ? nil : parts.map { "\($0.0)：\($0.1)" }.joined(separator: "，")
        }.joined(separator: "\n")
        let entries: [(String, String, String)] = [
            ("education", "学历与导师类型", lines([
                ("最后学位", d.base.highestDegree), ("学历信息", d.base.highestEducation),
                ("导师类别", d.base.supervisor.replacingOccurrences(of: ",", with: "、")),
            ])),
            ("subjects", "指导学科", subjects),
            ("contact", "联系方式", lines([
                ("邮政编码", d.base.postalCode), ("Email", d.base.email), ("联系电话", d.base.telephone), ("QQ", d.base.qq), ("微信", d.base.wechat),
            ])),
            ("introduction", "个人简介", d.academic.biography),
            ("courses", "主讲课程", d.academic.coursesTaught),
            ("projects", "主持（参与）的主要科研项目", d.academic.researchProjects),
            ("research", "主要研究方向", d.academic.researchDirections),
            ("papers", "论文", d.academic.papers),
            ("books", "著作", d.academic.books),
            ("patents", "专利", d.academic.patents),
            ("honors", "荣誉与获奖", d.academic.honorsAndAwards),
            ("admissions", "招生信息", d.academic.admissionsInformation),
            ("partTime", "学术兼职", d.academic.academicAppointments),
        ]
        return entries.compactMap { $0.2.isEmpty ? nil : TeacherSection(id: $0.0, title: $0.1, text: $0.2) }
    }
}

public struct TeacherAPI: Sendable {
    let backend: any BackendAPI

    public init(backend: any BackendAPI) { self.backend = backend }

    public func search(_ keyword: String, page: Int = 1) async throws -> TeacherSearchPage {
        try await backend.getData("/teachers/search", query: ["q": keyword, "page": String(page)], auth: nil, as: TeacherSearchPage.self)
    }

    func profile(name: String, unit: String) async throws -> TeacherDetail? {
        try await backend.getData("/teachers/profile", query: ["name": name, "school": unit], auth: nil, as: TeacherDetail?.self)
    }
}
