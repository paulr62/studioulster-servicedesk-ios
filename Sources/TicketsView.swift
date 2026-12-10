import SwiftUI

struct TicketsView: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var router: Router
    @State private var items: [JSON] = []
    @State private var hasMore = false
    @State private var offset = 0
    @State private var loading = false
    @State private var error: String?
    @State private var search = ""
    @State private var mine = true
    @State private var type = ""
    @State private var priority = ""
    @State private var status = ""
    @State private var hideClosed = true
    @State private var showNew = false
    @State private var path = NavigationPath()

    private let closed = ["Resolved", "Closed", "Completed", "Failed", "Fulfilled", "Rejected", "Deleted"]

    private var visible: [JSON] {
        hideClosed && status.isEmpty ? items.filter { !closed.contains($0["status"].string) } : items
    }

    private var statusOptions: [String] {
        let types = type.isEmpty ? session.ticketTypes : [type]
        var seen: [String] = []
        for t in types { for s in session.statuses(for: t) where !seen.contains(s) { seen.append(s) } }
        return seen
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if session.isAgent {
                    Picker("Show", selection: $mine) {
                        Text("Assigned to me").tag(true)
                        Text("All tickets").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                if !visible.isEmpty {
                    ForEach(visible) { t in
                        NavigationLink(value: t.id) { TicketRow(ticket: t) }
                    }
                } else if !loading && error == nil {
                    ContentUnavailableView("No tickets", systemImage: "tray",
                                           description: Text(hideClosed ? "No open tickets match. Turn off “Hide closed” to see older ones." : "No tickets match."))
                }
                if hasMore {
                    Button {
                        Task { await load(reset: false) }
                    } label: {
                        HStack { Spacer(); if loading { ProgressView() } else { Text("Load more") }; Spacer() }
                    }
                } else if loading {
                    HStack { Spacer(); ProgressView(); Spacer() }
                }
                if let error { Text(error).foregroundStyle(Brand.danger) }
            }
            .navigationTitle("Tickets")
            .searchable(text: $search, prompt: "Title or ticket number")
            .onSubmit(of: .search) { Task { await load(reset: true) } }
            .onChange(of: search) { _, v in if v.isEmpty { Task { await load(reset: true) } } }
            .onChange(of: mine) { _, _ in Task { await load(reset: true) } }
            .refreshable { await load(reset: true) }
            .task { if items.isEmpty { await load(reset: true) } }
            .navigationDestination(for: String.self) { TicketDetailView(ticketID: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { filterMenu }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showNew = true } label: { Image(systemName: "plus") }.accessibilityLabel("Log a ticket")
                }
            }
            .sheet(isPresented: $showNew) {
                NewTicketView { id in
                    Task { await load(reset: true) }
                    path.append(id)
                }
            }
        }
    }

    private var filterMenu: some View {
        Menu {
            Toggle("Hide closed", isOn: $hideClosed)
            Picker("Type", selection: $type) {
                Text("Any type").tag("")
                ForEach(session.ticketTypes, id: \.self) { Text($0).tag($0) }
            }
            Picker("Priority", selection: $priority) {
                Text("Any priority").tag("")
                ForEach(session.priorities, id: \.self) { Text($0).tag($0) }
            }
            Picker("Status", selection: $status) {
                Text("Any status").tag("")
                ForEach(statusOptions, id: \.self) { Text($0).tag($0) }
            }
            if !type.isEmpty || !priority.isEmpty || !status.isEmpty {
                Button("Clear filters") { type = ""; priority = ""; status = "" }
            }
        } label: {
            Image(systemName: type.isEmpty && priority.isEmpty && status.isEmpty
                  ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
        }
        .onChange(of: type) { _, _ in Task { await load(reset: true) } }
        .onChange(of: priority) { _, _ in Task { await load(reset: true) } }
        .onChange(of: status) { _, _ in Task { await load(reset: true) } }
    }

    private func load(reset: Bool) async {
        if loading && !reset { return }
        loading = true
        error = nil
        let start = reset ? 0 : offset
        var o: [String: JSON] = ["limit": 30, "offset": .number(Double(start))]
        if session.isAgent && mine { o["mine"] = true }
        if !type.isEmpty { o["type"] = .string(type) }
        if !priority.isEmpty { o["priority"] = .string(priority) }
        if !status.isEmpty { o["status"] = .string(status) }
        let q = search.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty { o["q"] = .string(q) }
        do {
            let r = try await API.shared.call("listTickets", .object(o))
            let page = r["items"].array
            items = reset ? page : items + page
            offset = start + 30
            hasMore = r["hasMore"].bool
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }
}
