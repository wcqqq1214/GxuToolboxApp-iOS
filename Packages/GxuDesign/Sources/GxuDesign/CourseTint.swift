import os
import SwiftUI
import UIKit

public struct CourseTint: Sendable {
    public struct RGB: Sendable, Equatable {
        public var r: Double, g: Double, b: Double
        public init(r: Double, g: Double, b: Double) { (self.r, self.g, self.b) = (r, g, b) }
        init(hex: UInt32) {
            self.init(r: Double((hex >> 16) & 0xFF) / 255, g: Double((hex >> 8) & 0xFF) / 255, b: Double(hex & 0xFF) / 255)
        }
        func mixed(with other: RGB, _ amount: Double) -> RGB {
            RGB(r: r + (other.r - r) * amount, g: g + (other.g - g) * amount, b: b + (other.b - b) * amount)
        }
        var hsb: (h: Double, s: Double, b: Double) {
            let maxC = max(r, max(g, b))
            let minC = min(r, min(g, b))
            let delta = maxC - minC
            let sat = maxC > 0 ? delta / maxC : 0
            let hue: Double
            if delta == 0 {
                hue = 0
            } else if maxC == r {
                let raw = ((g - b) / delta).truncatingRemainder(dividingBy: 6)
                hue = (raw < 0 ? raw + 6 : raw) / 6
            } else if maxC == g {
                hue = ((b - r) / delta + 2) / 6
            } else {
                hue = ((r - g) / delta + 4) / 6
            }
            return (hue, sat, maxC)
        }
        init(h: Double, s: Double, b: Double) {
            let c = b * s
            let wrapped = h - floor(h)
            let h6 = wrapped * 6
            let x = c * (1 - abs(h6.truncatingRemainder(dividingBy: 2) - 1))
            let m = b - c
            let (r1, g1, b1): (Double, Double, Double)
            switch Int(h6) {
            case 0: (r1, g1, b1) = (c, x, 0)
            case 1: (r1, g1, b1) = (x, c, 0)
            case 2: (r1, g1, b1) = (0, c, x)
            case 3: (r1, g1, b1) = (0, x, c)
            case 4: (r1, g1, b1) = (x, 0, c)
            default: (r1, g1, b1) = (c, 0, x)
            }
            self.init(r: r1 + m, g: g1 + m, b: b1 + m)
        }
        public var luminance: Double {
            func lin(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
            return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
        }
        var uiColor: UIColor { UIColor(red: r, green: g, blue: b, alpha: 1) }
    }

    public struct Resolved: Sendable, Equatable {
        public var fill: RGB
        public var text: RGB
        public var marker: RGB
        public var contrast: Double { Self.contrast(fill, text) }
        static func contrast(_ a: RGB, _ b: RGB) -> Double {
            let (hi, lo) = (max(a.luminance, b.luminance), min(a.luminance, b.luminance))
            return (hi + 0.05) / (lo + 0.05)
        }
    }

    public let hex: UInt32
    public init(hex: UInt32) { self.hex = hex }

    private static let white = RGB(r: 1, g: 1, b: 1)
    private static let black = RGB(r: 0, g: 0, b: 0)

    private struct CachedTint: Sendable {
        let light: Resolved
        let dark: Resolved
        let fill: Color
        let text: Color
        let marker: Color
    }

    private static let cache = OSAllocatedUnfairLock(initialState: [UInt32: CachedTint]())

    public func resolved(dark: Bool) -> Resolved {
        let entry = cachedEntry()
        return dark ? entry.dark : entry.light
    }

    private func computeResolved(dark: Bool) -> Resolved {
        let base = RGB(hex: hex)
        if dark { return resolvedDark(base) }
        var fillAmount = 0.55
        var textAmount = 0.72
        func make() -> Resolved {
            Resolved(
                fill: Self.white.mixed(with: base, fillAmount),
                text: base.mixed(with: Self.black, textAmount),
                marker: base.mixed(with: Self.black, 0.15)
            )
        }
        var result = make()
        for _ in 0..<20 where result.contrast < Self.minimumContrast {
            fillAmount = max(fillAmount - 0.04, 0)
            textAmount = min(textAmount + 0.04, 1)
            result = make()
        }
        return result
    }

    private func resolvedDark(_ base: RGB) -> Resolved {
        let (hue, sat, _) = base.hsb
        let isGray = sat < 0.05
        var fillBrightness = 0.36
        var textBrightness = 0.97
        func make() -> Resolved {
            let fillSat = isGray ? 0 : min(max(sat * 1.9, 0.42), 0.80)
            return Resolved(
                fill: RGB(h: hue, s: fillSat, b: fillBrightness),
                text: RGB(h: hue, s: isGray ? 0 : 0.14, b: textBrightness),
                marker: RGB(h: hue, s: isGray ? 0 : min(max(sat * 1.5, 0.40), 0.85), b: 0.92)
            )
        }
        var result = make()
        for _ in 0..<20 where result.contrast < Self.minimumContrast {
            fillBrightness = max(fillBrightness - 0.03, 0)
            textBrightness = min(textBrightness + 0.01, 1)
            result = make()
        }
        return result
    }

    static let minimumContrast = 4.5

    private static func dynamicColor(_ light: RGB, _ dark: RGB) -> Color {
        let lightColor = light.uiColor
        let darkColor = dark.uiColor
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

    public var fill: Color { cachedEntry().fill }
    public var text: Color { cachedEntry().text }
    public var marker: Color { cachedEntry().marker }
}
