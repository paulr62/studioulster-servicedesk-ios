import Foundation

enum Config {
    /// The "Anyone" Apps Script deployment URL (…/exec), set at build time from the DESK_API_URL secret.
    static var apiURL: URL? {
        guard let s = Bundle.main.object(forInfoDictionaryKey: "DeskAPIURL") as? String,
              s.hasPrefix("https://"), let url = URL(string: s) else { return nil }
        return url
    }
    static var googleClientID: String? {
        guard let s = Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String,
              s.hasSuffix(".apps.googleusercontent.com") else { return nil }
        return s
    }
    static let allowedDomain = "studioulster.com"
    static var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(v) (\(b))"
    }
}

struct APIError: LocalizedError {
    let message: String
    var authError = false
    var errorDescription: String? { message }
}

/// Calls the service desk's Apps Script functions. Every request carries a fresh Google ID token,
/// which the server checks (Studio Ulster account, issued to this app) before running anything.
final class API {
    static let shared = API()
    var tokenProvider: (() async throws -> (idToken: String, accessToken: String))?
    var onAuthFailure: (@MainActor () -> Void)?

    private let session: URLSession = {
        // Ephemeral: ticket data is never written to a disk cache, and cookies live only in memory.
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 60
        c.timeoutIntervalForResource = 300
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.urlCache = nil
        return URLSession(configuration: c)
    }()

    @discardableResult
    func call(_ fn: String, _ args: JSON...) async throws -> JSON {
        try await callArgs(fn, args)
    }

    func callArgs(_ fn: String, _ args: [JSON]) async throws -> JSON {
        #if SCREENSHOTS
        if ScreenshotMode.isOn { return MockData.respond(fn, args) }
        #endif
        guard let url = Config.apiURL else {
            throw APIError(message: "This build of the app has not been set up with the service desk address. Contact IT.")
        }
        guard let tokenProvider else { throw APIError(message: "Sign in first.", authError: true) }
        let tokens = try await tokenProvider()
        // The server recognises app requests by the body starting with {"mobile":true, so the order is fixed here.
        let body = "{\"mobile\":true,\"fn\":" + JSON.string(fn).encoded()
            + ",\"idToken\":" + JSON.string(tokens.idToken).encoded()
            + ",\"args\":" + JSON.array(args).encoded() + "}"
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("text/plain;charset=utf-8", forHTTPHeaderField: "Content-Type")
        // Lets the request through Google's "Studio Ulster only" check on the web app.
        request.setValue("Bearer " + tokens.accessToken, forHTTPHeaderField: "Authorization")
        request.httpBody = Data(body.utf8)
        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            if (error as? URLError)?.code == .cancelled { throw error }
            throw APIError(message: "Can't reach the service desk. Check your connection and try again.")
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200, let json = try? JSON.parse(data), !json["ok"].isNull else {
            if status == 401 || status == 403 {
                throw APIError(message: "Google didn't let this request through to the service desk (HTTP \(status)). Sign out and sign in again. If it keeps happening, contact IT.")
            }
            throw APIError(message: status == 200
                ? "The service desk sent an unexpected reply. Try again, or contact IT if it keeps happening."
                : "The service desk is unavailable (HTTP \(status)). Try again shortly.")
        }
        if json["ok"].bool { return json["result"] }
        let err = APIError(message: json["error"].text ?? "Something went wrong.", authError: json["authError"].bool)
        if err.authError { await MainActor.run { onAuthFailure?() } }
        throw err
    }
}
