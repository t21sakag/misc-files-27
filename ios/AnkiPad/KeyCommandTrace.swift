#if DEBUG
import UIKit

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
    /// Only keys held with Control: what is typed stays out of the log.
    static func pressed(_ key: UIKey) {
        guard UITestIsolation.namespace() != nil, key.modifierFlags.contains(.control) else { return }
        NSLog("keys.trace pressed=%ld modifiers=%ld", key.keyCode.rawValue, key.modifierFlags.rawValue >> 16)
    }
    static func clickTurnedOff(_ recognizer: UIGestureRecognizer, of view: UIView) {
        guard UITestIsolation.namespace() != nil else { return }
        NSLog("keys.trace click off=%@ of=%@", recognizer.name ?? "", name(view))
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
