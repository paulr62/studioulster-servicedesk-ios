import UIKit
import SwiftUI

struct ScanView: View {
    @EnvironmentObject private var session: AppSession
    @State private var path = NavigationPath()
    @State private var showScanner = false
    @State private var manual = ""
    @State private var busy = false
    @State private var result: JSON = .null
    @State private var toast: Toast?
    @State private var recent: [JSON] = []
    @State private var linkCode: String?
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    /// Side by side normally; stacked at the largest text sizes so the labels never squash.
    private var entryLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    entryLayout {
                        BigButton(title: "Scan Code", subtitle: "Barcode or QR label", icon: "barcode.viewfinder") { showScanner = true }
                        BigButton(title: "Tap Tag", subtitle: NFCManager.isAvailable ? "NFC sticker" : "Not available", icon: "wave.3.right") {
                            Task { await readNFC() }
                        }
                        .disabled(!NFCManager.isAvailable)
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                Section {
                    HStack {
                        TextField("Or type an asset ID, serial or code", text: $manual)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .submitLabel(.search)
                            .onSubmit { Task { await lookup(manual) } }
                        if busy { ProgressView() } else {
                            Button("Find") { Task { await lookup(manual) } }.disabled(manual.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }
                } footer: {
                    Text("Scan an item's QR label, NFC sticker, manufacturer barcode or serial number to check it out or return it.")
                }

                if !result.isNull { resultSection }

                if !recent.isEmpty {
                    Section("Recently Scanned") {
                        ForEach(recent) { a in
                            NavigationLink(value: AssetLink(id: a.id)) { AssetRow(asset: a) }
                        }
                    }
                }
            }
            .navigationTitle("Scan")
            .navigationDestination(for: AssetLink.self) { link in
                AssetView(assetID: link.id) { updated in remember(updated) }
            }
            .navigationDestination(for: String.self) { TicketDetailView(ticketID: $0) }
            .sheet(isPresented: $showScanner) {
                ScannerSheet(title: "Scan a code") { code in Task { await lookup(code) } }
            }
            .sheet(item: Binding(get: { linkCode.map(SheetID.init) }, set: { linkCode = $0?.id })) { c in
                LinkUnknownCodeView(code: c.id) { asset in
                    result = .null
                    remember(asset)
                    path.append(AssetLink(id: asset.id))
                }
            }
            .toastAlert($toast)
        }
    }

    @ViewBuilder
    private var resultSection: some View {
        let assets = result["assets"].array
        let locations = result["locations"].array
        let code = result["code"].string
        if assets.isEmpty && locations.isEmpty {
            Section("Not Recognised") {
                Text("Nothing is linked to “\(code)” yet.").font(.callout)
                if session.canLinkCodes {
                    Button { linkCode = code } label: { Label("Link this code to an asset", systemImage: "link.badge.plus") }
                } else {
                    Text("Ask IT to link this code to the right item, or search for the item on the On loan tab.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        } else {
            if !assets.isEmpty {
                Section(assets.count == 1 ? "Found" : "Several Items Match “\(code)”") {
                    ForEach(assets) { a in NavigationLink(value: AssetLink(id: a.id)) { AssetRow(asset: a) } }
                }
            }
            if !locations.isEmpty {
                Section("Location Label") {
                    ForEach(locations) { l in
                        Label(l["name"].string, systemImage: "mappin.and.ellipse")
                    }
                    Text("This is a location label, not an item. Scan the item itself to check it in or out.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func readNFC() async {
        do {
            let text = try await NFCManager.shared.read()
            await lookup(text)
        } catch NFCError.cancelled {
        } catch {
            toast = .error(error)
        }
    }

    private func lookup(_ raw: String) async {
        let code = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !code.isEmpty else { return }
        busy = true
        defer { busy = false }
        do {
            let r = try await API.shared.call("lookupAssetCode", .string(code))
            manual = ""
            let assets = r["assets"].array
            if assets.count == 1 && r["locations"].array.isEmpty {
                result = .null
                remember(assets[0])
                path.append(AssetLink(id: assets[0].id))
            } else {
                result = r
            }
        } catch {
            toast = .error(error)
        }
    }

    private func remember(_ asset: JSON) {
        recent.removeAll { $0.id == asset.id }
        recent.insert(asset, at: 0)
        if recent.count > 10 { recent.removeLast() }
    }
}

/// One of the two large ways in on the Scan tab.
private struct BigButton: View {
    let title: String
    let subtitle: String
    let icon: String
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: icon)
                    .font(.largeTitle)
                    .foregroundStyle(isEnabled ? Brand.accent : Color.secondary)
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline).foregroundStyle(.primary)
                    Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 130, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

struct AssetRow: View {
    let asset: JSON
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(asset["description"].text ?? asset.id).font(.body.weight(.medium))
            HStack(spacing: 6) {
                Text(asset.id).font(.caption.monospaced())
                if let s = asset["serial_number"].text { Text("· " + s).font(.caption) }
            }
            .foregroundStyle(.secondary)
            Text(custodySummary(asset["custody"], fallback: asset["location"].string)).font(.caption).foregroundStyle(.secondary)
        }
    }
}

func custodySummary(_ c: JSON, fallback: String = "") -> String {
    if c["state"].string == "Out" {
        var s = "Out — " + (c["holder_name"].text ?? c["holder_email"].string)
        if let l = c["location_name"].text { s += " · " + l }
        if let d = c["due_back"].text { s += " · due " + Fmt.dayOnly(d) }
        return s
    }
    if c["state"].string == "In" { return "In · " + c["location_name"].string }
    return fallback.isEmpty ? "No custody recorded yet" : fallback
}

/// Links a code nobody recognises to an asset (Admin, Agent and Asset RW).
struct LinkUnknownCodeView: View {
    let code: String
    let onLinked: (JSON) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var q = ""
    @State private var items: [JSON] = []
    @State private var toast: Toast?
    @State private var busy = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Code", value: code)
                } footer: {
                    Text("Search for the item this code belongs to. Scanning the code will then find the item.")
                }
                ForEach(items) { a in
                    Button { Task { await link(a) } } label: { AssetRow(asset: a) }.disabled(busy)
                }
            }
            .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Description, asset ID or serial")
            .navigationTitle("Link Code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .task(id: q) {
                guard q.count >= 2 else { items = []; return }
                try? await Task.sleep(for: .milliseconds(400))
                if Task.isCancelled { return }
                items = (try? await API.shared.call("searchAssets", .string(q)))?["items"].array ?? []
            }
            .toastAlert($toast)
        }
    }

    private func link(_ asset: JSON) async {
        busy = true
        defer { busy = false }
        let kind = code.hasPrefix("NFC:") ? "nfc" : "barcode"
        do {
            let r = try await API.shared.call("linkAssetCode", .string(asset.id), asset["version"], .string(code), .string(kind))
            dismiss()
            onLinked(r["asset"])
        } catch {
            toast = .error(error)
        }
    }
}
