import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var router: Router
    @State private var dashboard: JSON = .null
    @State private var tickets: [JSON] = []
    @State private var loans: [JSON] = []
    @State private var today = ""
    @State private var error: String?
    @State private var loaded = false
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Hello, \(session.displayName)")
                            .font(.title2.bold())
                        Text(session.role)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 4, trailing: 4))
                }

                if session.isAgent, !dashboard.isNull {
                    Section {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 320 : 150), spacing: 12)],
                                  spacing: 12) {
                            MetricTile(title: "Active", value: dashboard["active"].int, symbol: "tray.full.fill", tint: .blue)
                            MetricTile(title: "P1 and P2", value: dashboard["critical"].int, symbol: "flame.fill", tint: .red)
                            MetricTile(title: "Unassigned", value: dashboard["unassigned"].int, symbol: "person.crop.circle.badge.questionmark.fill", tint: .orange)
                            MetricTile(title: "SLA Breached", value: dashboard["breached"].int, symbol: "exclamationmark.triangle.fill", tint: .red)
                            MetricTile(title: "Due Soon", value: dashboard["atRisk"].int, symbol: "clock.fill", tint: .orange)
                            MetricTile(title: "Approvals", value: dashboard["pendingApproval"].int, symbol: "checkmark.seal.fill", tint: .purple)
                        }
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets())
                    } header: {
                        Text("Service Desk")
                    }
                }

                Section(session.isAgent ? "Assigned to Me" : "My Tickets") {
                    if !loaded && error == nil {
                        ProgressView().frame(maxWidth: .infinity)
                    } else if tickets.isEmpty {
                        Label(session.isAgent ? "Nothing assigned to you is open." : "You have no open tickets.",
                              systemImage: "checkmark.circle")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(tickets) { t in
                        NavigationLink(value: t.id) { TicketRow(ticket: t) }
                    }
                }

                Section("Items I Have Out") {
                    if loaded && loans.isEmpty {
                        Label("Nothing is checked out to you.", systemImage: "shippingbox")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(loans) { a in
                        NavigationLink(value: AssetLink(id: a.id)) { LoanRow(item: a, today: today, showHolder: false) }
                    }
                }

                if let error {
                    Section {
                        Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Service Desk")
            .navigationDestination(for: String.self) { TicketDetailView(ticketID: $0) }
            .navigationDestination(for: AssetLink.self) { AssetView(assetID: $0.id) }
            .refreshable { await load() }
            .task { if !loaded { await load() } }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { router.sheetNewTicket = true } label: {
                        Label("Log a Ticket", systemImage: "plus")
                    }
                    .disabled(session.isAuditor)
                }
            }
        }
    }

    private func load() async {
        error = nil
        do {
            let opts: JSON = session.isAgent ? ["mine": true, "limit": 25] : ["limit": 25]
            async let list = API.shared.call("listTickets", opts)
            async let mine = API.shared.call("myLoans")
            let l = try await list, m = try await mine
            let closed = ["Resolved", "Closed", "Completed", "Failed", "Fulfilled", "Rejected", "Deleted"]
            tickets = l["items"].array.filter { !closed.contains($0["status"].string) }
            loans = m["items"].array
            today = m["today"].string
            if session.isAgent { dashboard = (try? await API.shared.call("getDashboard")) ?? .null }
            await session.refreshNoticeCount()
        } catch {
            self.error = error.localizedDescription
        }
        loaded = true
    }
}

struct AssetLink: Hashable { let id: String }

/// One number on the agent dashboard, in the style of the Reminders smart lists.
private struct MetricTile: View {
    let title: String
    let value: Int
    let symbol: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Image(systemName: symbol)
                    .font(.title3)
                    .foregroundStyle(value > 0 ? tint : Color.secondary)
                Spacer()
                Text(value, format: .number)
                    .font(.title.bold())
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(value)")
    }
}

struct TicketRow: View {
    let ticket: JSON

    private var number: some View {
        Text(ticket["ticket_number"].text ?? ticket.id)
            .font(.caption.monospaced())
            .foregroundStyle(.secondary)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    number
                    Spacer(minLength: 4)
                    SLABadge(sla: ticket["sla"])
                    PriorityBadge(priority: ticket["priority"].string)
                }
                VStack(alignment: .leading, spacing: 4) {
                    number
                    FlowLayout {
                        SLABadge(sla: ticket["sla"])
                        PriorityBadge(priority: ticket["priority"].string)
                    }
                }
            }
            Text(ticket["title"].string)
                .font(.headline)
                .lineLimit(2)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    StatusLabel(status: ticket["status"].string)
                    Text("·").accessibilityHidden(true)
                    Text(ticket["type"].string)
                    Spacer(minLength: 4)
                    Text(Fmt.relative(ticket["updated"].text ?? ticket["created"].string))
                }
                VStack(alignment: .leading, spacing: 2) {
                    StatusLabel(status: ticket["status"].string)
                    Text(ticket["type"].string)
                    Text(Fmt.relative(ticket["updated"].text ?? ticket["created"].string))
                }
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
    }
}
