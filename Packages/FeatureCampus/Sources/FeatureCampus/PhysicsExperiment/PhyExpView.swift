import CampusKit
import GxuAuth
import SwiftUI

struct PhyExpView: View {
    private static let config = PracticeScreenConfig(
        title: "物理实验课",
        demoArg: "-GxuPECDemo",
        needAccountMessage: "物理实验课来自物理实验教学中心，请先在 设置 → 统一认证账号 登录",
        loadingMessage: "正在加载实验课…",
        emptyTitle: "当前学期没有实验课",
        emptySystemImage: "atom",
        emptyMessage: "只能查询当前学期的实验课，过往学期的无法查询",
        siteURL: URL(string: "https://pec.gxu.edu.cn/Customer/MasterPage/UserCenterPage.html")!,
        siteLabel: "在物理实验中心查看"
    )

    var body: some View {
        PracticeListView(
            config: Self.config,
            cached: { await Self.repository($0, username: $1).cached(unifiedUsername: $1) },
            fetch: { try await Self.repository($0, username: $1).refresh(unifiedUsername: $1) }
        ) { list, today in
            let upcoming = list.filter { ($0.date().map { $0 >= today }) ?? true }
            let past = list.filter { ($0.date().map { $0 < today }) ?? false }
            if !upcoming.isEmpty {
                Section("即将上课") { ForEach(upcoming) { row($0, isPast: false) } }
            }
            if !past.isEmpty {
                Section("已结束") { ForEach(past) { row($0, isPast: true) } }
            }
        }
    }

    private func row(_ item: PhyExperiment, isPast: Bool) -> some View {
        let day = item.date().map(practiceDateText) ?? item.dateText
        let dateLine = [day, item.timeText].filter { !$0.isEmpty }.joined(separator: " ")
        let place = [item.place, item.teacher].filter { !$0.isEmpty }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 4) {
            Text(item.title).font(.body.weight(.medium))
            Text(dateLine).font(.footnote).foregroundStyle(.secondary)
            if !place.isEmpty { Text(place).font(.footnote).foregroundStyle(.secondary) }
        }
        .practiceRowStyle(isPast: isPast)
    }

    @MainActor
    private static func repository(_ services: AppServices, username: String) -> PhyExpRepository {
        #if DEBUG
        if CommandLine.arguments.contains(config.demoArg) { return PhyExpRepository(database: services.database, client: DemoPEC()) }
        #endif
        return PhyExpRepository(database: services.database, client: LivePECClient(unified: services.accounts.unified, username: username))
    }
}

#if DEBUG
private struct DemoPEC: PECClient {
    func ruleManage() async throws -> Data {
        func day(_ offset: Int) -> String {
            let f = DateFormatter()
            f.dateFormat = "yyyyMMdd"
            f.locale = Locale(identifier: "en_US_POSIX")
            return f.string(from: Calendar.current.date(byAdding: .day, value: offset, to: .now)!)
        }
        let rows = [
            ["ID": "D1", "SKRQ": day(-14), "SKSJ": "14:30-17:10", "XMMC": "示波器的使用", "ZJJSXM": "教师甲", "FJBH": "理科楼101"],
            ["ID": "D2", "SKRQ": day(3), "SKSJ": "14:30-17:10", "XMMC": "光栅衍射", "ZJJSXM": "教师乙", "FJBH": "理科楼203"],
            ["ID": "D3", "SKRQ": day(17), "SKSJ": "08:30-11:10", "XMMC": "迈克尔逊干涉仪", "ZJJSXM": "教师乙", "FJBH": "理科楼203"],
        ]
        let inner = String(data: try JSONSerialization.data(withJSONObject: ["data": rows]), encoding: .utf8)!
        return try JSONSerialization.data(withJSONObject: ["d": inner])
    }
}
#endif
