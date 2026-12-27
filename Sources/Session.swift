import Foundation
import SwiftUI
import UIKit
import GoogleSignIn

/// Who is signed in and the start-up data the server sends (role, workflows, lists).
@MainActor
final class AppSession: ObservableObject {
    enum Phase { case starting, signedOut, loading, ready, failed(String) }

    @Published var phase: Phase = .starting
    @Published var boot: JSON = .null
    @Published var unreadNotices = 0
    @Published var signInError: String?

    var email: String { boot["email"].string }
    var role: String { boot["userRole"].string }
    var isAgent: Bool { ["Admin", "Agent"].contains(role) }
    var isAdmin: Bool { role == "Admin" }
    var isAuditor: Bool { role == "Auditor" }
    var canLinkCodes: Bool { boot["canLinkCodes"].bool }
    var deskURL: String { boot["deskUrl"].string }
    var priorities: [String] { boot["priorities"].strings }
    var domains: [String] { boot["domains"].strings }
    var impacts: [String] { boot["impacts"].strings }
    var assignees: [JSON] { boot["assignees"].array }
    var maxUploadBytes: Int { max(1, boot["maxUploadBytes"].int) }
    var preferences: JSON { boot["preferences"] }
    var displayName: String {
        GIDSignIn.sharedInstance.currentUser?.profile?.givenName
            ?? email.split(separator: "@").first?.split(separator: ".").first.map { String($0).capitalized } ?? ""
    }

    func statuses(for type: String) -> [String] { boot["workflows"][type].strings }
    var ticketTypes: [String] {
        let all = boot["workflows"].object.keys.sorted()
        return isAgent ? all : ["Incident", "Service Request", "Maintenance", "Change"].filter { all.contains($0) }
    }
    func assigneeName(_ email: String) -> String {
        if email.isEmpty || email == "Unassigned" { return "Unassigned" }
        return assignees.first { $0["email"].string.lowercased() == email.lowercased() }?["name"].text ?? email
    }

    init() {
        API.shared.tokenProvider = { try await AppSession.credentials() }
        API.shared.onAuthFailure = { [weak self] in self?.authFailed() }
    }

    /// Google only lets a request through to a "Studio Ulster only" web app when it carries the person's
    /// access token with Drive read permission. The app never reads Drive itself: the permission is just
    /// what Google's web app gateway asks for. The ID token proves to our script who is calling.
    static let gatewayScope = "https://www.googleapis.com/auth/drive.readonly"

    nonisolated static func credentials() async throws -> (idToken: String, accessToken: String) {
        guard let user = await MainActor.run(body: { GIDSignIn.sharedInstance.currentUser }) else {
            throw APIError(message: "Sign in again.", authError: true)
        }
        let fresh = try await user.refreshTokensIfNeeded()
        guard let id = fresh.idToken?.tokenString else { throw APIError(message: "Sign in again.", authError: true) }
        return (id, fresh.accessToken.tokenString)
    }

    private var hasGatewayScope: Bool {
        GIDSignIn.sharedInstance.currentUser?.grantedScopes?.contains(Self.gatewayScope) == true
    }

    func start() async {
        #if SCREENSHOTS
        if ScreenshotMode.isOn {
            if ScreenshotMode.screen == "signin" {
                phase = .signedOut
            } else {
                boot = MockData.boot
                unreadNotices = 3
                phase = .ready
            }
            return
        }
        #endif
        guard let clientID = Config.googleClientID else {
            phase = .failed("This build of the app is missing its Google sign-in settings. Contact IT.")
            return
        }
        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: clientID, serverClientID: nil,
                                                                  hostedDomain: Config.allowedDomain, openIDRealm: nil)
        if GIDSignIn.sharedInstance.hasPreviousSignIn() {
            do {
                _ = try await GIDSignIn.sharedInstance.restorePreviousSignIn()
                if hasGatewayScope {
                    await loadBoot()
                    return
                }
                // Signed in with an older version of the app: sign in again to grant the extra permission.
                GIDSignIn.sharedInstance.signOut()
            } catch {}
        }
        phase = .signedOut
    }

    func signIn() async {
        signInError = nil
        guard let presenter = UIApplication.shared.topViewController else { return }
        do {
            let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: presenter, hint: nil,
                                                                   additionalScopes: [Self.gatewayScope])
            let mail = result.user.profile?.email.lowercased() ?? ""
            guard mail.hasSuffix("@" + Config.allowedDomain) else {
                GIDSignIn.sharedInstance.signOut()
                signInError = "Sign in with your Studio Ulster Google account."
                return
            }
            guard result.user.grantedScopes?.contains(Self.gatewayScope) == true else {
                GIDSignIn.sharedInstance.signOut()
                signInError = "Tick the Google Drive permission when you sign in. The app only uses it to reach the service desk securely: it never opens your files."
                return
            }
            await loadBoot()
        } catch {
            if let e = error as? GIDSignInError, e.code == .canceled { return }
            signInError = error.localizedDescription
        }
    }

    func loadBoot() async {
        phase = .loading
        do {
            boot = try await API.shared.call("fetchAsyncBootData")
            unreadNotices = boot["unreadNotices"].int
            phase = .ready
            PushManager.shared.start()
        } catch let e as APIError where e.authError {
            signOut(revoke: false)
            signInError = e.message
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    func refreshNoticeCount() async {
        if let r = try? await API.shared.call("getNoticeCount") { unreadNotices = r["unread"].int }
    }

    func updatePreferences(_ changes: JSON) async throws {
        let r = try await API.shared.call("updateUserPreferences", "", changes)
        if case .object(var o) = boot {
            o["preferences"] = r["preferences"]
            boot = .object(o)
        }
    }

    /// True while a sign-out is still revoking access, so a new sign-in can't race it.
    @Published var signingOut = false

    /// Signs out. With `revoke`, also withdraws the app's Google access (the Drive and sign-in grant),
    /// not just the copy on this phone. Auth failures sign out locally only, since revoking needs a valid token.
    func signOut(revoke: Bool = true) {
        let pushToken = PushManager.shared.token
        PushManager.shared.reset()
        boot = .null
        phase = .signedOut
        signingOut = true
        Task {
            if let pushToken { _ = try? await API.shared.call("unregisterPushDevice", .string(pushToken)) }
            if revoke { try? await GIDSignIn.sharedInstance.disconnect() }
            GIDSignIn.sharedInstance.signOut()
            signingOut = false
        }
    }

    private func authFailed() {
        if case .ready = phase {
            signOut(revoke: false)
            signInError = "Your sign-in has expired. Sign in again."
        }
    }
}

extension UIApplication {
    var topViewController: UIViewController? {
        let scene = connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
            ?? connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController ?? scene?.windows.first?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}
