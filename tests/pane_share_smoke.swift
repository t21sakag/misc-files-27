import Foundation

@main struct PaneShareSmoke {
    static func main() {
        precondition(PaneShare.clamped(0.5, width: 1000) == 0.5)
        precondition(PaneShare.clamped(0.05, width: 1000) == 0.24 && PaneShare.clamped(0.99, width: 1000) == 0.76)
        // A saved width from a wide window must leave both panes usable in a narrow one.
        precondition(PaneShare.clamped(0.8, width: 480) == 0.5 && PaneShare.clamped(0.2, width: 300) == 0.5)
        precondition(PaneShare.clamped(.nan, width: 1000) == 0.5 && PaneShare.clamped(0.7, width: 0) == 0.5)
        precondition(PaneShare.dragged(from: 0.5, by: 100, width: 1000, rightToLeft: false) == 0.6)
        precondition(PaneShare.dragged(from: 0.5, by: 100, width: 1000, rightToLeft: true) == 0.4)
        precondition(PaneShare.dragged(from: 0.5, by: 9000, width: 1000, rightToLeft: false) == 0.76)
        for total in [820.0, 480, 1366, 0.5] {
            for share in [0.0, 0.3, 0.5, 1] {
                let widths = PaneShare.widths(share, total: total, divider: 0.5)
                precondition(widths.first >= 0 && widths.second >= 0 && widths.first + widths.second <= total)
            }
        }
        let halves = PaneShare.widths(0.5, total: 820, divider: 0.5)
        precondition(halves.first == 410 && halves.second == 409.5)
        precondition(PaneShare.widths(0.5, total: .infinity, divider: 0.5) == (0, 0) && PaneShare.widths(0.5, total: 0, divider: 0.5) == (0, 0))
        print("PASS: split panes keep their minimum width, follow the divider in both directions and survive a narrower window")
    }
}
