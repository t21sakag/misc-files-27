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
                Button(action.title, action: action.perform).keyboardShortcut(action.key, modifiers: action.modifiers)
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
        background { KeyboardActions(enabled: enabled, actions: actions) }.environment(\.fieldShortcuts, enabled ? actions : [])
    }
}
