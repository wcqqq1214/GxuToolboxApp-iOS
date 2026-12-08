import GxuAuth
import GxuDesign
import GxuFoundation
import ScheduleKit
import SwiftUI

struct ScheduleBoard: View {
    let model: ScheduleViewModel
    let onSelect: (ConflictGroup) -> Void
    var onSelectExam: (GridExam) -> Void = { _ in }
    @Environment(\.gxuAccessoryHeight) private var accessoryHeight

    var body: some View {
        VStack(spacing: 0) {
            WeekHeader(week: model.selectedWeek, termCalendar: model.termCalendar, makeupDays: model.makeupDays(inWeek: model.selectedWeek))
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(1...model.weekCount, id: \.self) { week in
                        WeekGridView(week: week, model: model, onSelect: onSelect, onSelectExam: onSelectExam)
                            .containerRelativeFrame(.horizontal)
                            .id(week)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: Binding(get: { model.selectedWeek }, set: { if let week = $0 { model.selectedWeek = week } }))
            .scrollIndicators(.hidden)
            .ignoresSafeArea(.container, edges: .bottom)
        }
        .overlay(alignment: .bottom) {
            if !model.isViewingCurrentWeek {
                GlassGroup {
                    GlassButton("回到本周", systemImage: "arrow.uturn.backward") {
                        withAnimation(.smooth) { model.selectedWeek = min(max(model.currentWeek, 1), model.weekCount) }
                    }
                }
                .padding(.bottom, GxuDesign.Spacing.m + accessoryHeight)
                .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
        }
        .animation(.smooth, value: model.isViewingCurrentWeek)
    }
}

struct ScheduleWeekTitle: View {
    @Bindable var model: ScheduleViewModel
    var terms: [AcademicTerm] = []
    var term: Binding<AcademicTerm>?

    var body: some View {
        Menu {
            Picker("跳转到", selection: $model.selectedWeek) {
                ForEach(1...model.weekCount, id: \.self) { Text("第 \($0) 周").tag($0) }
            }
            if let term, terms.count > 1 {
                Picker("学期", selection: term) {
                    ForEach(terms, id: \.self) { Text($0.displayName).tag($0) }
                }
            }
        } label: {
            VStack(spacing: 0) {
                Text("第 \(model.selectedWeek) 周")
                    .font(.headline)
                    .contentTransition(.numericText())
                    .animation(.snappy, value: model.selectedWeek)
                    .overlay(alignment: .trailing) {
                        Image(systemName: "chevron.down")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.secondary)
                            .offset(x: 16)
                    }
                Text(model.subtitle()).font(.caption2).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(.primary)
        }
        .tint(.primary)
        .accessibilityLabel("第 \(model.selectedWeek) 周，\(model.subtitle())，选择周次\(term == nil ? "" : "或学期")")
    }
}

public struct StaticScheduleView: View {
    private let schedule: Schedule
    private let termCalendar: TermCalendar
    @Environment(\.services) private var services
    @Environment(SchedulePreferencesStore.self) private var preferences
    @State private var model = ScheduleViewModel()
    @State private var detail: ConflictGroup?

    public init(schedule: Schedule, termCalendar: TermCalendar) {
        self.schedule = schedule
        self.termCalendar = termCalendar
    }

    public var body: some View {
        Group {
            if model.phase == .content {
                ScheduleBoard(model: model) { detail = $0 }
            } else {
                GxuLoadingView("正在加载课表…")
            }
        }
        .task(id: preferences.value.palette) {
            model.palette = preferences.value.palette
            let campus = await CampusCalendarRepository(database: services.database).current()
            model.loadStatic(schedule: schedule, termCalendar: termCalendar, campus: campus)
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                if model.phase == .content { ScheduleWeekTitle(model: model) }
            }
        }
        .sheet(item: $detail) { group in
            CourseDetailSheet(group: group, colors: model.colors, selected: group.items[0], onChoose: { _ in }, onEditActivity: { _ in })
        }
    }
}
