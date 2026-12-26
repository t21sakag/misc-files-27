import Foundation

/// The part of the width which the first of two panes takes.
enum PaneShare {
    /// As upstream: neither pane becomes narrower than this, or than half of the space when two do not fit.
    static let minimumWidth = 240.0
    static func clamped(_ share: Double, width: Double) -> Double {
        guard width > 0, share.isFinite else { return 0.5 }
        let least = min(0.5, minimumWidth / width)
        return min(1 - least, max(least, share))
    }
    /// The widths of both panes beside a divider, which together never need more than there is.
    static func widths(_ share: Double, total: Double, divider: Double) -> (first: Double, second: Double) {
        guard total.isFinite, total > 0 else { return (0, 0) }
        let first = min(total, total * clamped(share, width: total))
        return (first, max(0, total - first - max(0, divider)))
    }
    static func dragged(from share: Double, by distance: Double, width: Double, rightToLeft: Bool) -> Double {
        guard width > 0 else { return clamped(share, width: width) }
        return clamped(share + (rightToLeft ? -distance : distance) / width, width: width)
    }
}
