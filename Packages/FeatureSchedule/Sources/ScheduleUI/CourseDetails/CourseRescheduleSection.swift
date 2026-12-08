import GxuDesign
import ScheduleKit
import SwiftUI

struct RescheduleArrangementSummary {
    let weeks: String
    let weekday: String
    let sections: String
    let venue: String
    let teacher: String

    init(_ arrangement: CourseReschedule.Arrangement) {
        weeks = Self.content(arrangement.weeks) ?? "未提供"
        weekday = Self.content(arrangement.weekday) ?? "未提供"
        sections = Self.content(arrangement.sections) ?? "未提供"
        venue = Self.content(arrangement.venueName) ?? "未提供"
        teacher = Self.content(arrangement.teacher) ?? "未提供"
    }

    static func content(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        return value
    }
}

struct CourseRescheduleSection: View {
    let records: [CourseReschedule]

    var body: some View {
        ForEach(records.indices, id: \.self) { index in
            let record = records[index]
            Section(records.count > 1 ? "调课通知 \(index + 1)" : "调课通知") {
                RescheduleArrangementView(stage: .before, summary: RescheduleArrangementSummary(record.before))
                RescheduleArrangementView(stage: .after, summary: RescheduleArrangementSummary(record.after))
                if let type = RescheduleArrangementSummary.content(record.type) { field("类型", type) }
                if let reason = RescheduleArrangementSummary.content(record.reason) { field("原因", reason) }
                if let category = RescheduleArrangementSummary.content(record.reasonCategory) { field("类别", category) }
            }
        }
    }

    private func field(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: GxuDesign.Spacing.xs) {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            Text(value).font(.body).textSelection(.enabled)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

private struct RescheduleArrangementView: View {
    enum Stage: String { case before = "调整前", after = "调整后" }

    let stage: Stage
    let summary: RescheduleArrangementSummary

    var body: some View {
        VStack(alignment: .leading, spacing: GxuDesign.Spacing.s) {
            Group {
                if stage == .after {
                    Label(stage.rawValue, systemImage: "checkmark.circle.fill").foregroundStyle(.tint)
                } else {
                    Text(stage.rawValue).foregroundStyle(.secondary)
                }
            }
            .font(.headline)
            .accessibilityAddTraits(.isHeader)
            field("周次", summary.weeks)
            field("星期", summary.weekday)
            field("节次", summary.sections)
            field("地点", summary.venue)
            field("教师", summary.teacher)
        }
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(stage.rawValue)
    }

    private func field(_ title: String, _ value: String) -> some View {
        let style: Color = stage == .after ? .primary : .secondary
        return LabeledContent { Text(value).foregroundStyle(style) } label: { Text(title).foregroundStyle(style) }
    }
}
