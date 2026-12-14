import SwiftUI

public extension View {
    @ViewBuilder
    func gxuGlass<S: InsettableShape>(in shape: S, tint: Color? = nil, interactive: Bool = false) -> some View {
        if GxuDesign.useModernGlass, #available(iOS 26, *) {
            let base = tint.map { Glass.regular.tint($0) } ?? .regular
            glassEffect(interactive ? base.interactive() : base, in: shape)
        } else {
            background {
                shape.fill(.regularMaterial)
                if let tint { shape.fill(tint.opacity(0.35)) }
            }
            .overlay { shape.strokeBorder(.separator.opacity(0.6), lineWidth: 0.5) }
            .shadow(color: .black.opacity(0.08), radius: 8, y: 2)
        }
    }

    func gxuGlass(tint: Color? = nil, interactive: Bool = false) -> some View {
        gxuGlass(in: Capsule(), tint: tint, interactive: interactive)
    }

    @ViewBuilder
    func gxuGlassID(_ id: some Hashable & Sendable, in namespace: Namespace.ID) -> some View {
        if GxuDesign.useModernGlass, #available(iOS 26, *) {
            glassEffectID(id, in: namespace)
        } else {
            self
        }
    }

    @ViewBuilder
    func gxuTabBarFixed() -> some View {
        if GxuDesign.useModernGlass, #available(iOS 26, *) {
            tabBarMinimizeBehavior(.never)
        } else {
            self
        }
    }

    func gxuHidesTabChrome() -> some View {
        toolbar(.hidden, for: .tabBar).preference(key: HidesTabChromeKey.self, value: true)
    }

    func gxuAccessoryInset() -> some View {
        modifier(LegacyAccessoryInsetModifier())
    }

    @ViewBuilder
    func gxuTabAccessory<Accessory: View>(isEnabled: Bool = true, @ViewBuilder _ accessory: () -> Accessory) -> some View {
        if GxuDesign.useModernGlass, #available(iOS 26.1, *) {
            tabViewBottomAccessory(isEnabled: isEnabled) { AccessoryHost(content: accessory()) }
        } else if GxuDesign.useModernGlass, #available(iOS 26, *) {
            tabViewBottomAccessory {
                if isEnabled { AccessoryHost(content: accessory()) }
            }
        } else {
            environment(\.gxuLegacyAccessory, isEnabled ? AnyView(accessory()) : nil)
        }
    }
}

extension EnvironmentValues {
    @Entry var gxuLegacyAccessory: AnyView? = nil

    @Entry public var gxuAccessoryHeight: CGFloat = 0

    @Entry public var gxuAccessoryCompact: Bool = false
}

private struct HidesTabChromeKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

private struct LegacyAccessoryInsetModifier: ViewModifier {
    @Environment(\.gxuLegacyAccessory) private var accessory
    @State private var height: CGFloat = 0
    @State private var hidden = false

    func body(content: Content) -> some View {
        content
            .onPreferenceChange(HidesTabChromeKey.self) { hidden = $0 }
            .environment(\.gxuAccessoryHeight, accessory == nil || hidden ? 0 : height)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let accessory, !hidden {
                    accessory
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, GxuDesign.Spacing.s)
                        .background(.bar)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
                }
            }
    }
}

@available(iOS 26, *)
private struct AccessoryHost<Content: View>: View {
    let content: Content
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement

    var body: some View {
        content.environment(\.gxuAccessoryCompact, placement == .inline)
    }
}

public struct GlassGroup<Content: View>: View {
    private let spacing: CGFloat
    private let content: Content

    public init(spacing: CGFloat = GxuDesign.Spacing.s, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    public var body: some View {
        if GxuDesign.useModernGlass, #available(iOS 26, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

public struct GlassButton: View {
    private let title: LocalizedStringKey?
    private let systemImage: String
    private let accessibilityLabel: LocalizedStringKey
    private let prominent: Bool
    private let isSelected: Bool
    private let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    public init(
        _ title: LocalizedStringKey, systemImage: String, accessibilityLabel: LocalizedStringKey? = nil,
        prominent: Bool = false, isSelected: Bool = false, action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.accessibilityLabel = accessibilityLabel ?? title
        self.prominent = prominent
        self.isSelected = isSelected
        self.action = action
    }

    public init(
        systemImage: String, accessibilityLabel: LocalizedStringKey,
        prominent: Bool = false, isSelected: Bool = false, action: @escaping () -> Void
    ) {
        self.title = nil
        self.systemImage = systemImage
        self.accessibilityLabel = accessibilityLabel
        self.prominent = prominent
        self.isSelected = isSelected
        self.action = action
    }

    public var body: some View {
        Button(action: action) {
            Group {
                if let title {
                    Label(title, systemImage: systemImage)
                        .padding(.horizontal, GxuDesign.Spacing.l)
                } else {
                    Image(systemName: systemImage).frame(width: 44)
                }
            }
            .font(.body.weight(.medium))
            .frame(minHeight: 44)
            .foregroundStyle(prominent ? .white : Color.primary)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .gxuGlass(tint: prominent ? .accentColor : nil, interactive: true)
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
