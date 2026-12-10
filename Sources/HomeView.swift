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
    @State private var showNew = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Hello, \(session.displayName)").font(.title2.weight(.semibold))
                        Text(session.role + " · " + session.email).font(.footnote).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                    HStack {
                        QuickButton(title: "Log a ticket", icon: "plus.bubble") { showNew = true }
                        QuickButton(title: "Scan item", icon: "barcode.viewfinder") { router.tab = .scan }
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                }

                if session.isAgent, !dashboard.isNull {
                    Section("Service desk") {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                            Metric(title: "Active", value: dashboard["active"].int)
                            Metric(title: "P1 / P2", value: dashboard["critical"].int, alert: dashboard["critical"].int > 0)
                            Metric(title: "Unassigned", value: dashboard["unassigned"].int, alert: dashboard["unassigned"].int > 0)
                            Metric(title: "SLA breached", value: dashboard["breached"].int, alert: dashboard["breached"].int > 0)
                            Metric(title: "Due soon", value: dashboard["atRisk"].int)
                            Metric(title: "Approvals", value: dashboard["pendingApproval"].int)
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section(session.isAgent ? "Assigned to me" : "My tickets") {
                    if !loaded && error == nil {
                        ProgressView()
                    } else if tickets.isEmpty {
                        Text(session.isAgent ? "Nothing assigned to you is open." : "You have no open tickets.").foregroundStyle(.secondary)
                    }
                    ForEach(tickets) { t in
                        NavigationLink(value: t.id) { TicketRow(ticket: t) }
                    }
                }

                Section("Items I have out") {
                    if loaded && loans.isEmpty {
                        Text("Nothing checked out to you.").foregroundStyle(.secondary)
                    }
                    ForEach(loans) { a in
                        NavigationLink(value: AssetLink(id: a.id)) { LoanRow(item: a, today: today, showHolder: false) }
                    }
                }

                if let error {
                    Section { Text(error).foregroundStyle(Brand.danger) }
                }
            }
            .navigationTitle("Service Desk")
            .navigationDestination(for: String.self) { TicketDetailView(ticketID: $0) }
            .navigationDestination(for: AssetLink.self) { AssetView(assetID: $0.id) }
            .refreshable { await load() }
            .task { if !loaded { await load() } }
            .sheet(isPresented: $showNew) { NewTicketView { id in router.openTicket(id) } }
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

private struct QuickButton: View {
    let title: String
    let icon: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.title2)
                Text(title).font(.footnote.weight(.semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 70)
        }
        .buttonStyle(.bordered)
    }
}

private struct Metric: View {
    let title: String
    let value: Int
    var alert = false
    var body: some View {
        VStack(spacing: 2) {
            Text("\(value)").font(.title2.weight(.bold)).foregroundStyle(alert ? Brand.danger : .primary)
            Text(title).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, minHeight: 56)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.secondary.opacity(0.12)))
    }
}

struct TicketRow: View {
    let ticket: JSON
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Text(ticket["ticket_number"].text ?? ticket.id).font(.caption.monospaced()).foregroundStyle(.secondary)
                Spacer()
                SLABadge(sla: ticket["sla"])
                PriorityBadge(priority: ticket["priority"].string)
            }
            Text(ticket["title"].string).font(.body.weight(.medium)).lineLimit(2)
            HStack {
                Text(ticket["status"].string)
                Text("·")
                Text(ticket["type"].string)
                Spacer()
                Text(Fmt.relative(ticket["updated"].text ?? ticket["created"].string))
            }
            .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}
