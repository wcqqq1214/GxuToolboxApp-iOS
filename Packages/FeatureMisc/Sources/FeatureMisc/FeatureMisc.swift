import Foundation
import GxuStorage
import SwiftUI

public enum MiscFeature {
    public static let migrations = FeatureMigrations(feature: "misc") { _ in }

    @MainActor
    public static func makeRootView() -> some View {
        AttendanceView()
    }
}

extension KeyedDecodingContainer {
    func lenientText(_ key: Key) -> String {
        if let v = try? decodeIfPresent(String.self, forKey: key) {
            return v.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let v = try? decodeIfPresent(Int.self, forKey: key) {
            return String(v)
        }
        return ""
    }

    func lenientInt(_ key: Key) -> Int? {
        if let v = try? decodeIfPresent(Int.self, forKey: key) { return v }
        if let v = try? decodeIfPresent(Double.self, forKey: key), v.isFinite, abs(v) < 1e15 { return Int(v) }
        if let v = try? decodeIfPresent(String.self, forKey: key) {
            return Int(v.trimmingCharacters(in: .whitespaces))
        }
        return nil
    }
}
