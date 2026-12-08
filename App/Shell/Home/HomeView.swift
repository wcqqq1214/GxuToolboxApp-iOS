import ExamKit
import GxuAuth
import GxuDesign
import ScheduleKit
import SwiftUI

struct HomeView: View {
    let model: HomeModel
    let onRequestLogin: () -> Void
    @Environment(\.services) private var services

    var body: some View {
        NavigationStack {
            content
                .gxuPageBackground()
                .navigationTitle("今天")
                .navigationBarTitleDisplayMode(.large)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .needsLogin:
            GxuEmptyView(
                "还没有登录教务系统", systemImage: "person.crop.circle.badge.questionmark",
                message: "登录后即可查看今天的课和考试", actionTitle: "去登录", action: onRequestLogin
            )
        case .loading:
            GxuLoadingView("正在加载…")
        case .unavailable(let message):
            VStack(spacing: GxuDesign.Spacing.l) {
                TimelineView(.everyMinute) { context in
                    if let event = model.nextEvent(now: context.date) {
                        EventCard(event: event, now: context.date)
                            .padding(.horizontal, GxuDesign.Spacing.l)
                    }
                }
                GxuErrorView(message) { Task { await model.load(services: services, minimumInterval: 0) } }
            }
        case .ready:
            if let snapshot = model.snapshot {
                TimelineView(.everyMinute) { context in
                    HomeList(model: model, snapshot: snapshot, now: context.date)
                }
                .refreshable { await model.load(services: services, minimumInterval: 0) }
            }
        }
    }
}

struct NextEventAccessory: View {
    let model: HomeModel
    @Environment(\.gxuAccessoryCompact) private var compact

    var body: some View {
        TimelineView(.everyMinute) { context in
            if let event = model.nextEvent(now: context.date) {
                let trailing = event.trailingText(now: context.date, ongoingExamText: "进行中")
                let subtitle = compact ? "" : (event.detail(trailing: trailing, includeExtras: false) ?? "")
                HStack(alignment: .center, spacing: GxuDesign.Spacing.m) {
                    Image(systemName: event.icon).foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(event.accessoryTitle).font(.subheadline.weight(.semibold)).lineLimit(1)
                        if !subtitle.isEmpty { Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                    }
                    Spacer(minLength: GxuDesign.Spacing.s)
                    Text(trailing)
                        .font(.footnote.weight(.medium).monospacedDigit())
                        .foregroundStyle(event.isOngoing ? Color.green : .secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, GxuDesign.Spacing.l)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("next-event-accessory")
    }
}

private struct HomeList: View {
    let model: HomeModel
    let snapshot: ScheduleSnapshot
    let now: Date

    var body: some View {
        let plan = snapshot.todayPlan(now: now)
        let event = model.nextEvent(plan: plan, now: now)
        let finished = plan.courses.filter { plan.status(of: $0, now: now) == .finished }
        let remaining = plan.courses.filter { plan.status(of: $0, now: now) != .finished }
        let otherExams = model.exams(at: now).filter { exam in
            guard let end = exam.endsAt, now < end else { return false }
            if case .exam(let shown, _) = event { return shown.id != exam.id }
            return true
        }
        List {
            Section {} header: {
                dateHeader(plan)
                    .padding(.leading, -GxuDesign.Layout.cardInset)
                    .textCase(nil)
            }

            if let event {
                Section(event.isOngoing ? "正在进行" : "接下来") {
                    EventCard(event: event, now: now)
                }
            }

            switch plan.phase {
            case .beforeTerm(let days):
                Section { statusRow("距开学还有 \(days) 天", systemImage: "calendar.badge.clock", subtitle: "开学后这里会显示每天的课程") }
            case .afterTerm:
                Section { statusRow("本学期已结束", systemImage: "checkmark.seal", subtitle: "新学期的课表发布后会自动更新") }
            case .inTerm:
                if let note = plan.note { Section { noteRow(note) } }
                if !(plan.courses.isEmpty && plan.note != nil) {
                    Section(header: Text("今日课程"), footer: Text("课表更新于 \(snapshot.updatedAt.formatted(.dateTime.month().day().hour().minute().locale(RelativeTime.zhLocale)))")) {
                        if plan.courses.isEmpty {
                            statusRow("没有课", systemImage: "cup.and.saucer")
                        } else {
                            ForEach(remaining) { courseRow($0, status: plan.status(of: $0, now: now)) }
                            if !finished.isEmpty {
                                DisclosureGroup(remaining.isEmpty ? "全部结束（\(finished.count) 节）" : "已结束的课（\(finished.count)）") {
                                    ForEach(finished) { courseRow($0, status: .finished) }
                                }
                                .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if !plan.tomorrow.isEmpty {
                    Section("明天") { ForEach(plan.tomorrow) { courseRow($0, status: .upcoming) } }
                } else if remaining.isEmpty {
                    Section("明天") { statusRow("没有课", systemImage: "cup.and.saucer") }
                }
            }

            if !otherExams.isEmpty {
                Section("近期考试") { ForEach(otherExams) { examRow($0) } }
            }
        }
        .listSectionSpacing(.compact)
    }

    private func dateHeader(_ plan: TodayPlan) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(plan.date.formatted(.dateTime.month(.wide).day().weekday(.wide).locale(RelativeTime.zhLocale)))
                .font(.title3.weight(.semibold))
                .foregroundStyle(.primary)
            if let week = plan.week {
                Text("第 \(week) 周").font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func noteRow(_ note: TodayPlan.DayNote) -> some View {
        switch note {
        case .holiday(let name):
            Label("今天放假 · \(name)", systemImage: "sun.max").foregroundStyle(.green)
        case .rest:
            Label("调休休息日，今天没有课", systemImage: "moon.zzz").foregroundStyle(.green)
        case .makeup(let from):
            Label("补班：今天按\(from.formatted(.dateTime.month().day().weekday(.wide).locale(RelativeTime.zhLocale)))的课表上课", systemImage: "arrow.triangle.swap")
                .foregroundStyle(.orange)
        }
    }

    private func statusRow(_ title: String, systemImage: String, subtitle: String? = nil) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let subtitle { Text(subtitle).font(.footnote).foregroundStyle(.secondary) }
            }
        } icon: {
            Image(systemName: systemImage).frame(width: 28)
        }
        .foregroundStyle(.secondary)
        .padding(.vertical, 4)
    }

    private func courseRow(_ item: CourseOccurrence, status: TodayPlan.CourseStatus) -> some View {
        let colorHex = model.colors[item.course.courseName] ?? 0xC7CEEA
        return HStack(spacing: GxuDesign.Spacing.m) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(CourseTint(hex: colorHex).marker)
                .frame(width: 5, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.displayName).font(.body.weight(.medium))
                    if item.isMakeup { badge("补班", color: .orange) }
                    if status == .ongoing { badge("上课中", color: .green) }
                }
                Text(HomeEvent.dotJoined(item.sectionText, item.timeRangeText, item.course.locationText))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .opacity(status == .finished ? 0.45 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityValue(status == .finished ? "已结束" : status == .ongoing ? "进行中" : "")
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(color.opacity(0.15), in: Capsule())
    }

    private func examRow(_ item: ExamItem) -> some View {
        let when = item.date.map { $0.formatted(.dateTime.month().day().weekday().locale(RelativeTime.zhLocale)) + " " + RelativeTime.clock($0) } ?? item.exam.time
        return HStack(spacing: GxuDesign.Spacing.m) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.exam.course).font(.body.weight(.medium))
                Text(HomeEvent.dotJoined(when, item.exam.classroom, item.exam.seatText)).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if let countdown = item.countdownText(now: now) {
                Text(countdown).font(.footnote.weight(.semibold)).foregroundStyle(.orange)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct EventCard: View {
    let event: HomeEvent
    let now: Date

    var body: some View {
        let trailing = event.trailingText(now: now)
        VStack(alignment: .leading, spacing: GxuDesign.Spacing.s) {
            HStack(alignment: .firstTextBaseline) {
                if let caption = event.caption {
                    Text(caption).font(.footnote.weight(.semibold)).foregroundStyle(event.isOngoing ? .green : .secondary)
                } else {
                    Text(event.title).font(.title3.weight(.semibold))
                }
                Spacer()
                Text(trailing).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
            }
            if event.caption != nil { Text(event.title).font(.title3.weight(.semibold)) }
            if let detail = event.detail(trailing: trailing, includeExtras: true) {
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            if case .course(let item, true) = event {
                ProgressView(value: min(max(now.timeIntervalSince(item.startsAt) / item.endsAt.timeIntervalSince(item.startsAt), 0), 1))
                    .tint(.green)
            }
        }
        .padding(.vertical, GxuDesign.Spacing.xs)
        .accessibilityElement(children: .combine)
    }
}
