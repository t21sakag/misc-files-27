#if DEBUG
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Tells in the log of a UI test which object hears the keyboard and which one ran a shortcut.
/// Only class names and keys, no text of the user.
@MainActor enum KeyCommandTrace {
    private static var timer: Timer?
    private static var last: [String] = []
    static func start() {
        guard UITestIsolation.namespace() != nil else { return }
        record()
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in MainActor.assumeIsolated { record() } }
    }
    static func performed(_ action: KeyboardAction, from source: String) {
        guard UITestIsolation.namespace() != nil else { return }
        record()
        NSLog("keys.trace performed=%@%@ from=%@", String(action.modifiers.rawValue), "+" + String(action.key.character), source)
    }
    /// Only keys held with Control or Command, and presses without a key: what is typed stays out of the log.
    private static func recorded(_ press: UIPress) -> Bool {
        guard UITestIsolation.namespace() != nil else { return false }
        return press.key.map { !$0.modifierFlags.isDisjoint(with: [.control, .command]) } ?? true
    }
    static func pressed(_ press: UIPress, by listener: String) {
        guard recorded(press) else { return }
        NSLog("keys.trace pressed=%ld modifiers=%ld by=%@ type=%ld", press.key?.keyCode.rawValue ?? -1, (press.key?.modifierFlags.rawValue ?? 0) >> 16, listener, press.type.rawValue)
    }
    /// Tells which recognizers share a key, once UIKit has handed it to all of them.
    static func shared(_ press: UIPress) {
        pressed(press, by: "window")
        guard recorded(press) else { return }
        let code = press.key?.keyCode.rawValue ?? -1
        DispatchQueue.main.async {
            for recognizer in press.gestureRecognizers ?? [] {
                NSLog("keys.trace key=%ld recognizer=%@ named=%@ of=%@ state=%ld", code, String(NSStringFromClass(type(of: recognizer)).suffix(70)),
                      recognizer.name ?? "", recognizer.view.map(name) ?? "none", recognizer.state.rawValue)
            }
        }
    }
    static func clickTurnedOff(_ recognizer: UIGestureRecognizer) {
        guard UITestIsolation.namespace() != nil else { return }
        NSLog("keys.trace click off=%@ of=%@", recognizer.name ?? "", recognizer.view.map(name) ?? "none")
    }
    static func pageReturned(from old: CGFloat, to new: CGFloat) {
        guard UITestIsolation.namespace() != nil else { return }
        NSLog("field.scroll from=%.0f to=%.0f", old, new)
    }
    private static func name(_ responder: UIResponder) -> String { String(NSStringFromClass(type(of: responder)).suffix(70)) }
    private static func keys(_ responder: UIResponder) -> String {
        (responder.keyCommands ?? []).prefix(40).map { String($0.modifierFlags.rawValue >> 16) + "+" + ($0.input ?? "") }.joined(separator: " ")
    }
    /// The page in front, when no object is the first responder.
    private static func front(_ window: UIWindow) -> UIResponder {
        var controller = window.rootViewController
        while let next = controller?.presentedViewController ?? controller?.children.last { controller = next }
        return controller ?? window
    }
    private static func record() {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        guard let window = windows.first(where: \.isKeyWindow) else { return }
        if window.gestureRecognizers?.contains(where: { $0 is KeyWitness }) != true { window.addGestureRecognizer(KeyWitness(target: nil, action: nil)) }
        let first = window.firstResponderView
        var lines = ["first=" + (first.map(name) ?? "none")]
        for responder in sequence(first: first ?? front(window), next: { $0.next }) {
            let commands = keys(responder)
            if !commands.isEmpty || responder is UIViewController { lines.append(name(responder) + " keys=" + commands) }
        }
        guard lines != last else { return }
        last = lines
        for (index, line) in lines.enumerated() { NSLog("keys.trace %d %@", index, line) }
    }
}

/// Sees every key which reaches the window and takes none.
private final class KeyWitness: UIGestureRecognizer {
    override func shouldReceive(_ event: UIEvent) -> Bool {
        for press in (event as? UIPressesEvent)?.allPresses ?? [] where press.phase == .began { KeyCommandTrace.shared(press) }
        return false
    }
}

/// A picture copied by another app needs the user's consent. The simulator in CI refuses it without
/// asking (51836010630), so here the app copies the picture itself. Consent is checked on a device.
@MainActor enum UITestPasteboard {
    private static var observer: NSObjectProtocol?
    static func prepare() {
        guard UITestIsolation.namespace() != nil, ProcessInfo.processInfo.environment["ANKIPAD_UI_TEST_COPY_PICTURE"] == "1",
              let picture = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAADAAAAAwCAIAAADYYG7QAAAAOklEQVR42u3OMQ0AAAgDsEmZfzVIwgXhaFIBzbSvREhISEhISEhISEhISEhISEhISEhISEhISEjozgJp1ZCIk6+mLwAAAABJRU5ErkJggg==") else { return }
        observer = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                guard let current = observer else { return }
                NotificationCenter.default.removeObserver(current)
                observer = nil
                UIPasteboard.general.setData(picture, forPasteboardType: "public.png")
            }
        }
    }
}
#endif
