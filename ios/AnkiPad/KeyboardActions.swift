import SwiftUI
import UIKit

/// One hardware keyboard shortcut of a screen.
struct KeyboardAction: Identifiable {
    let key: KeyEquivalent
    let modifiers: EventModifiers
    let title: String
    let perform: @MainActor () -> Void
    var id: String { String(modifiers.rawValue) + "-" + String(key.character) }
    init(_ key: KeyEquivalent, _ modifiers: EventModifiers, _ title: String, perform: @escaping @MainActor () -> Void) {
        self.key = key; self.modifiers = modifiers; self.title = title; self.perform = perform
    }
}

/// Gives a screen the shortcuts it has upstream. Holding the Command key lists them by title.
/// Keys without a modifier must be left out while text is being entered.
struct KeyboardActions: View {
    let enabled: Bool
    let actions: [KeyboardAction]
    var body: some View {
        VStack {
            ForEach(actions) { action in
                Button(action.title) { action.run(from: "button") }.keyboardShortcut(action.key, modifiers: action.modifiers)
            }
        }
        .disabled(!enabled).frame(width: 0, height: 0).clipped().opacity(0).accessibilityHidden(true)
    }
}

extension KeyboardAction {
    private var flags: UIKeyModifierFlags {
        var flags: UIKeyModifierFlags = []
        if modifiers.contains(.control) { flags.insert(.control) }
        if modifiers.contains(.shift) { flags.insert(.shift) }
        if modifiers.contains(.option) { flags.insert(.alternate) }
        if modifiers.contains(.command) { flags.insert(.command) }
        return flags
    }
    /// Has no title: the screen's own button already lists it.
    @MainActor func priorityCommand(_ action: Selector) -> UIKeyCommand {
        let command = UIKeyCommand(input: String(key.character), modifierFlags: flags, action: action)
        command.wantsPriorityOverSystemBehavior = true
        return command
    }
    @MainActor func matches(_ command: UIKeyCommand) -> Bool { command.input == String(key.character) && command.modifierFlags == flags }
    @MainActor func run(from source: String) {
        #if DEBUG
        KeyCommandTrace.performed(self, from: source)
        #endif
        perform()
    }
}

/// Hears the shortcuts of an editor's page while none of its text is being edited.
/// The buttons above are not enough: a card page opened over a note with a cursor received Control-2 but did nothing (51836010630).
final class KeyCommandHostView: UIView {
    var shortcuts: [KeyboardAction] = [] {
        didSet { if oldValue.isEmpty, !shortcuts.isEmpty { listen(after: listened ? .milliseconds(700) : .zero) } }
    }
    private var listened = false
    private var waiting: Task<Void, Never>?
    override var canBecomeFirstResponder: Bool { true }
    override var keyCommands: [UIKeyCommand]? { shortcuts.map { $0.priorityCommand(#selector(performShortcut(_:))) } }
    @objc private func performShortcut(_ command: UIKeyCommand) { shortcuts.first { $0.matches(command) }?.run(from: "page") }
    @discardableResult override func becomeFirstResponder() -> Bool {
        defer { if isFirstResponder { KeyboardClick.turnOff(for: self, shortcuts: shortcuts) } }
        return super.becomeFirstResponder()
    }
    @discardableResult override func resignFirstResponder() -> Bool {
        KeyboardClick.restore(after: self)
        return super.resignFirstResponder()
    }
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        KeyboardClick.pressed(presses, in: self, shortcuts: shortcuts)
        super.pressesBegan(presses, with: event)
    }
    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil { KeyboardClick.restore(after: self) }
    }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        waiting?.cancel()
        if window == nil { listened = false } else if !shortcuts.isEmpty { listen(after: .zero) }
    }
    /// A sheet which closes gives the cursor back to the text below it. That comes first.
    private func listen(after delay: Duration) {
        guard window != nil else { return }
        listened = true
        waiting?.cancel()
        waiting = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self, let window, !shortcuts.isEmpty else { return }
            #if DEBUG
            KeyCommandTrace.start()
            #endif
            let page = sequence(first: self as UIResponder, next: { $0.next }).first { $0 is UIViewController } as? UIViewController
            if let editing = window.firstResponderView, let content = page?.viewIfLoaded, editing.isDescendant(of: content) { return }
            becomeFirstResponder()
        }
    }
}
extension UIView {
    var firstResponderView: UIView? {
        if isFirstResponder { return self }
        for child in subviews { if let found = child.firstResponderView { return found } }
        return nil
    }
}

/// iPadOS clicks with Control-Return: recognizers of the text and of the views around it hear the key before any command runs,
/// and it is gone. While the cursor is on a screen which uses that key the click is off; taps and long presses still open the menu.
/// Other screens get it back, because some of those views are shared with them.
/// Newer systems may keep the key for themselves: iPadOS 27.2 showed it to SpringBoard but not to the window (51877598022).
@MainActor enum KeyboardClick {
    private static weak var owner: UIView?
    private static var off: [UIGestureRecognizer] = []
    /// Call again when the view changes: UIKit adds these recognizers late.
    static func turnOff(for view: UIView, shortcuts: [KeyboardAction]) {
        guard view.window != nil, shortcuts.contains(where: { $0.key == .return && $0.modifiers == .control }) else { restore(after: view); return }
        var found = drivers(inside: view)
        var parent = view.superview
        while let current = parent { found += drivers(of: current); parent = current.superview }
        for recognizer in off where !found.contains(recognizer) { recognizer.isEnabled = true }
        off = found.filter { $0.isEnabled || off.contains($0) }
        owner = view
        for recognizer in off where recognizer.isEnabled {
            recognizer.isEnabled = false
            #if DEBUG
            KeyCommandTrace.clickTurnedOff(recognizer)
            #endif
        }
    }
    /// Control goes down before Return. Whatever UIKit turned on since the last layout is off again by then.
    static func pressed(_ presses: Set<UIPress>, in view: UIView, shortcuts: [KeyboardAction]) {
        #if DEBUG
        presses.forEach { KeyCommandTrace.pressed($0, by: "view") }
        #endif
        if presses.contains(where: { $0.key?.modifierFlags.contains(.control) == true }) { turnOff(for: view, shortcuts: shortcuts) }
    }
    static func restore(after view: UIView) {
        guard owner === view || owner == nil else { return }
        for recognizer in off { recognizer.isEnabled = true }
        off = []; owner = nil
    }
    private static func drivers(of view: UIView) -> [UIGestureRecognizer] {
        (view.gestureRecognizers ?? []).filter { $0.name?.contains("keyPressClickDriver") == true }
    }
    private static func drivers(inside view: UIView) -> [UIGestureRecognizer] {
        drivers(of: view) + view.subviews.flatMap(drivers(inside:))
    }
}
struct KeyCommandHost: UIViewRepresentable {
    let actions: [KeyboardAction]
    func makeUIView(context: Context) -> KeyCommandHostView { KeyCommandHostView() }
    func updateUIView(_ view: KeyCommandHostView, context: Context) { view.shortcuts = actions }
}

/// iPadOS moves the cursor with Control and a letter. Inside a field the shortcuts of its screen come first, as upstream.
private struct FieldShortcutsKey: EnvironmentKey { static let defaultValue: [KeyboardAction] = [] }
extension EnvironmentValues {
    var fieldShortcuts: [KeyboardAction] {
        get { self[FieldShortcutsKey.self] }
        set { self[FieldShortcutsKey.self] = newValue }
    }
}
extension View {
    func keyboardActions(_ actions: [KeyboardAction], enabled: Bool) -> some View {
        background {
            KeyboardActions(enabled: enabled, actions: actions)
            KeyCommandHost(actions: enabled ? actions : []).frame(width: 0, height: 0).accessibilityHidden(true)
        }
        .environment(\.fieldShortcuts, enabled ? actions : [])
    }
}
