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
            ?? email.split(separator: "@").first.map { String($0).capitalized } ?? ""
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
        API.shared.tokenProvider = { try await AppSession.idToken() }
        API.shared.onAuthFailure = { [weak self] in self?.authFailed() }
    }

    nonisolated static func idToken() async throws -> String {
        guard let user = await MainActor.run(body: { GIDSignIn.sharedInstance.currentUser }) else {
            throw APIError(message: "Sign in again.", authError: true)
        }
        let fresh = try await user.refreshTokensIfNeeded()
        guard let token = fresh.idToken?.tokenString else { throw APIError(message: "Sign in again.", authError: true) }
        return token
    }

    func start() async {
        guard let clientID = Config.googleClientID else {
            phase = .failed("This build of the app is missing its Google sign-in settings. Contact IT.")
            return
        }
        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: clientID, serverClientID: nil,
                                                                  hostedDomain: Config.allowedDomain, openIDRealm: nil)
        if GIDSignIn.sharedInstance.hasPreviousSignIn() {
            do {
                _ = try await GIDSignIn.sharedInstance.restorePreviousSignIn()
                await loadBoot()
                return
            } catch {}
        }
        phase = .signedOut
    }

    func signIn() async {
        signInError = nil
        guard let presenter = UIApplication.shared.topViewController else { return }
        do {
            let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: presenter, hint: nil, additionalScopes: nil)
            let mail = result.user.profile?.email.lowercased() ?? ""
            guard mail.hasSuffix("@" + Config.allowedDomain) else {
                GIDSignIn.sharedInstance.signOut()
                signInError = "Sign in with your Studio Ulster Google account."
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
            signOut()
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

    func signOut() {
        PushManager.shared.signOut()
        GIDSignIn.sharedInstance.signOut()
        boot = .null
        phase = .signedOut
    }

    private func authFailed() {
        if case .ready = phase {
            signOut()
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
