import ActivityKit
import ClassWidgetKit
import SwiftUI
import WidgetKit

struct ClassLiveActivityWidget: Widget {
    private static let scheduleURL = URL(string: "gxutool://schedule")

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ClassActivityAttributes.self) { context in
            LockScreenClassView(state: context.state, isStale: context.isStale)
                .activityBackgroundTint(Color(uiColor: .secondarySystemBackground))
                .widgetURL(Self.scheduleURL)
        } dynamicIsland: { context in
            let state = context.state
            let stale = context.isStale
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Label(ClassActivityText.title(state, isStale: stale), systemImage: ClassActivityText.symbol(state, isStale: stale))
                            .font(.caption.weight(.semibold)).foregroundStyle(.tint)
                        Text(state.name).font(.headline).lineLimit(2)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    ClassCountdownText(state: state, isStale: stale)
                        .font(.title2.weight(.semibold)).monospacedDigit()
                        .multilineTextAlignment(.trailing)
                        .frame(width: 80, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(["\(state.beginText)–\(state.endText)", state.room].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(.secondary)
                        ClassProgressBar(state: state, isStale: stale)
                    }
                }
            } compactLeading: {
                symbolIcon(state, isStale: stale)
            } compactTrailing: {
                ClassCountdownText(state: state, isStale: stale)
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 48, alignment: .trailing)
            } minimal: {
                symbolIcon(state, isStale: stale)
            }
            .widgetURL(Self.scheduleURL)
        }
    }

    private func symbolIcon(_ state: ClassActivityAttributes.ContentState, isStale: Bool) -> some View {
        Image(systemName: ClassActivityText.symbol(state, isStale: isStale)).foregroundStyle(.tint)
    }
}
