import UIKit
import SwiftUI
import PhotosUI
import QuickLook
import UniformTypeIdentifiers

struct TicketDetailView: View {
    let ticketID: String
    @EnvironmentObject private var session: AppSession
    @State private var ticket: JSON = .null
    @State private var children: [JSON] = []
    @State private var error: String?
    @State private var toast: Toast?
    @State private var busy = false

    @State private var reply = ""
    @State private var internalNote = false
    @State private var hours = 0.0
    @State private var replyID = newRequestID()

    @State private var showEdit = false
    @State private var showRate = false
    @State private var showApprove: String?
    @State private var photoItems: [PhotosPickerItem] = []
    @State private var showFiles = false
    @State private var previewURL: URL?

    var body: some View {
        Group {
            if ticket.isNull {
                LoadingOrError(error: error) { Task { await load() } }
            } else {
                content
            }
        }
        .navigationTitle(ticket["ticket_number"].text ?? "Ticket")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if session.isAgent && ticket["canEdit"].bool {
                ToolbarItem(placement: .primaryAction) {
                    Button { showEdit = true } label: {
                        Label("Update Ticket", systemImage: "slider.horizontal.3")
                    }
                }
            }
        }
        .task { if ticket.isNull { await load() } }
        .refreshable { await load() }
        .toastAlert($toast)
        .quickLookPreview($previewURL)
        .onChange(of: previewURL) { old, new in
            // Delete the downloaded copy as soon as the preview closes.
            if let old, new == nil { AttachmentFiles.remove(old) }
        }
        .onDisappear { if let previewURL { AttachmentFiles.remove(previewURL) } }
        .sheet(isPresented: $showEdit) {
            TicketEditView(ticket: ticket) { updated in ticket = updated }
        }
        .sheet(isPresented: $showRate) {
            RateView(ticketID: ticketID) { Task { await load() } }
                .presentationDetents([.medium, .large])
        }
        .sheet(item: Binding(get: { showApprove.map(SheetID.init) }, set: { showApprove = $0?.id })) { d in
            ApproveView(ticket: ticket, decision: d.id) { updated in ticket = updated }
                .presentationDetents([.medium, .large])
        }
        .fileImporter(isPresented: $showFiles, allowedContentTypes: [.item], allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first { Task { await uploadFile(url) } }
        }
        .onChange(of: photoItems) { _, items in
            guard !items.isEmpty else { return }
            Task {
                for item in items { await uploadPhoto(item) }
                photoItems = []
            }
        }
    }

    private var content: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 10) {
                    Text(ticket["title"].string)
                        .font(.title2.bold())
                        .fixedSize(horizontal: false, vertical: true)
                    let status = StatusLabel(status: ticket["status"].string)
                    HStack(spacing: 6) {
                        Badge(text: ticket["status"].string, color: status.color)
                        PriorityBadge(priority: ticket["priority"].string)
                        SLABadge(sla: ticket["sla"])
                    }
                }
                .padding(.vertical, 6)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
            }

            if ticket["canApprove"].bool || (ticket["canRate"].bool && ticket["satisfaction"].isNull) {
                Section {
                    if ticket["canApprove"].bool {
                        VStack(alignment: .leading, spacing: 12) {
                            Label("This change is waiting for your approval.", systemImage: "checkmark.seal")
                                .font(.subheadline)
                            HStack(spacing: 12) {
                                Button { showApprove = "Approved" } label: { Text("Approve").frame(maxWidth: .infinity) }
                                    .primaryButtonStyle()
                                Button(role: .destructive) { showApprove = "Rejected" } label: { Text("Reject").frame(maxWidth: .infinity) }
                                    .secondaryButtonStyle()
                            }
                            .controlSize(.large)
                        }
                        .padding(.vertical, 4)
                    }
                    if ticket["canRate"].bool && ticket["satisfaction"].isNull {
                        Button { showRate = true } label: { Label("Rate How This Was Handled", systemImage: "hand.thumbsup") }
                    }
                }
            }

            Section("Details") {
                field("Type", ticket["type"].string)
                field("Assignee", session.assigneeName(ticket["assignee"].string))
                field("Requester", ticket["requester_email"].text ?? ticket["creator_email"].string)
                field("Created", Fmt.dateTime(ticket["created"].string))
                field("Updated", Fmt.dateTime(ticket["updated"].string))
                if let due = ticket["sla"]["due"].text { field("Resolution Due", Fmt.dateTime(due)) }
                field("Domain", ticket["domain"].string)
                field("Production Impact", ticket["shoot_impact"].string)
                field("Production", ticket["production"].string)
                field("Stage / Location", ticket["stage"].string)
                if let asset = ticket["asset_id"].text {
                    NavigationLink(value: AssetLink(id: asset)) { LabeledContent("Asset", value: asset) }
                }
                if let s = ticket["satisfaction"]["rating"].text {
                    field("Rating", (s == "up" ? "👍 " : "👎 ") + ticket["satisfaction"]["comment"].string)
                }
            }

            if let desc = ticket["desc"].text {
                Section("Description") { Text(desc).textSelection(.enabled) }
            }
            if let resolution = ticket["resolution"].text {
                Section("Resolution") { Text(resolution).textSelection(.enabled) }
            }
            if session.isAgent, ticket["type"].string == "Change" {
                Section("Change") {
                    field("Classification", ticket["change_type"].string)
                    field("Risk", ticket["change_risk"].string)
                    field("Approver", ticket["approver"].string)
                    field("Scheduled", Fmt.dateTime(ticket["scheduled"].string))
                    if let r = ticket["change_reason"].text { Text(r).font(.callout) }
                }
            }

            Section {
                ForEach(ticket["attachments"].array, id: \.self) { a in
                    Button { Task { await open(a) } } label: {
                        HStack {
                            Image(systemName: a["file_id"].isNull ? "link" : "doc")
                            VStack(alignment: .leading) {
                                Text(a["name"].string).lineLimit(1)
                                if let size = a["size"].double { Text(Fmt.bytes(Int(size))).font(.caption).foregroundStyle(.secondary) }
                            }
                        }
                    }
                }
                if !session.isAuditor {
                    PhotosPicker(selection: $photoItems, maxSelectionCount: 5, matching: .images) {
                        Label("Add Photos", systemImage: "photo.on.rectangle")
                    }
                    Button { showFiles = true } label: { Label("Add a File", systemImage: "paperclip") }
                }
            } header: {
                HStack { Text("Attachments"); if busy { Spacer(); ProgressView() } }
            }

            if !children.isEmpty {
                Section("Linked Tickets") {
                    ForEach(children) { c in NavigationLink(value: c.id) { TicketRow(ticket: c) } }
                }
            }

            if !session.isAuditor {
                Section(session.isAgent ? "Reply or Add a Note" : "Reply") {
                    TextField(internalNote ? "Internal note (agents only)" : "Write a reply", text: $reply, axis: .vertical)
                        .lineLimit(3...10)
                    if session.isAgent {
                        Toggle("Internal Note", isOn: $internalNote)
                        Stepper(value: $hours, in: 0...24, step: 0.25) {
                            Text(hours == 0 ? "No time logged" : "Log \(hours.formatted()) hours")
                        }
                    }
                    Button {
                        Task { await sendReply() }
                    } label: {
                        HStack { Spacer(); if busy { ProgressView() } else { Text(internalNote ? "Add Internal Note" : "Send Reply").bold() }; Spacer() }
                    }
                    .disabled(busy || reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            Section("Activity") {
                ForEach(Array(ticket["timeline"].array.reversed().enumerated()), id: \.offset) { _, e in
                    let automated = e["author_email"].string == "automation"
                    let name = automated ? "Service Desk" : session.assigneeName(e["author_email"].string)
                    HStack(alignment: .top, spacing: 10) {
                        Avatar(name: name, automated: automated)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(name).font(.subheadline.weight(.semibold))
                                if e["isInternal"].bool { Badge(text: "Internal", systemImage: "lock.fill", color: .orange) }
                                Spacer(minLength: 4)
                                Text(Fmt.relative(e["t"].string)).font(.caption).foregroundStyle(.secondary)
                            }
                            Text(e["txt"].string)
                                .font(automated ? .subheadline : .body)
                                .foregroundStyle(automated ? .secondary : .primary)
                                .textSelection(.enabled)
                        }
                    }
                    .padding(.vertical, 3)
                    .listRowBackground(e["isInternal"].bool ? Color.orange.opacity(0.08) : nil)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .navigationDestination(for: AssetLink.self) { AssetView(assetID: $0.id) }
        .navigationDestination(for: String.self) { TicketDetailView(ticketID: $0) }
    }

    @ViewBuilder
    private func field(_ label: String, _ value: String) -> some View {
        if !value.isEmpty { LabeledContent(label) { Text(value).multilineTextAlignment(.trailing) } }
    }

    private func load() async {
        error = nil
        do {
            let r = try await API.shared.call("getTicket", .string(ticketID))
            ticket = r["ticket"]
            children = r["children"].array
        } catch {
            self.error = error.localizedDescription
            if !ticket.isNull { toast = .error(error) }
        }
    }

    private func sendReply() async {
        let text = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        busy = true
        defer { busy = false }
        do {
            let r = try await API.shared.call("addTimelineNoteWithMentions", .string(ticketID), .string(text), "",
                                              .number(session.isAgent ? hours : 0), .bool(session.isAgent && internalNote),
                                              .string(replyID))
            ticket = r["ticket"]
            reply = ""
            hours = 0
            internalNote = false
            replyID = newRequestID()
            if let m = r["message"].text { toast = Toast(title: "Reply added", message: m) }
            else if let w = r["warning"].text { toast = Toast(title: "Saved", message: w) }
            await session.refreshNoticeCount()
        } catch {
            toast = .error(error)
        }
    }

    private func upload(name: String, mime: String, data: Data) async {
        guard data.count <= session.maxUploadBytes else {
            toast = Toast(title: "File too large", message: "\(name) is \(Fmt.bytes(data.count)). The limit is \(Fmt.bytes(session.maxUploadBytes)).")
            return
        }
        busy = true
        defer { busy = false }
        do {
            let r = try await API.shared.call("uploadTicketFile", .string(ticketID),
                                              ["filename": .string(name), "mime": .string(mime), "data": .string(data.base64EncodedString())])
            ticket = r["ticket"]
        } catch {
            toast = .error(error)
        }
    }

    private func uploadPhoto(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self) else {
            toast = Toast(title: "Couldn't read photo", message: "Try choosing it again.")
            return
        }
        // Re-encode as JPEG so HEIC photos open everywhere and stay small.
        let jpeg = UIImage(data: data).flatMap { downscaled($0).jpegData(compressionQuality: 0.8) } ?? data
        let name = "Photo " + Fmt.fileStamp(Date()) + ".jpg"
        await upload(name: name, mime: "image/jpeg", data: jpeg)
    }

    private func downscaled(_ image: UIImage) -> UIImage {
        let maxSide: CGFloat = 2400
        let size = image.size
        guard max(size.width, size.height) > maxSide else { return image }
        let scale = maxSide / max(size.width, size.height)
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: target)) }
    }

    private func uploadFile(_ url: URL) async {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            toast = Toast(title: "Couldn't read file", message: url.lastPathComponent)
            return
        }
        let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        await upload(name: url.lastPathComponent, mime: mime, data: data)
    }

    private func open(_ a: JSON) async {
        if let link = a["url"].text {
            // Only open web links: ticket data must not be able to launch other apps or URL schemes.
            guard let url = URL(string: link), url.scheme?.lowercased() == "https" else {
                toast = Toast(title: "Link Not Opened", message: "Only secure web links (https) can be opened from a ticket.")
                return
            }
            _ = await UIApplication.shared.open(url)
            return
        }
        busy = true
        defer { busy = false }
        do {
            let r = try await API.shared.call("downloadTicketFile", .string(ticketID), a["file_id"])
            guard let data = Data(base64Encoded: r["data"].string) else { throw APIError(message: "The file could not be read.") }
            let dir = try AttachmentFiles.newFolder()
            let safe = r["filename"].string.replacingOccurrences(of: "/", with: "_")
            let file = dir.appendingPathComponent(safe.isEmpty ? "attachment" : safe)
            try data.write(to: file, options: .completeFileProtection)
            previewURL = file
        } catch {
            toast = .error(error)
        }
    }
}

// MARK: - Agent update

struct TicketEditView: View {
    let ticket: JSON
    let onSaved: (JSON) -> Void
    @EnvironmentObject private var session: AppSession
    @Environment(\.dismiss) private var dismiss
    @State private var status = ""
    @State private var priority = ""
    @State private var assignee = ""
    @State private var resolution = ""
    @State private var busy = false
    @State private var toast: Toast?

    var body: some View {
        NavigationStack {
            Form {
                Picker("Status", selection: $status) {
                    ForEach(statusOptions, id: \.self) { Text($0).tag($0) }
                }
                Picker("Priority", selection: $priority) {
                    ForEach(session.priorities, id: \.self) { Text($0).tag($0) }
                }
                Picker("Assignee", selection: $assignee) {
                    Text("Unassigned").tag("Unassigned")
                    ForEach(session.assignees, id: \.self) { u in
                        Text(u["name"].text ?? u["email"].string).tag(u["email"].string)
                    }
                    if !assignee.isEmpty, assignee != "Unassigned",
                       !session.assignees.contains(where: { $0["email"].string == assignee }) {
                        Text(assignee).tag(assignee)
                    }
                }
                Button("Assign to Me") { assignee = session.email }
                Section("Resolution") {
                    TextField("What was done to fix it", text: $resolution, axis: .vertical).lineLimit(3...8)
                }
            }
            .navigationTitle("Update Ticket")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if busy { ProgressView() } else { Button("Save") { Task { await save() } } }
                }
            }
            .toastAlert($toast)
            .onAppear {
                status = ticket["status"].string
                priority = ticket["priority"].string
                assignee = ticket["assignee"].text ?? "Unassigned"
                resolution = ticket["resolution"].string
            }
        }
    }

    private var statusOptions: [String] {
        var s = session.statuses(for: ticket["type"].string)
        if !s.contains(status) && !status.isEmpty { s.insert(status, at: 0) }
        return s
    }

    private func save() async {
        var o: [String: JSON] = ["id": .string(ticket.id), "version": ticket["version"]]
        if status != ticket["status"].string { o["status"] = .string(status) }
        if priority != ticket["priority"].string { o["priority"] = .string(priority) }
        if assignee != (ticket["assignee"].text ?? "Unassigned") { o["assignee"] = .string(assignee) }
        if resolution != ticket["resolution"].string { o["resolution"] = .string(resolution) }
        guard o.count > 2 else { dismiss(); return }
        busy = true
        defer { busy = false }
        do {
            let r = try await API.shared.call("updateTicket", .object(o))
            onSaved(r["ticket"])
            if let w = r["warning"].text { toast = Toast(title: "Saved", message: w) } else { dismiss() }
        } catch {
            toast = .error(error)
        }
    }
}

// MARK: - Change approval

struct ApproveView: View {
    let ticket: JSON
    let decision: String
    let onSaved: (JSON) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var reason = ""
    @State private var busy = false
    @State private var toast: Toast?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(ticket["title"].string).font(.headline)
                    if let r = ticket["change_reason"].text { Text(r).font(.callout) }
                }
                Section(decision == "Approved" ? "Approval note" : "Reason for rejecting") {
                    TextField("Required", text: $reason, axis: .vertical).lineLimit(3...8)
                }
            }
            .navigationTitle(decision == "Approved" ? "Approve Change" : "Reject Change")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if busy { ProgressView() } else {
                        Button(decision == "Approved" ? "Approve" : "Reject") { Task { await save() } }
                            .disabled(reason.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .toastAlert($toast)
        }
    }

    private func save() async {
        busy = true
        defer { busy = false }
        do {
            let r = try await API.shared.call("approveChange", .string(ticket.id), ticket["version"], .string(decision), .string(reason))
            onSaved(r["ticket"])
            dismiss()
        } catch {
            toast = .error(error)
        }
    }
}

// MARK: - Rating

struct RateView: View {
    let ticketID: String
    let onDone: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var rating = ""
    @State private var comment = ""
    @State private var busy = false
    @State private var toast: Toast?

    var body: some View {
        NavigationStack {
            Form {
                Section("How Did We Do?") {
                    HStack(spacing: 16) {
                        choice("up", "👍", "Good")
                        choice("down", "👎", "Not good")
                    }
                    .padding(.vertical, 6)
                }
                Section("Comment (Optional)") {
                    TextField("Anything we should know?", text: $comment, axis: .vertical).lineLimit(2...6)
                }
            }
            .navigationTitle("Rate This Ticket")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    if busy { ProgressView() } else { Button("Send") { Task { await save() } }.disabled(rating.isEmpty) }
                }
            }
            .toastAlert($toast)
        }
    }

    private func choice(_ value: String, _ emoji: String, _ label: String) -> some View {
        Button { rating = value } label: {
            VStack { Text(emoji).font(.largeTitle); Text(label).font(.footnote) }
                .frame(maxWidth: .infinity, minHeight: 80)
                .background(RoundedRectangle(cornerRadius: 12).stroke(rating == value ? Brand.accent : Color.secondary.opacity(0.4), lineWidth: 2))
        }
        .buttonStyle(.plain)
    }

    private func save() async {
        busy = true
        defer { busy = false }
        do {
            try await API.shared.call("rateTicket", .string(ticketID), .string(rating), .string(comment))
            onDone()
            dismiss()
        } catch {
            toast = .error(error)
        }
    }
}

/// Initials in a circle for people, a gear for the service desk's own updates.
struct Avatar: View {
    let name: String
    var automated = false
    @ScaledMetric(relativeTo: .subheadline) private var size: CGFloat = 30

    private var initials: String {
        let words = name.split(whereSeparator: { $0 == " " || $0 == "." || $0 == "@" })
        return words.prefix(2).compactMap { $0.first.map(String.init) }.joined().uppercased()
    }

    var body: some View {
        ZStack {
            Circle().fill(automated ? Color.secondary.opacity(0.18) : Brand.accent.opacity(0.18))
            if automated {
                Image(systemName: "gearshape.fill").font(.caption).foregroundStyle(.secondary)
            } else {
                Text(initials).font(.caption.weight(.semibold)).foregroundStyle(Brand.accent)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Downloaded attachments live in their own temporary folders and are deleted after viewing
/// (and any leftovers at the next launch).
enum AttachmentFiles {
    private static let prefix = "attachment-"

    static func newFolder() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(prefix + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                attributes: [.protectionKey: FileProtectionType.complete])
        return dir
    }

    static func remove(_ file: URL) {
        let dir = file.deletingLastPathComponent()
        guard dir.lastPathComponent.hasPrefix(prefix) else { return }
        try? FileManager.default.removeItem(at: dir)
    }

    static func removeAll() {
        let tmp = FileManager.default.temporaryDirectory
        let items = (try? FileManager.default.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil)) ?? []
        for item in items where item.lastPathComponent.hasPrefix(prefix) {
            try? FileManager.default.removeItem(at: item)
        }
    }
}
