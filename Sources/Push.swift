import Foundation
import UIKit
import UserNotifications

/// Registers this iPhone for push notifications and tells the service desk its token.
@MainActor
final class PushManager {
    static let shared = PushManager()
    private(set) var token: String?
    private var started = false

    func start() {
        guard !started else { return }
        started = true
        Task {
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            if settings.authorizationStatus == .notDetermined {
                _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
            }
            let now = await center.notificationSettings()
            if [.authorized, .provisional, .ephemeral].contains(now.authorizationStatus) {
                UIApplication.shared.registerForRemoteNotifications()
            }
        }
    }

    var environment: String {
        #if DEBUG
        return "sandbox"
        #else
        return "production"
        #endif
    }

    func didRegister(_ deviceToken: Data) {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        token = hex
        Task { _ = try? await API.shared.call("registerPushDevice", .string(hex), .string(environment)) }
    }

    /// Forgets the registration on sign-out (the session unregisters the token with the server).
    func reset() {
        started = false
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        AttachmentFiles.removeAll()
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task { @MainActor in PushManager.shared.didRegister(deviceToken) }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        #if DEBUG
        print("Push registration failed: \(error.localizedDescription)")
        #endif
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        let ticket = info["ticket_id"] as? String
        let asset = info["asset_id"] as? String
        Task { @MainActor in
            if let ticket, !ticket.isEmpty { Router.shared.openTicket(ticket) }
            else if let asset, !asset.isEmpty { Router.shared.openAsset(asset) }
        }
        completionHandler()
    }
}

/// Opens records from notifications and quick actions.
@MainActor
final class Router: ObservableObject {
    static let shared = Router()
    enum Tab: Hashable { case home, tickets, scan, loans, more }
    @Published var tab: Tab = .home

    init() {
        #if SCREENSHOTS
        tab = ScreenshotMode.initialTab
        #endif
    }
    @Published var sheetTicket: String?
    @Published var sheetAsset: String?
    @Published var sheetNewTicket = false

    /// Opens a ticket in a sheet. If another sheet is closing, waits for it so the two don't collide.
    func openTicket(_ id: String) {
        let wait = sheetNewTicket || sheetAsset != nil || sheetTicket != nil
        sheetAsset = nil
        sheetNewTicket = false
        sheetTicket = nil
        if wait {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.sheetTicket = id }
        } else {
            sheetTicket = id
        }
    }

    func openAsset(_ id: String) {
        let wait = sheetNewTicket || sheetTicket != nil || sheetAsset != nil
        sheetTicket = nil
        sheetNewTicket = false
        sheetAsset = nil
        if wait {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.sheetAsset = id }
        } else {
            sheetAsset = id
        }
    }
}
