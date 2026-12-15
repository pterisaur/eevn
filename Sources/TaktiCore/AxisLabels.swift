import Foundation

/// Which days of the Details chart get an x-axis label. Every day is labeled when there is
/// room; when the width per bar is smaller than the widest label plus padding, labels thin to
/// a regular step (every 2nd, then 3rd, ...). The first day and today are always labeled, and
/// a step label too close to today is dropped so the two never overlap.
public enum AxisLabels {
    public static let padding = 6.0

    /// The smallest step whose spacing fits the widest label.
    public static func step(count: Int, plotWidth: Double, labelWidth: Double, padding: Double = padding) -> Int {
        guard count > 0, plotWidth > 0 else { return 1 }
        let perBar = plotWidth / Double(count)
        let need = labelWidth + padding
        var s = 1
        while Double(s) * perBar < need && s < count { s += 1 }
        return s
    }

    /// Indices to label for a step, always including 0 and today.
    public static func indices(count: Int, step: Int, today: Int?) -> [Int] {
        guard count > 0 else { return [] }
        var set = Set(stride(from: 0, to: count, by: max(1, step)))
        if let t = today, t >= 0, t < count {
            if step > 1 { set = set.filter { $0 == 0 || $0 == t || abs($0 - t) >= step } }
            set.insert(t)
        }
        set.insert(0)
        return set.sorted()
    }
}
