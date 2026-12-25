import SwiftUI
import UIKit
import UserNotifications

@MainActor final class ReviewNotificationRoute: ObservableObject {
    static let shared = ReviewNotificationRoute()
    struct Target: Equatable {
        let profileID: String
        /// A reminder for one deck opens its study screen, others the deck list.
        let deckID: String?
    }
    @Published private(set) var target: Target?
    func receive(_ target: Target) { self.target = target }
    func take() -> Target? {
        defer { target = nil }
        return target
    }
}

enum ReviewNotificationAction {
    static let category = "ankipad.review"
    static let snoozes = [("ankipad.snooze.5", 5), ("ankipad.snooze.60", 60)]
    static func register() {
        let actions = snoozes.map { id, minutes in
            UNNotificationAction(identifier: id, title: minutes == 60 ? AppText.localized("1時間後に再通知") : AppText.localized("\(minutes)分後に再通知"), options: [])
        }
        UNUserNotificationCenter.current().setNotificationCategories([UNNotificationCategory(identifier: category, actions: actions, intentIdentifiers: [], options: [])])
    }
}

@MainActor final class ReviewNotificationAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        AudioSessionCoordinator.shared.observeInterruptions()
        UNUserNotificationCenter.current().delegate = self
        ReviewNotificationAction.register()
        QuickAction.register()
        return true
    }
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        if connectingSceneSession.role == .windowApplication { configuration.delegateClass = QuickActionSceneDelegate.self }
        return configuration
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let content = response.notification.request.content
        guard let id = content.userInfo["profileID"] as? String,
              response.notification.request.identifier.hasPrefix("ankipad.review." + id + ".") else { return }
        if let snooze = ReviewNotificationAction.snoozes.first(where: { $0.0 == response.actionIdentifier }) {
            guard let reminder = content.userInfo["reminderID"] as? String else { return }
            // A later snooze of the same reminder replaces the earlier one.
            let identifier = await ReviewReminderStore.snoozeIdentifier(profileID: id, reminderID: reminder)
            try? await center.add(UNNotificationRequest(identifier: identifier, content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: Double(snooze.1 * 60), repeats: false)))
        } else if response.actionIdentifier == UNNotificationDefaultActionIdentifier {
            await ReviewNotificationRoute.shared.receive(.init(profileID: id, deckID: content.userInfo["deckID"] as? String))
        }
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        guard notification.request.identifier.hasPrefix("ankipad.review.") else { return [] }
        return [.banner, .list, .sound]
    }
}
