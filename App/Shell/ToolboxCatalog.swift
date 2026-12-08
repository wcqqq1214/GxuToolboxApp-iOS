import ExamUI
import FeatureAccount
import FeatureCampus
import FeatureCourse
import FeatureMisc
import ScheduleUI
import SwiftUI

struct ToolboxItem: Identifiable {
    enum Section: String, CaseIterable, Identifiable {
        case info = "信息查询"
        case practice = "实践课"
        case notice = "通知"
        case evaluation = "教学评价"
        case other = "其他"
        var id: String { rawValue }
    }

    enum Action {
        case push(@MainActor () -> AnyView)
        case tab(AppTab)
    }

    let id: String
    let title: String
    let systemImage: String
    let section: Section
    let action: Action?

    var isAvailable: Bool { action != nil }

    @MainActor var pushedView: AnyView? {
        if case .push(let make)? = action { return make() }
        return nil
    }
}

enum ToolboxCatalog {
    private static func item(
        _ id: String, _ title: String, _ systemImage: String, _ section: ToolboxItem.Section,
        _ action: ToolboxItem.Action? = nil
    ) -> ToolboxItem {
        ToolboxItem(id: id, title: title, systemImage: systemImage, section: section, action: action)
    }

    private static func push<V: View>(
        _ id: String, _ title: String, _ systemImage: String, _ section: ToolboxItem.Section,
        _ destination: @MainActor @escaping () -> V
    ) -> ToolboxItem {
        item(id, title, systemImage, section, .push { AnyView(destination()) })
    }

    static let items: [ToolboxItem] = [
        item("schedule", "个人课表", "calendar", .info, .tab(.schedule)),
        push("classSchedule", "班级课表", "person.3", .info) { CampusFeature.makeClassScheduleView { AnyView(JwScheduleExportView(classSchedule: true)) } },
        push("exportSchedule", "导出课表", "square.and.arrow.up", .info) { ScheduleExportView() },
        push("examInfo", "考试考场", "building.2", .info) { ExamInfoView() },
        push("examScore", "考试成绩", "chart.bar.doc.horizontal", .info) { ScoreWithPendingView() },
        push("attendance", "考勤信息", "person.badge.clock", .info) { AttendanceView() },
        push("electiveStrategy", "校选课查漏", "checklist", .info) { ElectiveStrategyView() },
        push("teacherInfo", "教师查询", "person.text.rectangle", .info) { TeacherSearchView() },
        push("emptyClassroom", "空闲教室", "calendar.badge.clock", .info) { CampusFeature.makeEmptyClassroomView() },
        push("campusNetwork", "校园网用量", "wifi", .info) { AppComposition.makeCampusNetworkView() },
        push("phyExp", "物理实验课", "atom", .practice) { CampusFeature.makePhyExpView() },
        push("engTraining", "金工实训", "wrench.and.screwdriver", .practice) { CampusFeature.makeEngTrainingView() },
        push("timeShift", "调休信息", "calendar.badge.exclamationmark", .notice) { TimeShiftView() },
        push("holiday", "节假日", "sun.max", .notice) { HolidayView() },
        push("oaFiles", "学校文件", "doc.text", .notice) { AccountFeature.makeOAFilesView() },
        item("evaluation", "期末学生评价", "text.badge.checkmark", .evaluation),
        push("campusMap", "地图导航", "map", .other) { CampusFeature.makeMapNavigationView() },
        push("fullSchedule", "全校实时课表", "building.columns", .other) { CampusFeature.makeFullScheduleView() },
        push("floorPlan", "教学楼平面图", "building.2.crop.circle", .other) { CampusFeature.makeTeachBuildingMapView() },
    ]
}
