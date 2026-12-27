import UIKit
import SwiftUI

struct AssetView: View {
    let assetID: String
    var onChange: ((JSON) -> Void)? = nil

    @EnvironmentObject private var session: AppSession
    @State private var data: JSON = .null
    @State private var error: String?
    @State private var toast: Toast?
    @State private var busy = false
    @State private var form: CustodyForm.Mode?
    @State private var showScanner = false
    @State private var showTicket = false
    @State private var confirmUnlink: String?

    private var asset: JSON { data["asset"] }
    private var custody: JSON { asset["custody"] }
    private var isOut: Bool { custody["state"].string == "Out" }
    private var isMine: Bool { isOut && custody["holder_email"].string.lowercased() == session.email.lowercased() }

    var body: some View {
        Group {
            if data.isNull { LoadingOrError(error: error) { Task { await load() } } } else { content }
        }
        .navigationTitle(asset["description"].text ?? assetID)
        .navigationBarTitleDisplayMode(.inline)
        .task { if data.isNull { await load() } }
        .refreshable { await load() }
        .toastAlert($toast)
        .sheet(item: $form) { mode in
            CustodyForm(mode: mode, asset: asset) { updated in apply(updated) }
        }
        .sheet(isPresented: $showScanner) {
            ScannerSheet(title: "Scan code to link") { code in Task { await link(code, kind: "barcode") } }
        }
        .sheet(isPresented: $showTicket) {
            NewTicketView(assetID: assetID, assetLabel: asset["description"].string) { id in Router.shared.openTicket(id) }
        }
        .confirmationDialog("Remove this code?", isPresented: Binding(get: { confirmUnlink != nil }, set: { if !$0 { confirmUnlink = nil } }),
                            titleVisibility: .visible) {
            Button("Remove", role: .destructive) { if let c = confirmUnlink { Task { await unlink(c) } } }
        } message: {
            Text("Scanning \(confirmUnlink ?? "") will no longer find this item.")
        }
    }

    private var content: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(asset["description"].text ?? assetID)
                        .font(.title2.bold())
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 6) {
                        if isOut {
                            Badge(text: overdue ? "Overdue" : "Checked Out",
                                  systemImage: overdue ? "exclamationmark.triangle.fill" : "arrow.up.forward.circle.fill",
                                  color: overdue ? .red : .orange)
                        } else if custody["state"].string == "In" {
                            Badge(text: "Available", systemImage: "checkmark.circle.fill", color: .green)
                        }
                        Text(asset.id).font(.caption.monospaced()).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 6)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
            }

            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(custodySummary(custody, fallback: asset["location"].string))
                        .font(.body.weight(.medium))
                    if isOut, let since = custody["out_at"].text {
                        Text("Since " + Fmt.dateTime(since)).font(.subheadline).foregroundStyle(.secondary)
                    }
                    if isOut, let p = custody["production_name"].text {
                        Text("For " + p).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 2)

                if data["canCustody"].bool {
                    if asset["status"].string == "Retired" {
                        Label("This asset is retired.", systemImage: "archivebox").foregroundStyle(.secondary)
                    } else if isMine {
                        primaryAction("Return It", icon: "arrow.uturn.backward") { form = .checkIn }
                        Button { form = .checkOut } label: { Label("Change Location or Return Date", systemImage: "arrow.left.arrow.right") }
                    } else if isOut {
                        primaryAction("Return It for Them", icon: "arrow.uturn.backward") { form = .checkIn }
                        Button { form = .takeOver } label: { Label("Take It Over", systemImage: "person.crop.circle.badge.plus") }
                    } else {
                        primaryAction("Check Out to Me", icon: "arrow.up.forward") { form = .checkOut }
                    }
                }
                Button { showTicket = true } label: { Label("Report a Problem", systemImage: "exclamationmark.bubble") }
                    .disabled(session.isAuditor)
            } header: {
                Text("Custody")
            }

            Section("Details") {
                row("Asset ID", asset.id)
                row("Serial number", asset["serial_number"].string)
                row("Manufacturer", asset["manufacturer"].string)
                row("Category", asset["category"].string)
                row("Status", asset["status"].string)
                row("Home location", asset["location"].string)
                row("Stage", asset["stage"].string)
                row("Owner", asset["owner_email"].string)
            }

            Section {
                ForEach(asset["codes"].array, id: \.self) { c in
                    HStack {
                        Image(systemName: c["kind"].string == "nfc" ? "wave.3.right" : c["kind"].string == "qr" ? "qrcode" : "barcode")
                            .foregroundStyle(.secondary)
                        Text(c["value"].string).font(.callout.monospaced()).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        if data["canLink"].bool {
                            Button(role: .destructive) { confirmUnlink = c["value"].string } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(.borderless)
                        }
                    }
                }
                if data["canLink"].bool {
                    Button { showScanner = true } label: { Label("Link a Barcode or QR Code", systemImage: "barcode.viewfinder") }
                    if NFCManager.isAvailable {
                        Button { Task { await writeTag() } } label: { Label("Write an NFC Sticker", systemImage: "wave.3.right.circle") }
                        Button { Task { await linkExistingTag() } } label: { Label("Link an Existing NFC Tag", systemImage: "link") }
                    }
                }
            } header: {
                HStack { Text("Codes"); if busy { Spacer(); ProgressView() } }
            } footer: {
                Text("The asset ID and serial number always work. Linked codes are extra barcodes, labels or NFC tags that identify this item.")
            }

            let history = data["history"].array
            if !history.isEmpty {
                Section("History") {
                    ForEach(Array(history.enumerated()), id: \.offset) { _, e in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(e["action"].string).font(.subheadline.weight(.semibold))
                                Spacer()
                                Text(Fmt.dateTime(e["at"].string)).font(.caption2).foregroundStyle(.secondary)
                            }
                            Text(historyLine(e)).font(.caption).foregroundStyle(.secondary)
                            if let n = e["note"].text { Text(n).font(.caption) }
                        }
                    }
                }
            }
        }
    }

    private var overdue: Bool {
        guard let due = custody["due_back"].text else { return false }
        return due < Fmt.ymd(Date())
    }

    private func historyLine(_ e: JSON) -> String {
        var parts: [String] = []
        let who = e["holder_email"].text ?? e["actor_email"].string
        if !who.isEmpty { parts.append(who) }
        if let l = e["location_name"].text { parts.append(l) }
        if let d = e["due_back"].text { parts.append("due " + Fmt.dayOnly(d)) }
        if let c = e["code"].text { parts.append(c) }
        if let by = e["returned_by"].text, by != e["holder_email"].string { parts.append("returned by " + by) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func row(_ label: String, _ value: String) -> some View {
        if !value.isEmpty { LabeledContent(label, value: value) }
    }

    private func primaryAction(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .fontWeight(.semibold)
                .frame(maxWidth: .infinity)
        }
        .primaryButtonStyle()
        .controlSize(.large)
        .listRowInsets(EdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16))
    }

    private func load() async {
        error = nil
        do {
            data = try await API.shared.call("getAsset", .string(assetID))
            onChange?(asset)
        } catch {
            self.error = error.localizedDescription
            if !data.isNull { toast = .error(error) }
        }
    }

    private func apply(_ updated: JSON) {
        Task { await load() }
        onChange?(updated)
    }

    private func link(_ code: String, kind: String) async {
        busy = true
        defer { busy = false }
        do {
            let r = try await API.shared.call("linkAssetCode", .string(assetID), asset["version"], .string(code), .string(kind))
            if let n = r["note"].text { toast = Toast(title: "Already linked", message: n) }
            await load()
        } catch {
            toast = .error(error)
        }
    }

    private func unlink(_ code: String) async {
        busy = true
        defer { busy = false }
        do {
            try await API.shared.call("unlinkAssetCode", .string(assetID), asset["version"], .string(code))
            await load()
        } catch {
            toast = .error(error)
        }
    }

    /// Writes a link to this asset onto a sticker, then links the sticker's serial number as well,
    /// so the tag still works if its data is ever wiped.
    private func writeTag() async {
        let base = session.deskURL.isEmpty ? "https://studioulster.com/asset" : session.deskURL
        let url = base + (base.contains("?") ? "&" : "?") + "asset=" + assetID
        do {
            let uid = try await NFCManager.shared.write(url: url)
            await link(uid, kind: "nfc")
            if toast == nil { toast = .done("The NFC sticker now opens this item when scanned.") }
        } catch NFCError.cancelled {
        } catch {
            toast = .error(error)
        }
    }

    private func linkExistingTag() async {
        do {
            let text = try await NFCManager.shared.read()
            await link(text, kind: "nfc")
        } catch NFCError.cancelled {
        } catch {
            toast = .error(error)
        }
    }
}

/// Check out, move, take over or return an item.
struct CustodyForm: View {
    enum Mode: String, Identifiable { case checkOut, takeOver, checkIn; var id: String { rawValue } }

    let mode: Mode
    let asset: JSON
    let onDone: (JSON) -> Void

    @EnvironmentObject private var session: AppSession
    @Environment(\.dismiss) private var dismiss
    @State private var locations: [JSON] = []
    @State private var productions: [JSON] = []
    @State private var locationID = ""
    @State private var otherLocation = ""
    @State private var productionID = ""
    @State private var hasDue = false
    @State private var due = Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date()
    @State private var note = ""
    @State private var busy = false
    @State private var toast: Toast?
    @State private var requestID = newRequestID()
    @State private var takeoverPrompt: String?
    @State private var loadError: String?

    private static let other = "__other__"

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(asset["description"].text ?? asset.id).font(.headline)
                    if asset["custody"]["state"].string == "Out" {
                        Text(custodySummary(asset["custody"])).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section {
                    Picker(mode == .checkIn ? "Returned to" : "Going to", selection: $locationID) {
                        Text("Choose…").tag("")
                        ForEach(locations) { l in
                            Text(l["name"].string + (l["status"].string == "Proposed" ? " (new)" : "")).tag(l.id)
                        }
                        Text("Somewhere else…").tag(Self.other)
                    }
                    if locationID == Self.other {
                        TextField("Type the location", text: $otherLocation)
                    }
                } header: {
                    Text("Location")
                } footer: {
                    if locationID == Self.other {
                        Text("A new location is added for IT to approve. Once approved it appears in everyone's list.")
                    }
                }
                if mode != .checkIn {
                    Section("Production (Optional)") {
                        Picker("Production", selection: $productionID) {
                            Text("None").tag("")
                            ForEach(productions) { p in Text(p["title"].string).tag(p.id) }
                        }
                    }
                    Section {
                        Toggle("Return by a Date", isOn: $hasDue)
                        if hasDue {
                            DatePicker("Due back", selection: $due, in: Date()...(Calendar.current.date(byAdding: .year, value: 1, to: Date()) ?? Date()),
                                       displayedComponents: .date)
                        }
                    } footer: {
                        if hasDue { Text("You'll get a reminder on the day and each day it's overdue.") }
                    }
                }
                Section("Note (Optional)") {
                    TextField("Anything worth recording", text: $note, axis: .vertical).lineLimit(1...4)
                }
                if let loadError { Section { Text(loadError).foregroundStyle(Color.red) } }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if busy { ProgressView() } else { Button(mode == .checkIn ? "Return" : "Confirm") { Task { await save(takeover: mode == .takeOver) } }.disabled(!valid) }
                }
            }
            .toastAlert($toast)
            .confirmationDialog("Already checked out", isPresented: Binding(get: { takeoverPrompt != nil }, set: { if !$0 { takeoverPrompt = nil } }),
                                titleVisibility: .visible) {
                Button("Return it for them and check it out to me") { Task { await save(takeover: true) } }
            } message: {
                Text(takeoverPrompt ?? "")
            }
            .task { await loadLists() }
            .interactiveDismissDisabled(busy)
        }
    }

    private var title: String {
        switch mode {
        case .checkIn: return "Return"
        case .takeOver: return "Take over"
        case .checkOut: return asset["custody"]["state"].string == "Out" ? "Move" : "Check out"
        }
    }

    private var valid: Bool {
        locationID == Self.other ? !otherLocation.trimmingCharacters(in: .whitespaces).isEmpty : !locationID.isEmpty
    }

    private func loadLists() async {
        do {
            async let l = API.shared.call("listLocations")
            async let p = API.shared.call("listActiveProductions")
            locations = try await l["items"].array.filter { ["Managed", "Proposed"].contains($0["status"].string) }
            productions = (try? await p["items"].array) ?? []
            let c = asset["custody"]
            if locationID.isEmpty {
                if mode == .checkOut, let current = c["location_id"].text, locations.contains(where: { $0.id == current }) { locationID = current }
                if mode == .checkOut, let pid = c["production_id"].text { productionID = pid }
                if mode == .checkOut, let d = c["due_back"].text, let date = Fmt.date(d) { hasDue = true; due = date }
            }
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func save(takeover: Bool) async {
        busy = true
        defer { busy = false }
        var o: [String: JSON] = ["asset_id": .string(asset.id), "version": asset["version"], "request_id": .string(requestID)]
        if locationID == Self.other { o["location_text"] = .string(otherLocation.trimmingCharacters(in: .whitespaces)) }
        else { o["location_id"] = .string(locationID) }
        if !note.isEmpty { o["note"] = .string(note) }
        if mode != .checkIn {
            if !productionID.isEmpty { o["production_id"] = .string(productionID) }
            if hasDue { o["due_back"] = .string(Fmt.ymd(due)) }
            if takeover { o["takeover"] = true }
        }
        do {
            let r = try await API.shared.call(mode == .checkIn ? "checkInAsset" : "checkOutAsset", .object(o))
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            dismiss()
            onDone(r["asset"])
        } catch let e as APIError where e.message.contains("on their behalf first?") {
            takeoverPrompt = e.message
        } catch {
            toast = .error(error)
        }
    }
}
