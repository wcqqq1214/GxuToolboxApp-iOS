import GxuAuth
import SwiftUI

struct EngTrainingView: View {
    private static let config = PracticeScreenConfig(
        title: "金工实训",
        demoArg: "-GxuEngDemo",
        needAccountMessage: "金工实训安排来自工程训练中心，请先在 设置 → 统一认证账号 登录",
        loadingMessage: "正在加载实训安排…",
        emptyTitle: "暂时没有金工实训安排",
        emptySystemImage: "wrench.and.screwdriver",
        emptyMessage: "安排发布后会显示在这里",
        siteURL: URL(string: "http://xlzxms.gxu.edu.cn/api/security-server/dietc/loginsso/student")!,
        siteLabel: "在工程训练中心查看"
    )

    var body: some View {
        PracticeListView(
            config: Self.config,
            cached: { await Self.repository($0, username: $1).cached(unifiedUsername: $1) },
            fetch: { try await Self.repository($0, username: $1).refresh(unifiedUsername: $1) }
        ) { days, today in
            Section {
                ForEach(days) { day in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(day.name.isEmpty ? "暂无安排" : day.name).font(.body.weight(.medium))
                        Text(practiceDateText(day.date)).font(.footnote).foregroundStyle(.secondary)
                    }
                    .practiceRowStyle(isPast: day.date < today)
                }
            } footer: {
                Text("实训名称按日期列对应，以工程训练中心的安排为准。")
            }
        }
    }

    @MainActor
    private static func repository(_ services: AppServices, username: String) -> EngTrainingRepository {
        #if DEBUG
        if CommandLine.arguments.contains(config.demoArg) { return EngTrainingRepository(database: services.database, client: DemoEng()) }
        #endif
        return EngTrainingRepository(database: services.database, client: LiveEngTrainingClient(unified: services.accounts.unified, username: username))
    }
}

#if DEBUG
private struct DemoEng: EngTrainingClient {
    func scheduleTable() async throws -> Data {
        func label(_ offset: Int) -> String {
            let d = Calendar.current.date(byAdding: .day, value: offset, to: .now)!
            return "\(Calendar.current.component(.month, from: d))月\(Calendar.current.component(.day, from: d))日"
        }
        let cells: [[String: Any]] = [
            ["startRow": 2, "startCol": 1, "colNumber": 1, "content": label(-6)],
            ["startRow": 2, "startCol": 2, "colNumber": 1, "content": label(2)],
            ["startRow": 2, "startCol": 3, "colNumber": 1, "content": label(3)],
            ["startRow": 9, "startCol": 1, "colNumber": 1, "content": "车工实训"],
            ["startRow": 9, "startCol": 2, "colNumber": 2, "content": "数控铣实训"],
        ]
        return try JSONSerialization.data(withJSONObject: ["datas": [cells], "message": "ok", "status": 200])
    }
}
#endif
