import SwiftUI

enum Brand {
    static let navy = Color(red: 23 / 255, green: 22 / 255, blue: 45 / 255)
    static let panel = Color(red: 34 / 255, green: 33 / 255, blue: 60 / 255)
    static let mint = Color(red: 136 / 255, green: 1, blue: 180 / 255)
    static let danger = Color(red: 1, green: 180 / 255, blue: 180 / 255)
}

enum Fmt {
    private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
    private static let day: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_GB_POSIX")
        f.timeZone = TimeZone(identifier: "Europe/London")
        return f
    }()

    static func date(_ s: String) -> Date? {
        if s.isEmpty { return nil }
        if let d = isoFrac.date(from: s) ?? iso.date(from: s) { return d }
        if s.count == 10 { return day.date(from: s) }
        return nil
    }

    static func dateTime(_ s: String) -> String {
        guard let d = date(s) else { return s }
        return d.formatted(date: .abbreviated, time: .shortened)
    }

    static func dayOnly(_ s: String) -> String {
        guard let d = date(s) else { return s }
        return d.formatted(date: .abbreviated, time: .omitted)
    }

    static func relative(_ s: String) -> String {
        guard let d = date(s) else { return s }
        return d.formatted(.relative(presentation: .named))
    }

    static func ymd(_ d: Date) -> String { day.string(from: d) }

    static func fileStamp(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        f.locale = Locale(identifier: "en_GB_POSIX")
        return f.string(from: d)
    }

    static func bytes(_ n: Int) -> String { ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .file) }
}

struct Badge: View {
    let text: String
    var color: Color = .secondary
    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .foregroundStyle(color)
            .overlay(Capsule().stroke(color.opacity(0.7), lineWidth: 1))
    }
}

struct PriorityBadge: View {
    let priority: String
    var body: some View {
        let short = String(priority.prefix(2))
        Badge(text: short, color: short == "P1" ? .red : short == "P2" ? .orange : .secondary)
    }
}

struct SLABadge: View {
    let sla: JSON
    var body: some View {
        if sla.isNull {
            EmptyView()
        } else if sla["paused"].bool {
            Badge(text: "SLA paused", color: .secondary)
        } else if sla["breached"].bool {
            Badge(text: "SLA breached", color: .red)
        } else if sla["atRisk"].bool {
            Badge(text: "Due soon", color: .orange)
        } else {
            Badge(text: "Due " + Fmt.relative(sla["due"].string), color: .secondary)
        }
    }
}

/// Shows an error or a success message as an alert.
struct Toast: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

extension View {
    func toastAlert(_ toast: Binding<Toast?>) -> some View {
        alert(item: toast) { t in
            Alert(title: Text(t.title), message: Text(t.message), dismissButton: .default(Text("OK")))
        }
    }
}

extension Toast {
    static func error(_ e: Error) -> Toast { Toast(title: "Couldn't complete that", message: e.localizedDescription) }
    static func done(_ m: String) -> Toast { Toast(title: "Done", message: m) }
}

struct LoadingOrError: View {
    let error: String?
    let retry: () -> Void
    var body: some View {
        if let error {
            ContentUnavailableView {
                Label("Couldn't load", systemImage: "exclamationmark.triangle")
            } description: {
                Text(error)
            } actions: {
                Button("Try again", action: retry)
            }
        } else {
            ProgressView().frame(maxWidth: .infinity, minHeight: 120)
        }
    }
}

func newRequestID() -> String { UUID().uuidString.lowercased() }
