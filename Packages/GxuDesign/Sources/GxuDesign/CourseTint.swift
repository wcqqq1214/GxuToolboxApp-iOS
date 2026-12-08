import os
import SwiftUI
import UIKit

public struct CourseTint: Sendable {
    public struct RGB: Sendable, Equatable {
        public var r: Double, g: Double, b: Double
        public init(r: Double, g: Double, b: Double) { (self.r, self.g, self.b) = (r, g, b) }

        init(hex: UInt32) {
            self.init(
                r: Double((hex >> 16) & 0xFF) / 255,
                g: Double((hex >> 8) & 0xFF) / 255,
                b: Double(hex & 0xFF) / 255
            )
        }

        init(h: Double, s: Double, b: Double) {
            var (r, g, bVal) = (CGFloat.zero, CGFloat.zero, CGFloat.zero)
            UIColor(hue: h - floor(h), saturation: s, brightness: b, alpha: 1)
                .getRed(&r, green: &g, blue: &bVal, alpha: nil)
            self.init(r: r, g: g, b: bVal)
        }

        var hsb: (h: Double, s: Double, b: Double) {
            var (h, s, b) = (CGFloat.zero, CGFloat.zero, CGFloat.zero)
            uiColor.getHue(&h, saturation: &s, brightness: &b, alpha: nil)
            return (h, s, b)
        }

        var uiColor: UIColor { UIColor(red: r, green: g, blue: b, alpha: 1) }

        public var luminance: Double {
            func lin(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
            return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
        }

        func mixed(with other: RGB, _ amount: Double) -> RGB {
            RGB(r: r + (other.r - r) * amount, g: g + (other.g - g) * amount, b: b + (other.b - b) * amount)
        }
    }

    public struct Resolved: Sendable, Equatable {
        public var fill: RGB
        public var text: RGB
        public var marker: RGB

        public var contrast: Double {
            let (hi, lo) = (max(fill.luminance, text.luminance), min(fill.luminance, text.luminance))
            return (hi + 0.05) / (lo + 0.05)
        }
    }

    private struct CachedTint: Sendable {
        let light: Resolved
        let dark: Resolved
        let fill: Color
        let text: Color
        let marker: Color
    }

    static let minimumContrast = 4.5
    private static let white = RGB(r: 1, g: 1, b: 1)
    private static let black = RGB(r: 0, g: 0, b: 0)
    private static let cache = OSAllocatedUnfairLock(initialState: [UInt32: CachedTint]())

    public let hex: UInt32
    public init(hex: UInt32) { self.hex = hex }

    public var fill: Color { cachedEntry().fill }
    public var text: Color { cachedEntry().text }
    public var marker: Color { cachedEntry().marker }

    public func resolved(dark: Bool) -> Resolved {
        let entry = cachedEntry()
        return dark ? entry.dark : entry.light
    }

    private func computeResolved(dark: Bool) -> Resolved {
        let base = RGB(hex: hex)
        if dark {
            let (hue, sat, _) = base.hsb
            let isGray = sat < 0.05
            let fillSat = isGray ? 0 : min(max(sat * 1.9, 0.42), 0.80)
            let marker = RGB(h: hue, s: isGray ? 0 : min(max(sat * 1.5, 0.40), 0.85), b: 0.92)
            return Self.ensuringContrast { step in
                Resolved(
                    fill: RGB(h: hue, s: fillSat, b: max(0.36 - Double(step) * 0.03, 0)),
                    text: RGB(h: hue, s: isGray ? 0 : 0.14, b: min(0.97 + Double(step) * 0.01, 1)),
                    marker: marker
                )
            }
        }
        let marker = base.mixed(with: Self.black, 0.15)
        return Self.ensuringContrast { step in
            Resolved(
                fill: Self.white.mixed(with: base, max(0.55 - Double(step) * 0.04, 0)),
                text: base.mixed(with: Self.black, min(0.72 + Double(step) * 0.04, 1)),
                marker: marker
            )
        }
    }

    private static func ensuringContrast(_ build: (Int) -> Resolved) -> Resolved {
        var result = build(0)
        for step in 1...20 where result.contrast < minimumContrast {
            result = build(step)
        }
        return result
    }

    private static func dynamicColor(_ light: RGB, _ dark: RGB) -> Color {
        let (lightColor, darkColor) = (light.uiColor, dark.uiColor)
        return Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? darkColor : lightColor })
    }

    private func cachedEntry() -> CachedTint {
        if let hit = Self.cache.withLock({ $0[hex] }) { return hit }
        let light = computeResolved(dark: false)
        let dark = computeResolved(dark: true)
        let built = CachedTint(
            light: light,
            dark: dark,
            fill: Self.dynamicColor(light.fill, dark.fill),
            text: Self.dynamicColor(light.text, dark.text),
            marker: Self.dynamicColor(light.marker, dark.marker)
        )
        return Self.cache.withLock { state in
            if let existing = state[hex] { return existing }
            if state.count >= 512 { state.removeAll(keepingCapacity: true) }
            state[hex] = built
            return built
        }
    }
}
