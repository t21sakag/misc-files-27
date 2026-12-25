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
    /// Control-Return arrives at the field, but iPadOS runs no command for it (51843890248). The key itself is heard as well.
    @MainActor static func pressed(_ presses: Set<UIPress>, in shortcuts: [KeyboardAction]) -> KeyboardAction? {
        guard let key = presses.compactMap(\.key).first else { return nil }
        #if DEBUG
        KeyCommandTrace.pressed(key)
        #endif
        guard key.keyCode == .keyboardReturnOrEnter || key.keyCode == .keypadEnter else { return nil }
        let held = key.modifierFlags.intersection([.control, .shift, .alternate, .command])
        return shortcuts.first { $0.key == .return && $0.flags == held }
    }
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
    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if let action = KeyboardAction.pressed(presses, in: shortcuts) { action.run(from: "page press") } else { super.pressesBegan(presses, with: event) }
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
