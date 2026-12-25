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
        print("PASS: split panes keep their minimum width, follow the divider in both directions and survive a narrower window")
    }
}
