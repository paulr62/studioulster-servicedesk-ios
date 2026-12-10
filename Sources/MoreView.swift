import UIKit
import SwiftUI
import UserNotifications

struct MoreView: View {
    @EnvironmentObject private var session: AppSession

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink { NotificationsView() } label: {
                        HStack {
                            Label("Notifications", systemImage: "bell")
                            Spacer()
                            if session.unreadNotices > 0 { Badge(text: "\(session.unreadNotices)", color: Brand.mint) }
                        }
                    }
                    NavigationLink { KnowledgeBaseView() } label: { Label("Knowledge base", systemImage: "book") }
                }
                Section {
                    NavigationLink { SettingsView() } label: { Label("Settings", systemImage: "gearshape") }
                    if let url = URL(string: session.deskURL), !session.deskURL.isEmpty {
                        Link(destination: url) { Label("Open the full service desk", systemImage: "safari") }
                    }
                }
                Section {
                    LabeledContent("Signed in as", value: session.email)
                    LabeledContent("Role", value: session.role)
                    Button("Sign out", role: .destructive) { session.signOut() }
                } footer: {
                    Text("Studio Ulster Service Desk \(Config.version) · server \(session.boot["version"].string)")
                }
            }
            .navigationTitle("More")
            .navigationDestination(for: String.self) { TicketDetailView(ticketID: $0) }
            .navigationDestination(for: AssetLink.self) { AssetView(assetID: $0.id) }
        }
    }
}

struct NotificationsView: View {
    @EnvironmentObject private var session: AppSession
    @State private var items: [JSON] = []
    @State private var error: String?
    @State private var loaded = false
    @State private var toast: Toast?

    var body: some View {
        List {
            if loaded && items.isEmpty && error == nil {
                ContentUnavailableView("No notifications", systemImage: "bell.slash")
            }
            ForEach(items) { n in
                let unread = n["status"].string == "Unread"
                Button { Task { await open(n) } } label: {
                    HStack(alignment: .top, spacing: 10) {
                        Circle().fill(unread ? Brand.mint : Color.clear).frame(width: 8, height: 8).padding(.top, 6)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(n["title"].string).font(unread ? .body.weight(.semibold) : .body).foregroundStyle(.primary)
                            Text(Fmt.relative(n["created"].string)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .swipeActions {
                    if unread { Button("Mark read") { Task { await markRead(n) } }.tint(.blue) }
                }
            }
            if let error { Text(error).foregroundStyle(Brand.danger) }
        }
        .navigationTitle("Notifications")
        .refreshable { await load() }
        .task { await load() }
        .toastAlert($toast)
        .overlay { if !loaded { ProgressView() } }
    }

    private func load() async {
        error = nil
        do {
            items = try await API.shared.call("v8Query", ["kind": "Notice"])["items"].array
            await session.refreshNoticeCount()
        } catch {
            self.error = error.localizedDescription
        }
        loaded = true
    }

    private func markRead(_ n: JSON) async {
        do {
            try await API.shared.call("v8Action", ["id": .string(n.id), "version": n["version"], "action": "Read notice"])
            if let i = items.firstIndex(where: { $0.id == n.id }), case .object(var o) = items[i] {
                o["status"] = "Read"
                items[i] = .object(o)
            }
            await session.refreshNoticeCount()
        } catch {
            toast = .error(error)
        }
    }

    private func open(_ n: JSON) async {
        if n["status"].string == "Unread" { await markRead(n) }
        if let t = n["ticket_id"].text { Router.shared.openTicket(t) }
    }
}

struct KnowledgeBaseView: View {
    @State private var q = ""
    @State private var items: [JSON] = []
    @State private var searched = false

    var body: some View {
        List {
            if !searched {
                Text("Search for a problem to see how to fix it yourself.").foregroundStyle(.secondary)
            } else if items.isEmpty {
                Text("No articles match. Try different words, or log a ticket.").foregroundStyle(.secondary)
            }
            ForEach(items) { k in
                DisclosureGroup {
                    if let s = k["symptoms"].text { Text(s).font(.footnote).foregroundStyle(.secondary) }
                    Text(k["resolution"].string).font(.callout).textSelection(.enabled)
                } label: {
                    Text(k["title"].string).font(.body.weight(.medium))
                }
            }
        }
        .navigationTitle("Knowledge base")
        .searchable(text: $q, placement: .navigationBarDrawer(displayMode: .always), prompt: "Describe the problem")
        .task(id: q) {
            let term = q.trimmingCharacters(in: .whitespaces)
            guard term.count >= 4 else { items = []; searched = false; return }
            try? await Task.sleep(for: .milliseconds(500))
            if Task.isCancelled { return }
            items = (try? await API.shared.call("suggestArticles", .string(term)))?["items"].array ?? []
            searched = true
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var session: AppSession
    @State private var toast: Toast?
    @State private var busy = false
    @State private var pushAllowed: Bool?

    var body: some View {
        Form {
            Section {
                toggle("Push notifications", key: "push")
                if pushAllowed == false {
                    Button("Allow notifications in iPhone Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                }
                Button {
                    Task {
                        busy = true
                        do { try await API.shared.call("testPush"); toast = .done("A test notification is on its way.") }
                        catch { toast = .error(error) }
                        busy = false
                    }
                } label: { HStack { Text("Send a test notification"); if busy { Spacer(); ProgressView() } } }
            } header: {
                Text("This iPhone")
            } footer: {
                Text("Ticket updates, SLA warnings and return reminders.")
            }
            Section("Email") {
                toggle("Ticket status changes", key: "status")
                toggle("Replies and notes", key: "notes")
                toggle("Daily reminder digest", key: "digest")
            }
        }
        .navigationTitle("Settings")
        .toastAlert($toast)
        .task {
            let s = await UNUserNotificationCenter.current().notificationSettings()
            pushAllowed = s.authorizationStatus == .authorized || s.authorizationStatus == .provisional
        }
    }

    private func toggle(_ title: String, key: String) -> some View {
        Toggle(title, isOn: Binding(
            get: { session.preferences[key].isNull || session.preferences[key].bool },
            set: { value in
                Task {
                    do { try await session.updatePreferences(.object([key: .bool(value)])) }
                    catch { toast = .error(error) }
                }
            }))
    }
}
