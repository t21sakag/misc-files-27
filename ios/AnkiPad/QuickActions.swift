import SwiftUI
import UIKit

/// The menu of the Home Screen icon, with upstream's three entries.
enum QuickAction: String, CaseIterable {
    case study, add, browser
    var title: String {
        switch self {
        case .study: AppText.localized("学習を開始")
        case .add: AppText.localized("ノートを追加")
        case .browser: AppText.localized("カードブラウザー")
        }
    }
    private var symbol: String {
        switch self {
        case .study: "play.rectangle"
        case .add: "plus"
        case .browser: "rectangle.stack"
        }
    }
    @MainActor static func register() {
        UIApplication.shared.shortcutItems = allCases.map {
            UIApplicationShortcutItem(type: $0.rawValue, localizedTitle: $0.title, localizedSubtitle: nil, icon: UIApplicationShortcutIcon(systemImageName: $0.symbol))
        }
    }
}

/// Holds the chosen entry until the collection is open and nothing else is in front.
@MainActor final class QuickActionRoute: ObservableObject {
    static let shared = QuickActionRoute()
    @Published private(set) var pending: QuickAction?
    @discardableResult func receive(_ item: UIApplicationShortcutItem?) -> Bool {
        guard let action = item.flatMap({ QuickAction(rawValue: $0.type) }) else { return false }
        pending = action
        return true
    }
    func take() -> QuickAction? {
        defer { if pending != nil { pending = nil } }
        return pending
    }
}

/// SwiftUI has no modifier for these entries. A cold start passes the entry when the scene connects.
final class QuickActionSceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        QuickActionRoute.shared.receive(connectionOptions.shortcutItem)
    }
    func windowScene(_ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void) {
        completionHandler(QuickActionRoute.shared.receive(shortcutItem))
    }
}

extension StudyModel {
    func openQuickAction(_ action: QuickAction) async throws {
        switch action {
        case .add: try await openWidgetRoute(WidgetRoute(profileID: currentProfileID, destination: .add))
        case .study:
            // The deck chosen last, as upstream. It may be hidden when it is empty.
            let deck = try await engine.decks().first(where: \.isSelected)
            try await openWidgetRoute(WidgetRoute(profileID: currentProfileID, deckID: deck?.id, destination: deck == nil ? .home : .review))
        case .browser:
            if selected != nil { leave() }
            browserSearch = ""
            showingBrowser = true
        }
    }
}
