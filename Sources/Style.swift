import SwiftUI

/// Studio Ulster colours. Interactive colour comes from the AccentColor asset, which has light, dark and
/// increased-contrast versions (deep green on light backgrounds, the brand mint on dark ones).
enum Brand {
    /// The brand navy, used for the sign-in and loading screens and the launch screen.
    static let navy = Color(red: 23 / 255, green: 22 / 255, blue: 45 / 255)
    static let accent = Color.accentColor
    /// Text and icons placed on a filled accent background (white on deep green, navy on mint).
    static let onAccent = Color("OnAccent")
    /// Fixed brand mint for the always-dark navy screens (sign-in, loading), so they look the same in any mode.
    static let mint = Color(red: 136 / 255, green: 1, blue: 180 / 255)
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

    static func isoString(_ d: Date) -> String { iso.string(from: d) }

    static func fileStamp(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        f.locale = Locale(identifier: "en_GB_POSIX")
        return f.string(from: d)
    }

    static func bytes(_ n: Int) -> String { ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .file) }
}

/// A small filled capsule. Always carries text (and usually a symbol), so meaning never rests on colour alone.
struct Badge: View {
    let text: String
    var systemImage: String?
    var color: Color = .secondary

    var body: some View {
        Group {
            if let systemImage {
                Label(text, systemImage: systemImage)
            } else {
                Text(text)
            }
        }
        .font(.caption.weight(.semibold))
        .labelStyle(BadgeLabelStyle())
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .foregroundStyle(color)
        .background(color.opacity(0.14), in: Capsule())
    }
}

private struct BadgeLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}

struct PriorityBadge: View {
    let priority: String
    var body: some View {
        let short = String(priority.prefix(2))
        Badge(text: short, color: short == "P1" ? .red : short == "P2" ? .orange : .secondary)
            .accessibilityLabel("Priority \(priority)")
    }
}

struct SLABadge: View {
    let sla: JSON
    var body: some View {
        if sla.isNull {
            EmptyView()
        } else if sla["paused"].bool {
            Badge(text: "Paused", systemImage: "pause.circle.fill")
                .accessibilityLabel("SLA paused")
        } else if sla["breached"].bool {
            Badge(text: "Breached", systemImage: "exclamationmark.triangle.fill", color: .red)
                .accessibilityLabel("SLA breached")
        } else if sla["atRisk"].bool {
            Badge(text: "Due soon", systemImage: "clock.badge.exclamationmark.fill", color: .orange)
                .accessibilityLabel("SLA due soon")
        } else if let due = sla["due"].text {
            Badge(text: Fmt.relative(due), systemImage: "clock")
                .accessibilityLabel("Resolution due \(Fmt.relative(due))")
        }
    }
}

/// Lays out badges left to right and wraps onto new lines when they don't fit (for example at the
/// largest text sizes), instead of truncating them.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: min(width, proposal.width ?? width), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                                      proposal: ProposedViewSize(width: min(size.width, bounds.width), height: size.height))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows = [Row()]
        for (i, view) in subviews.enumerated() {
            let size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if !rows[rows.count - 1].indices.isEmpty, rows[rows.count - 1].width + spacing + size.width > width {
                rows.append(Row())
            }
            var row = rows[rows.count - 1]
            row.width += (row.indices.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.indices.append(i)
            rows[rows.count - 1] = row
        }
        return rows
    }
}

/// Status shown as a coloured dot plus its name.
struct StatusLabel: View {
    let status: String
    private static let done = ["Resolved", "Closed", "Completed", "Fulfilled"]
    private static let stopped = ["Rejected", "Failed", "Deleted"]
    private static let waiting = ["On Hold", "Pending", "Awaiting Approval", "Waiting on Requester", "Waiting on Vendor", "Scheduled"]

    var color: Color {
        if Self.done.contains(status) { return .green }
        if Self.stopped.contains(status) { return .secondary }
        if Self.waiting.contains(status) { return .orange }
        if status == "New" { return .blue }
        return Brand.accent
    }

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7).accessibilityHidden(true)
            Text(status)
        }
    }
}

/// An error or confirmation shown as a standard alert.
struct Toast: Identifiable {
    let id = UUID()
    let title: String
    let message: String

    static func error(_ e: Error) -> Toast { Toast(title: "Couldn't Complete That", message: e.localizedDescription) }
    static func done(_ m: String) -> Toast { Toast(title: "Done", message: m) }
}

extension View {
    func toastAlert(_ toast: Binding<Toast?>) -> some View {
        alert(toast.wrappedValue?.title ?? "",
              isPresented: Binding(get: { toast.wrappedValue != nil }, set: { if !$0 { toast.wrappedValue = nil } }),
              presenting: toast.wrappedValue) { _ in
            Button("OK", role: .cancel) {}
        } message: { t in
            Text(t.message)
        }
    }

    /// The main action on a screen: Liquid Glass on iOS 26 and later, a filled button before that.
    @ViewBuilder
    func primaryButtonStyle() -> some View {
        if #available(iOS 26.0, *) {
            buttonStyle(.glassProminent).foregroundStyle(Brand.onAccent)
        } else {
            buttonStyle(.borderedProminent).foregroundStyle(Brand.onAccent)
        }
    }

    /// The main action on the navy brand screens: brand mint with navy text in every mode (14:1 contrast).
    @ViewBuilder
    func brandButtonStyle() -> some View {
        if #available(iOS 26.0, *) {
            buttonStyle(.glassProminent).tint(Brand.mint).foregroundStyle(Brand.navy)
        } else {
            buttonStyle(.borderedProminent).tint(Brand.mint).foregroundStyle(Brand.navy)
        }
    }

    /// Secondary actions next to a primary one.
    @ViewBuilder
    func secondaryButtonStyle() -> some View {
        if #available(iOS 26.0, *) {
            buttonStyle(.glass)
        } else {
            buttonStyle(.bordered)
        }
    }

    /// Lets the tab bar shrink while people scroll (iOS 26 and later).
    @ViewBuilder
    func minimizingTabBar() -> some View {
        if #available(iOS 26.0, *) {
            tabBarMinimizeBehavior(.onScrollDown)
        } else {
            self
        }
    }
}

struct LoadingOrError: View {
    let error: String?
    let retry: () -> Void
    var body: some View {
        if let error {
            ContentUnavailableView {
                Label("Couldn't Load", systemImage: "exclamationmark.triangle")
            } description: {
                Text(error)
            } actions: {
                Button("Try Again", action: retry).primaryButtonStyle()
            }
        } else {
            ProgressView().controlSize(.large).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

func newRequestID() -> String { UUID().uuidString.lowercased() }
