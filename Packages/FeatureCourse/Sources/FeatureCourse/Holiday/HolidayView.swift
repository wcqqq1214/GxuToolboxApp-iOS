import GxuAuth
import GxuDesign
import ScheduleKit
import SwiftUI

private struct CampusCalendarList<Content: View>: View {
    @Environment(\.services) private var services
    @State private var campus: CampusCalendar?
    let title: String
    @ViewBuilder let content: (CampusCalendar) -> Content

    var body: some View {
        List {
            if let campus {
                content(campus)
            } else {
                GxuLoadingView("加载中…").gxuClearListRow(minHeight: 240)
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .gxuHidesTabChrome()
        .task { campus = await CampusCalendarRepository(database: services.database).current() }
    }
}

public struct HolidayView: View {
    @State private var kind: HolidayRange.Kind?

    public init() {}

    public var body: some View {
        CampusCalendarList(title: "节假日") { campus in
            let all = HolidayPresentation.build(campus, now: .now)
            let current = kind.map { k in all.current.filter { $0.holiday.kind == k } } ?? all.current
            let past = kind.map { k in all.past.filter { $0.holiday.kind == k } } ?? all.past
            if current.isEmpty && past.isEmpty {
                GxuEmptyView("暂无节假日安排", systemImage: "sun.max").gxuClearListRow()
            }
            section(current, title: "即将到来")
            section(past, title: "已结束")
            if kind == nil || kind == .school {
                Section {
                    Link("广西大学 2026—2027 学年校历", destination: URL(string: "https://jwc.gxu.edu.cn/info/1322/3850.htm")!)
                } header: {
                    Text("寒暑假来源")
                } footer: {
                    Text("寒暑假按校历标注的起始日列出，结束日取学生注册前一天；具体返校安排以学校通知为准。")
                }
            }
        }
        .toolbar {
            Menu {
                Picker("类型", selection: $kind) {
                    Text("全部").tag(HolidayRange.Kind?.none)
                    Text("全国").tag(HolidayRange.Kind?.some(.national))
                    Text("地方").tag(HolidayRange.Kind?.some(.local))
                    Text("学校").tag(HolidayRange.Kind?.some(.school))
                }
            } label: {
                Label(kind.map(Self.kindName) ?? "全部", systemImage: "line.3.horizontal.decrease")
            }
        }
    }

    static func kindName(_ kind: HolidayRange.Kind) -> String {
        switch kind {
        case .national: "全国"
        case .local: "地方"
        case .school: "学校"
        }
    }

    @ViewBuilder
    private func section(_ entries: [HolidayEntry], title: String) -> some View {
        if !entries.isEmpty {
            Section(title) { ForEach(entries) { HolidayRow(entry: $0) } }
        }
    }
}

private struct HolidayRow: View {
    let entry: HolidayEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(entry.holiday.title).font(.headline)
                Text(HolidayView.kindName(entry.holiday.kind)).font(.caption).foregroundStyle(.secondary)
                Spacer()
                if entry.status == .ongoing { Text("放假中").font(.subheadline).foregroundStyle(Color.accentColor) }
            }
            Text("\(entry.rangeText) · 共\(entry.days)天").font(.subheadline).foregroundStyle(.secondary)
            if !entry.makeupDays.isEmpty {
                let cal = Calendar.current
                Text("补班：" + entry.makeupDays.map { DayText.monthDayWeekday($0, calendar: cal) }.joined(separator: "、"))
                    .font(.subheadline).foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 2)
        .opacity(entry.status == .past ? 0.6 : 1)
    }
}

public struct TimeShiftView: View {
    public init() {}

    public var body: some View {
        CampusCalendarList(title: "调休补班") { campus in
            let p = TimeShiftPresentation.build(campus, now: .now)
            if p.current.isEmpty && p.past.isEmpty {
                GxuEmptyView("暂无调休补班安排", systemImage: "calendar.badge.clock").gxuClearListRow()
            }
            section(p.current, title: "即将补班")
            section(p.past, title: "已结束")
        }
    }

    @ViewBuilder
    private func section(_ entries: [TimeShiftEntry], title: String) -> some View {
        if !entries.isEmpty {
            Section(title) {
                ForEach(entries) { entry in
                    let cal = Calendar.current
                    VStack(alignment: .leading, spacing: 2) {
                        Text(DayText.monthDayWeekday(entry.workDay, calendar: cal)).font(.headline)
                        Text("按\(DayText.monthDayWeekday(entry.restDay, calendar: cal))的课表上课")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                    .opacity(entry.isPast ? 0.6 : 1)
                }
            }
        }
    }
}
