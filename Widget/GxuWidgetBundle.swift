import ClassWidgetKit
import GxuStorage
import ScheduleKit
import SwiftUI
import WidgetKit

@main
struct GxuWidgetBundle: WidgetBundle {
    var body: some Widget {
        ScheduleWidget()
        ClassLiveActivityWidget()
    }
}

struct ScheduleTimelineEntry: TimelineEntry {
    var content: ScheduleWidgetEntry
    var date: Date { content.date }
}

struct ScheduleProvider: TimelineProvider {
    private func snapshotData() -> (snapshot: NextCourses, hadClassesOn: Date?) {
        let store = UserDefaultsSharedStore()
        return (
            WidgetShared.currentSnapshot(store: store) ?? .empty(.missingSchedule, now: .now),
            store.value(WidgetShared.hadClassesDayKey)
        )
    }

    func placeholder(in context: Context) -> ScheduleTimelineEntry { ScheduleTimelineEntry(content: .sample) }

    func getSnapshot(in context: Context, completion: @escaping (ScheduleTimelineEntry) -> Void) {
        if context.isPreview { return completion(ScheduleTimelineEntry(content: .sample)) }
        let data = snapshotData()
        completion(ScheduleTimelineEntry(content: ScheduleTimeline.entry(at: .now, snapshot: data.snapshot, hadClassesOn: data.hadClassesOn)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ScheduleTimelineEntry>) -> Void) {
        let data = snapshotData()
        let (entries, reloadAfter) = ScheduleTimeline.entries(snapshot: data.snapshot, now: .now, hadClassesOn: data.hadClassesOn)
        completion(Timeline(entries: entries.map(ScheduleTimelineEntry.init), policy: .after(reloadAfter)))
    }
}

struct ScheduleWidget: Widget {
    static let kind = "com.gxutool.ios.widget.schedule"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: ScheduleProvider()) { entry in
            ScheduleWidgetView(entry: entry.content)
        }
        .configurationDisplayName("课表")
        .description("正在上的课和接下来的课。")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline])
    }
}
