import GxuDesign
import GxuStorage
import SwiftUI

public enum CourseFeature {
    public static let migrations = FeatureMigrations(feature: "course") { migrator in
        SelectedCourseRepository.registerMigrations(&migrator)
        EvaluationTemplateRepository.registerMigrations(&migrator)
    }

    @MainActor
    public static func makeRootView() -> some View {
        List {
            NavigationLink { HolidayView() } label: { Label("节假日", systemImage: "sun.max") }
            NavigationLink { TimeShiftView() } label: { Label("调休补班", systemImage: "calendar.badge.clock") }
        }
        .navigationTitle("课程与通知")
    }
}

struct ListLoadStatus: View {
    var error: String?
    var staleMessage: String? = nil
    var updatedAt: Date? = nil
    var isEmpty: Bool
    var isLoading: Bool
    var loadingText: LocalizedStringKey
    var empty: (title: LocalizedStringKey, symbol: String, message: LocalizedStringKey?)? = nil
    var retry: () -> Void

    var body: some View {
        if let error {
            if isEmpty {
                GxuErrorView(error, retry: retry).gxuClearListRow()
            } else {
                GxuStaleBanner(updatedAt: updatedAt, message: staleMessage ?? error).gxuClearListRow()
            }
        }
        if isEmpty {
            if isLoading {
                GxuLoadingView(loadingText).gxuClearListRow(minHeight: 240)
            } else if error == nil, let empty {
                GxuEmptyView(empty.title, systemImage: empty.symbol, message: empty.message).gxuClearListRow()
            }
        }
    }
}
