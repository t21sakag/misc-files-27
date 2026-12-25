import SwiftUI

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
