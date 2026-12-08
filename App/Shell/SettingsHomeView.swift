import FeatureAccount
import GxuAuth
import GxuDesign
import GxuFoundation
import ImageIO
import PhotosUI
import SwiftUI

struct SettingsHomeView: View {
    private static let sourceRepositoryURL = URL(string: "https://github.com/wcqqq1214/GxuToolboxApp-iOS")!
    private static let jwPortalURL = URL(string: "https://jwxt2018.gxu.edu.cn/jwglxt/xtgl/index_initMenu.html")!

    @Environment(GxuTheme.self) private var theme
    @Environment(\.services) private var services

    var body: some View {
        @Bindable var theme = theme
        NavigationStack {
            List {
                Section("账号") {
                    NavigationLink("打开教务") { WebViewScreen(url: Self.jwPortalURL, title: "教务系统") }
                    NavigationLink { AccountFeature.makeRootView() } label: { AccountRow() }
                    NavigationLink("个人信息") { AccountFeature.makePersonalInfoView() }
                    accountLink("统一认证账号", system: .unified) { AccountFeature.makeUnifiedAccountView() }
                    accountLink("考勤账号", system: .attendance) { AccountFeature.makeAttendanceAccountView() }
                    accountLink("OA 账号", system: .oa) { AccountFeature.makeOAAccountView() }
                }

                Section("外观") {
                    Picker("外观模式", selection: $theme.appearance) {
                        ForEach(AppearanceMode.allCases) { Text($0.displayName).tag($0) }
                    }
                    accentPicker
                    BackgroundSettings(theme: theme)
                }

                Section("课表与考试") {
                    NavigationLink("课表外观") { ScheduleAppearanceSettingsView() }
                    NavigationLink("课程详情显示") { DetailFieldsSettingsView(kind: .course) }
                    NavigationLink("考试详情显示") { DetailFieldsSettingsView(kind: .exam) }
                }

                AnalyticsSettingsSection(tracker: services.analytics)

                Section("关于") {
                    NavigationLink { AppVersionListView() } label: {
                        LabeledContent("软件版本", value: appVersion)
                    }
                    Link(destination: Self.sourceRepositoryURL) {
                        HStack {
                            Label {
                                VStack(alignment: .leading) {
                                    Text("开源地址").foregroundStyle(.primary)
                                    Text(verbatim: "wcqqq1214/GxuToolboxApp-iOS").font(.footnote).foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: "chevron.left.forwardslash.chevron.right")
                            }
                            Spacer()
                            Image(systemName: "arrow.up.right").font(.footnote).foregroundStyle(.secondary).accessibilityHidden(true)
                        }
                    }
                    NavigationLink { AccountFeature.makeErrorLogView() } label: {
                        Label("诊断日志", systemImage: "stethoscope")
                    }
                    NavigationLink { AccountFeature.makeFeedbackView() } label: {
                        Label("意见反馈", systemImage: "bubble.left.and.text.bubble.right")
                    }
                }
            }
            .gxuPageBackground()
            .navigationTitle("设置")
        }
    }

    private var accentPicker: some View {
        VStack(alignment: .leading, spacing: GxuDesign.Spacing.s) {
            Text("主题色")
            HStack(spacing: GxuDesign.Spacing.m) {
                ForEach(GxuTheme.presets) { preset in
                    Button { theme.accentHex = preset.hex } label: {
                        Circle()
                            .fill(preset.color)
                            .frame(width: 32, height: 32)
                            .overlay {
                                if theme.accentHex == preset.hex {
                                    Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(.white)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(preset.name)
                    .accessibilityAddTraits(theme.accentHex == preset.hex ? .isSelected : [])
                }
            }
        }
        .padding(.vertical, GxuDesign.Spacing.xs)
    }

    private func accountLink<Destination: View>(
        _ title: LocalizedStringKey,
        system: AuthSystem,
        @ViewBuilder destination: () -> Destination
    ) -> some View {
        NavigationLink { destination() } label: {
            LabeledContent(title) {
                Text((services.accounts.states[system] ?? .noAccount).displayText).foregroundStyle(.secondary)
            }
        }
    }

    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "–"
        let build = info?["CFBundleVersion"] as? String ?? "–"
        return "\(version) (\(build))"
    }
}

private struct AnalyticsSettingsSection: View {
    let tracker: AnalyticsTracker
    @State private var isEnabled: Bool

    init(tracker: AnalyticsTracker) {
        self.tracker = tracker
        _isEnabled = State(initialValue: tracker.isEnabled)
    }

    var body: some View {
        Section {
            Toggle("分享使用统计", isOn: $isEnabled)
                .onChange(of: isEnabled) { _, newValue in tracker.isEnabled = newValue }
        } header: {
            Text("隐私")
        } footer: {
            Text("默认关闭。开启后向第三方服务发送应用启动、教务登录成功等使用事件和应用版本，事件内容不含学号或密码。关闭后停止发送新的统计请求，不影响正常使用。")
        }
    }
}

private struct AccountRow: View {
    @Environment(\.services) private var services
    @State private var profile: UserProfile?

    private var studentId: String? { services.accounts.studentId }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("教务账号")
                if let summary { Text(summary).font(.footnote).foregroundStyle(.secondary) }
            }
            Spacer(minLength: GxuDesign.Spacing.s)
            Text((services.accounts.states[.jw] ?? .noAccount).displayText).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .task(id: studentId) {
            guard let studentId else {
                profile = nil
                return
            }
            profile = services.profiles.cached(studentId: studentId)
            if let fresh = try? await services.profiles.profile(studentId: studentId, refresh: true) { profile = fresh }
        }
    }

    private var summary: String? {
        guard let studentId else { return nil }
        let college = profile?.studentId == studentId ? profile?.college ?? "" : ""
        return college.isEmpty ? studentId : "\(studentId) · \(college)"
    }
}

private struct BackgroundSettings: View {
    @Bindable var theme: GxuTheme
    @State private var selection: PhotosPickerItem?
    @State private var imageError = false

    var body: some View {
        PhotosPicker(selection: $selection, matching: .images) { Text("选择背景图") }
            .task(id: selection) {
                guard let selection else { return }
                let loaded = try? await selection.loadTransferable(type: Data.self)
                let image = if let loaded { await Self.thumbnail(loaded) } else { Data?.none }
                guard !Task.isCancelled else { return }
                if let image { theme.backgroundImage = image } else { imageError = true }
            }
            .alert("无法读取背景图", isPresented: $imageError) { Button("好", role: .cancel) {} }
        if theme.backgroundImage != nil {
            Slider(
                value: Binding(get: { theme.backgroundMask }, set: { theme.setBackgroundMask($0, persist: false) }),
                in: 0...1,
                step: 0.01
            ) {
                Text("背景蒙版透明度")
            } onEditingChanged: { editing in
                if !editing { theme.persistBackgroundMask() }
            }
            Button("重置背景", role: .destructive) {
                selection = nil
                theme.backgroundImage = nil
            }
        }
    }

    private nonisolated static func thumbnail(_ data: Data) async -> Data? {
        await Task.detached(priority: .userInitiated) {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 1600,
                  ] as CFDictionary) else { return nil }
            return UIImage(cgImage: image).jpegData(compressionQuality: 0.75)
        }.value
    }
}
