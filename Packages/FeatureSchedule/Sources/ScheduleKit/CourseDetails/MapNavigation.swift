import Foundation
import GxuFoundation

public enum CourseNavigation {
    public struct Target: Sendable, Hashable {
        public var text: String
        public var mapKeyword: String?

        public init(text: String, mapKeyword: String?) {
            self.text = text
            self.mapKeyword = mapKeyword
        }
    }

    public static func target(building: String, venue: String) -> Target? {
        guard !(building + venue).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let text = building.contains("体育学院") ? venue : "\(building) | \(venue)"
        return Target(text: text, mapKeyword: (building + venue).contains("体育学院") ? sportsKeyword(text) : nil)
    }

    static func sportsKeyword(_ location: String) -> String? {
        if location.contains("北") { return "广西大学行健图书馆行健馆" }
        if location.contains("西") { return "广西大学西校园综合体育馆" }
        if location.contains("东") { return "广西大学东校园体育场" }
        return nil
    }
}

public enum MapApp: String, Sendable, Hashable, CaseIterable {
    case apple, amap, baidu

    public var label: String {
        switch self {
        case .apple: "Apple 地图"
        case .amap: "高德地图"
        case .baidu: "百度地图"
        }
    }

    static let sourceApplication = "gxujwt"
    public static let probeKeyword = "广西大学"

    public func url(keyword: String) -> URL? {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        let (base, items): (String, [(String, String)]) = switch self {
        case .apple: ("https://maps.apple.com/", [("q", trimmed)])
        case .amap: ("iosamap://poi", [("sourceApplication", Self.sourceApplication), ("name", trimmed), ("dev", "0")])
        case .baidu: ("baidumap://map/place/search", [("query", trimmed), ("src", Self.sourceApplication)])
        }
        return URL(string: "\(base)?\(QueryString.encode(items))")
    }
}

public enum MapOpenPlan: Equatable, Sendable {
    case unparsed
    case noApp
    case open(keyword: String, apps: [MapApp])

    public static let unparsedMessage = "该地点暂不支持自动在地图打开"
    public static let noAppMessage = "当前未检测到地图应用，请安装后再试"
    public static func openFailedMessage(_ app: MapApp) -> String { "无法打开\(app.label)，请检查是否安装" }

    public static func make(keyword: String?, parsedFullName: String?, installed: [MapApp]) -> MapOpenPlan {
        let direct = keyword?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let target = direct.isEmpty ? (parsedFullName ?? "") : direct
        guard !target.isEmpty else { return .unparsed }
        guard !installed.isEmpty else { return .noApp }
        return .open(keyword: target, apps: installed)
    }
}
