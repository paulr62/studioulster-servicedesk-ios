import SwiftUI

struct LoansView: View {
    enum Scope: String, CaseIterable { case mine = "Mine", all = "Everyone", overdue = "Overdue" }
    @EnvironmentObject private var session: AppSession
    @State private var scope: Scope = .mine
    @State private var items: [JSON] = []
    @State private var today = ""
    @State private var error: String?
    @State private var loading = false
    @State private var search = ""
    @State private var results: [JSON] = []

    var body: some View {
        NavigationStack {
            List {
                if search.isEmpty {
                    Picker("Show", selection: $scope) {
                        ForEach(Scope.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())

                    if items.isEmpty && !loading && error == nil {
                        ContentUnavailableView(scope == .mine ? "Nothing checked out to you" : "Nothing checked out",
                                               systemImage: "shippingbox",
                                               description: Text("Scan an item to check it out."))
                    }
                    ForEach(items) { a in
                        NavigationLink(value: AssetLink(id: a.id)) { LoanRow(item: a, today: today, showHolder: scope != .mine) }
                    }
                } else {
                    Section("Assets") {
                        if results.isEmpty { Text(search.count < 2 ? "Type at least 2 letters." : "No matches.").foregroundStyle(.secondary) }
                        ForEach(results) { a in NavigationLink(value: AssetLink(id: a.id)) { AssetRow(asset: a) } }
                    }
                }
                if let error { Text(error).foregroundStyle(Brand.danger) }
            }
            .navigationTitle("On loan")
            .searchable(text: $search, prompt: "Find any asset")
            .navigationDestination(for: AssetLink.self) { link in AssetView(assetID: link.id) { _ in Task { await load() } } }
            .navigationDestination(for: String.self) { TicketDetailView(ticketID: $0) }
            .refreshable { await load() }
            .task { await load() }
            .onChange(of: scope) { _, _ in Task { await load() } }
            .task(id: search) {
                guard search.count >= 2 else { results = []; return }
                try? await Task.sleep(for: .milliseconds(400))
                if Task.isCancelled { return }
                results = (try? await API.shared.call("searchAssets", .string(search)))?["items"].array ?? []
            }
            .overlay { if loading && items.isEmpty && search.isEmpty { ProgressView() } }
        }
    }

    private func load() async {
        loading = true
        error = nil
        do {
            let r = try await API.shared.call("listLoans", ["mine": .bool(scope == .mine), "overdue": .bool(scope == .overdue)])
            items = r["items"].array
            today = r["today"].string
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }
}

struct LoanRow: View {
    let item: JSON
    let today: String
    let showHolder: Bool
    var body: some View {
        let c = item["custody"]
        let due = c["due_back"].string
        let overdue = !due.isEmpty && !today.isEmpty && due < today
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(item["description"].text ?? item.id).font(.body.weight(.medium)).lineLimit(1)
                Spacer()
                if overdue { Badge(text: "Overdue", color: .red) }
                else if !due.isEmpty && due == today { Badge(text: "Due today", color: .orange) }
            }
            if showHolder { Text(c["holder_name"].text ?? c["holder_email"].string).font(.caption) }
            HStack(spacing: 4) {
                Text(item.id).font(.caption.monospaced())
                if let l = c["location_name"].text { Text("· " + l) }
                if !due.isEmpty { Text("· due " + Fmt.dayOnly(due)) }
            }
            .font(.caption).foregroundStyle(.secondary)
        }
    }
}
