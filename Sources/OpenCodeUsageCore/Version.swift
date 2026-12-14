import Foundation

/// Semantic-version comparison helpers, kept in Core so they can be tested.
public enum Version {
    /// True when `candidate` is a strictly higher version than `current`.
    /// Accepts an optional leading "v"/"V" and treats missing trailing
    /// segments as zero (so 1.2 == 1.2.0).
    public static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = components(of: candidate)
        let b = components(of: current)
        let count = max(a.count, b.count)
        for index in 0..<count {
            let left = index < a.count ? a[index] : 0
            let right = index < b.count ? b[index] : 0
            if left != right { return left > right }
        }
        return false
    }

    private static func components(of version: String) -> [Int] {
        var raw = version.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.hasPrefix("v") || raw.hasPrefix("V") { raw.removeFirst() }
        return raw.split(separator: ".").map { Int($0) ?? 0 }
    }
}
