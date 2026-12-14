import SwiftUI

public struct ContentCard<Content: View>: View {
    private let padding: CGFloat
    private let content: Content

    public init(padding: CGFloat = GxuDesign.Layout.cardInset, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.content = content()
    }

    public var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                Color(.secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: GxuDesign.Radius.card, style: .continuous)
            )
    }
}

public struct GxuLoadingView: View {
    private let message: LocalizedStringKey
    public init(_ message: LocalizedStringKey = "加载中…") { self.message = message }

    public var body: some View {
        VStack(spacing: GxuDesign.Spacing.m) {
            ProgressView()
            Text(message).font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

public struct GxuEmptyView: View {
    private let title: LocalizedStringKey
    private let systemImage: String
    private let message: LocalizedStringKey?
    private let actionTitle: LocalizedStringKey?
    private let action: (() -> Void)?

    public init(
        _ title: LocalizedStringKey, systemImage: String, message: LocalizedStringKey? = nil,
        actionTitle: LocalizedStringKey? = nil, action: (() -> Void)? = nil
    ) {
        self.title = title
        self.systemImage = systemImage
        self.message = message
        self.actionTitle = actionTitle
        self.action = action
    }

    public var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            if let message { Text(message) }
        } actions: {
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(.borderedProminent)
            }
        }
    }
}

public struct GxuErrorView: View {
    private let message: String
    private let retry: (() -> Void)?

    public init(_ message: String, retry: (() -> Void)? = nil) {
        self.message = message
        self.retry = retry
    }

    public var body: some View {
        ContentUnavailableView {
            Label("出错了", systemImage: "exclamationmark.triangle")
        } description: {
            Text(message)
        } actions: {
            if let retry { Button("重试", action: retry).buttonStyle(.bordered) }
        }
    }
}

public struct GxuStaleBanner: View {
    private let updatedAt: Date?
    private let message: String?

    private static let timestampStyle = Date.FormatStyle(locale: Locale(identifier: "zh_Hans_CN")).month().day().hour().minute()

    public init(updatedAt: Date?, message: String? = nil) {
        self.updatedAt = updatedAt
        self.message = message
    }

    public var body: some View {
        HStack(spacing: GxuDesign.Spacing.s) {
            Image(systemName: "icloud.slash")
            VStack(alignment: .leading, spacing: 2) {
                if let message { Text(message) }
                if let updatedAt {
                    Text("上次更新于 \(updatedAt.formatted(Self.timestampStyle))")
                }
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .padding(.horizontal, GxuDesign.Spacing.l)
        .padding(.vertical, GxuDesign.Spacing.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.bar)
        .accessibilityElement(children: .combine)
    }
}

public struct GxuIconToggleButton: View {
    private let systemImage: String
    private let selectedSystemImage: String
    private let isSelected: Bool
    private let accessibilityLabel: LocalizedStringKey
    private let action: () -> Void

    public init(
        systemImage: String, selectedSystemImage: String? = nil, isSelected: Bool,
        accessibilityLabel: LocalizedStringKey, action: @escaping () -> Void
    ) {
        self.systemImage = systemImage
        self.selectedSystemImage = selectedSystemImage ?? systemImage
        self.isSelected = isSelected
        self.accessibilityLabel = accessibilityLabel
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Image(systemName: isSelected ? selectedSystemImage : systemImage)
                .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

public extension View {
    func gxuSectionHeader(leadingInset: CGFloat = GxuDesign.Layout.cardInset) -> some View {
        font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.leading, leadingInset)
            .accessibilityAddTraits(.isHeader)
    }

    func gxuClearListRow(minHeight: CGFloat? = nil) -> some View {
        frame(minHeight: minHeight).listRowBackground(Color.clear)
    }

    func gxuToast(_ message: Binding<String?>, duration: Duration = .seconds(2)) -> some View {
        modifier(GxuToastModifier(message: message, duration: duration))
    }
}

private struct GxuToastModifier: ViewModifier {
    @Binding var message: String?
    let duration: Duration

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let message {
                    Text(message)
                        .font(.subheadline)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, GxuDesign.Spacing.l)
                        .padding(.vertical, GxuDesign.Spacing.m)
                        .background(.regularMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(.separator))
                        .padding(.horizontal, GxuDesign.Layout.pageMargin)
                        .padding(.bottom, GxuDesign.Spacing.xl)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .accessibilityAddTraits(.updatesFrequently)
                        .task(id: message) {
                            try? await Task.sleep(for: duration)
                            if !Task.isCancelled { withAnimation { self.message = nil } }
                        }
                }
            }
            .animation(.snappy, value: message)
            .onChange(of: message) { _, new in
                if let new { AccessibilityNotification.Announcement(new).post() }
            }
    }
}
