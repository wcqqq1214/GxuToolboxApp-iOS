import GxuAuth
import GxuDesign
import GxuFoundation
import SwiftUI

public struct PersonalInfoView: View {
    @Environment(\.services) private var services
    @State private var profile: UserProfile?
    @State private var isLoading = false
    @State private var error: GxuError?

    public init() {}

    private var displayedProfile: UserProfile? {
        profile ?? services.accounts.studentId.flatMap { services.profiles.cached(studentId: $0) }
    }

    public var body: some View {
        List {
            if let error, displayedProfile != nil {
                GxuStaleBanner(updatedAt: nil, message: error.userMessage)
                    .listRowInsets(EdgeInsets())
                    .gxuClearListRow()
            }
            if let p = displayedProfile {
                Section {
                    LabeledContent("姓名", value: p.name)
                    LabeledContent("学号", value: p.studentId)
                    LabeledContent("学院", value: p.college)
                    LabeledContent("专业", value: p.major)
                    LabeledContent("班级", value: p.className)
                    LabeledContent("入学年份", value: String(p.enrollmentYear))
                    LabeledContent("学制", value: "\(p.studyYears) 年")
                }
            }
        }
        .overlay {
            if displayedProfile == nil {
                if isLoading {
                    GxuLoadingView("正在加载…")
                } else if let error {
                    GxuErrorView(error.userMessage) { Task { await load() } }
                }
            }
        }
        .navigationTitle("个人信息")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task { await load() }
    }

    private func load() async {
        guard let id = services.accounts.studentId else { error = .notLoggedIn(.jw); return }
        if profile == nil { profile = services.profiles.cached(studentId: id) }
        isLoading = true
        defer { isLoading = false }
        do {
            profile = try await services.profiles.load(studentId: id)
            error = nil
        } catch is CancellationError {
            return
        } catch {
            self.error = error.gxuError
        }
    }
}
