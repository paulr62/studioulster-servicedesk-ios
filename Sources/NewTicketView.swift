import UIKit
import SwiftUI
import PhotosUI

struct NewTicketView: View {
    /// Asset the ticket is about, when logged from the asset screen.
    var assetID: String = ""
    var assetLabel: String = ""
    let onCreated: (String) -> Void

    @EnvironmentObject private var session: AppSession
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var type = "Incident"
    @State private var domain = "IT & Network"
    @State private var impact = "Unknown"
    @State private var production = ""
    @State private var stage = ""
    @State private var desc = ""
    @State private var priority = "P3 - Medium"
    @State private var assignee = "Unassigned"
    @State private var asset = ""
    @State private var assetName = ""
    @State private var photos: [PhotosPickerItem] = []
    @State private var suggestions: [JSON] = []
    @State private var busy = false
    @State private var toast: Toast?
    @State private var requestID = newRequestID()
    @State private var showAssetPicker = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What's wrong, or what do you need?", text: $title, axis: .vertical).lineLimit(1...3)
                    Picker("Type", selection: $type) { ForEach(session.ticketTypes, id: \.self) { Text($0).tag($0) } }
                    Picker("Area", selection: $domain) { ForEach(session.domains, id: \.self) { Text($0).tag($0) } }
                }

                if !suggestions.isEmpty {
                    Section("These articles might help") {
                        ForEach(suggestions) { k in
                            DisclosureGroup(k["title"].string) {
                                if let s = k["symptoms"].text { Text(s).font(.footnote).foregroundStyle(.secondary) }
                                Text(k["resolution"].string).font(.callout).textSelection(.enabled)
                            }
                        }
                    }
                }

                Section {
                    Picker("How is production affected?", selection: $impact) {
                        ForEach(session.impacts, id: \.self) { Text($0).tag($0) }
                    }
                } footer: {
                    Text(session.isAgent ? "Shoot stopped → P1, shoot at risk → P2, otherwise P3. You can set the priority below."
                                         : "Shoot stopped → P1, shoot at risk → P2, otherwise P3. The service desk may adjust it.")
                }

                Section("Where") {
                    TextField("Production / project (optional)", text: $production)
                    TextField("Stage or location (optional)", text: $stage)
                }

                Section("Details") {
                    TextField("Describe the problem: what happened, error messages, what you've tried", text: $desc, axis: .vertical)
                        .lineLimit(4...12)
                    PhotosPicker(selection: $photos, maxSelectionCount: 5, matching: .images) {
                        Label(photos.isEmpty ? "Add photos" : "\(photos.count) photo\(photos.count == 1 ? "" : "s") to attach",
                              systemImage: "camera")
                    }
                }

                if session.isAgent {
                    Section("Service desk") {
                        Picker("Priority", selection: $priority) { ForEach(session.priorities, id: \.self) { Text($0).tag($0) } }
                        Picker("Assignee", selection: $assignee) {
                            Text("Unassigned").tag("Unassigned")
                            ForEach(session.assignees, id: \.self) { u in Text(u["name"].text ?? u["email"].string).tag(u["email"].string) }
                        }
                        Button { showAssetPicker = true } label: {
                            LabeledContent("Asset", value: asset.isEmpty ? "None" : (assetName.isEmpty ? asset : assetName))
                        }
                    }
                } else if !asset.isEmpty {
                    Section("Asset") { Text(assetName.isEmpty ? asset : assetName) }
                }
            }
            .navigationTitle("Log a ticket")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if busy { ProgressView() } else {
                        Button("Submit") { Task { await submit() } }
                            .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .toastAlert($toast)
            .task(id: title) {
                // Suggest knowledge-base articles once the person pauses typing.
                let q = title.trimmingCharacters(in: .whitespaces)
                guard q.count >= 8 else { suggestions = []; return }
                try? await Task.sleep(for: .milliseconds(900))
                if Task.isCancelled { return }
                if let r = try? await API.shared.call("suggestArticles", .string(q)) { suggestions = r["items"].array }
            }
            .onChange(of: impact) { _, v in
                if session.isAgent, let p = ["Shoot stopped": "P1 - Critical", "Shoot at risk": "P2 - High"][v] { priority = p }
            }
            .onAppear {
                if asset.isEmpty && !assetID.isEmpty { asset = assetID; assetName = assetLabel }
                if !session.ticketTypes.contains(type) { type = session.ticketTypes.first ?? "Incident" }
            }
            .sheet(isPresented: $showAssetPicker) {
                ReferencePicker(kind: "Asset") { id, label in asset = id; assetName = label }
            }
            .interactiveDismissDisabled(busy)
        }
    }

    private func submit() async {
        busy = true
        defer { busy = false }
        var o: [String: JSON] = [
            "title": .string(title.trimmingCharacters(in: .whitespacesAndNewlines)), "type": .string(type), "domain": .string(domain),
            "shoot_impact": .string(impact), "desc": .string(desc), "request_id": .string(requestID)
        ]
        if !production.isEmpty { o["production"] = .string(production) }
        if !stage.isEmpty { o["stage"] = .string(stage) }
        if !asset.isEmpty { o["asset_id"] = .string(asset) }
        if session.isAgent {
            o["priority"] = .string(priority)
            if assignee != "Unassigned" { o["assignee"] = .string(assignee) }
        }
        do {
            let r = try await API.shared.call("createTicket", .object(o))
            let id = r["id"].string
            var failed = 0
            for item in photos {
                guard let data = try? await item.loadTransferable(type: Data.self) else { failed += 1; continue }
                let jpeg = UIImage(data: data)?.jpegData(compressionQuality: 0.75) ?? data
                if jpeg.count > session.maxUploadBytes { failed += 1; continue }
                do {
                    try await API.shared.call("uploadTicketFile", .string(id), ["filename": .string("Photo " + Fmt.fileStamp(Date()) + ".jpg"),
                                                                              "mime": "image/jpeg", "data": .string(jpeg.base64EncodedString())])
                } catch { failed += 1 }
            }
            dismiss()
            onCreated(id)
            if failed > 0 {
                Router.shared.openTicket(id)
            }
        } catch {
            toast = .error(error)
        }
    }
}

/// Search picker for linked records (agents): assets, productions, services, tickets.
struct ReferencePicker: View {
    let kind: String
    let onPick: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var q = ""
    @State private var items: [JSON] = []
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                if let error { Text(error).foregroundStyle(Brand.danger) }
                ForEach(items) { i in
                    Button {
                        onPick(i.id, i["label"].string)
                        dismiss()
                    } label: {
                        VStack(alignment: .leading) {
                            Text(i["label"].string)
                            Text(i.id).font(.caption.monospaced()).foregroundStyle(.secondary)
                        }
                    }
                }
                if q.count >= 2 && items.isEmpty && error == nil { Text("No matches.").foregroundStyle(.secondary) }
            }
            .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Type at least 2 letters")
            .navigationTitle("Choose " + kind.lowercased())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .destructiveAction) { Button("None") { onPick("", ""); dismiss() } }
            }
            .task(id: q) {
                guard q.count >= 2 else { items = []; return }
                try? await Task.sleep(for: .milliseconds(400))
                if Task.isCancelled { return }
                do {
                    items = try await API.shared.call("searchReferences", .string(kind), .string(q))["items"].array
                    error = nil
                } catch { self.error = error.localizedDescription }
            }
        }
    }
}
