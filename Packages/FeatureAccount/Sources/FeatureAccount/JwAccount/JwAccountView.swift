import GxuAuth
import GxuFoundation
import SwiftUI

public struct JwAccountView: View {
    @Environment(\.services) private var services

    private let system: AuthSystem

    public init() { system = .jw }
    init(system: AuthSystem) { self.system = system }

    public var body: some View {
        Content(model: JwAccountModel(accounts: services.accounts, system: system))
    }

    private struct Content: View {
        @State var model: JwAccountModel
        @FocusState private var focus: Field?
        private enum Field { case username, password }

        var body: some View {
            Form {
                if model.isSignedIn {
                    signedInSection
                } else {
                    loginSection
                }
                if model.system == .jw { undergraduateTip }
            }
            .navigationTitle(model.copy.title)
            .navigationBarTitleDisplayMode(.inline)
            .task { model.prefillUsernameIfNeeded() }
            .onChange(of: model.needsRelogin) { model.prefillUsernameIfNeeded() }
        }

        private var undergraduateTip: some View {
            Section {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("全校本科生均可用")
                        Text("研究生还请移步至GXU研课表(gxu.app)")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } icon: {
                    Image(systemName: "graduationcap")
                }
            }
        }

        @ViewBuilder private var signedInSection: some View {
            Section {
                LabeledContent(model.copy.label, value: model.studentId ?? "")
            } footer: {
                Text(model.copy.footer)
            }
            Section {
                Button("退出登录", role: .destructive) { Task { await model.logout() } }
            }
        }

        @ViewBuilder private var loginSection: some View {
            Section {
                TextField(model.copy.user, text: $model.username)
                    .textContentType(.username)
                    .keyboardType(model.system == .jw ? .numberPad : .asciiCapable)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focus, equals: .username)
                    .submitLabel(.next)
                    .onSubmit { focus = .password }
                SecureField(model.copy.pass, text: $model.password)
                    .textContentType(.password)
                    .focused($focus, equals: .password)
                    .submitLabel(.go)
                    .onSubmit { Task { await model.submit() } }
            } header: {
                if model.needsRelogin { Text("需要重新登录：服务器拒绝了保存的账号或密码") }
            } footer: {
                Text(model.copy.footer)
                if let message = model.errorMessage {
                    Text(message).foregroundStyle(.red)
                }
            }
            Section {
                AsyncSubmitButton(title: "登录", isWorking: model.isWorking, disabled: !model.canSubmit) {
                    focus = nil
                    await model.submit()
                }
            }
        }
    }
}

#if DEBUG
import GxuTestSupport

#Preview("未登录") {
    NavigationStack { JwAccountView() }
        .environment(\.services, .preview(signedIn: false))
}
#Preview("已登录") {
    NavigationStack { JwAccountView() }
        .environment(\.services, .preview)
}
#endif
