import SwiftUI
import GoogleSignIn

@main
struct ServiceDeskApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var session = AppSession()
    @StateObject private var router = Router.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(session)
                .environmentObject(router)
                .tint(Brand.mint)
                .preferredColorScheme(.dark)
                .onOpenURL { url in
                    if GIDSignIn.sharedInstance.handle(url) { return }
                    // Our own label links: …?asset=AST-… or …?ticket=…
                    let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                    if let a = items.first(where: { $0.name == "asset" })?.value { router.openAsset(a) }
                    else if let t = items.first(where: { $0.name == "ticket" })?.value { router.openTicket(t) }
                }
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var session: AppSession

    var body: some View {
        ZStack {
            switch session.phase {
            case .starting, .loading:
                ZStack {
                    Brand.navy.ignoresSafeArea()
                    VStack(spacing: 24) {
                        Image("Logo").resizable().scaledToFit().frame(width: 120)
                        ProgressView()
                    }
                }
            case .signedOut:
                SignInView()
            case .failed(let message):
                ZStack {
                    Brand.navy.ignoresSafeArea()
                    ContentUnavailableView {
                        Label("Service desk unavailable", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(message)
                    } actions: {
                        Button("Try again") { Task { await session.loadBoot() } }.buttonStyle(.borderedProminent)
                        Button("Sign out", role: .destructive) { session.signOut() }
                    }
                }
            case .ready:
                MainTabs()
            }
        }
        .task { await session.start() }
    }
}

struct SignInView: View {
    @EnvironmentObject private var session: AppSession
    @State private var busy = false

    var body: some View {
        ZStack {
            Brand.navy.ignoresSafeArea()
            VStack(spacing: 28) {
                Spacer()
                Image("Logo").resizable().scaledToFit().frame(width: 150)
                VStack(spacing: 8) {
                    Text("STUDIO ULSTER").font(.subheadline.weight(.bold)).tracking(3)
                    Text("Service Desk").font(.largeTitle.weight(.semibold))
                    Text("Log and track IT tickets, and check equipment in and out.")
                        .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                Spacer()
                if let error = session.signInError {
                    Text(error).font(.callout).foregroundStyle(Brand.danger).multilineTextAlignment(.center)
                }
                Button {
                    busy = true
                    Task { await session.signIn(); busy = false }
                } label: {
                    HStack {
                        if busy { ProgressView().tint(.black) }
                        Text("Sign in with Google").fontWeight(.semibold)
                    }
                    .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.borderedProminent)
                .foregroundStyle(.black)
                .disabled(busy)
                Text("Use your @studioulster.com account.").font(.footnote).foregroundStyle(.secondary)
            }
            .padding(28)
        }
    }
}

struct MainTabs: View {
    @EnvironmentObject private var session: AppSession
    @EnvironmentObject private var router: Router

    var body: some View {
        TabView(selection: $router.tab) {
            HomeView().tag(Router.Tab.home)
                .tabItem { Label("Home", systemImage: "house") }
            TicketsView().tag(Router.Tab.tickets)
                .tabItem { Label("Tickets", systemImage: "ticket") }
            ScanView().tag(Router.Tab.scan)
                .tabItem { Label("Scan", systemImage: "barcode.viewfinder") }
            LoansView().tag(Router.Tab.loans)
                .tabItem { Label("On loan", systemImage: "shippingbox") }
            MoreView().tag(Router.Tab.more)
                .tabItem { Label("More", systemImage: "ellipsis.circle") }
                .badge(session.unreadNotices)
        }
        .sheet(item: Binding(get: { router.sheetTicket.map(SheetID.init) }, set: { router.sheetTicket = $0?.id })) { item in
            NavigationStack {
                TicketDetailView(ticketID: item.id)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { router.sheetTicket = nil } } }
            }
            .environmentObject(session)
        }
        .sheet(item: Binding(get: { router.sheetAsset.map(SheetID.init) }, set: { router.sheetAsset = $0?.id })) { item in
            NavigationStack {
                AssetView(assetID: item.id)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { router.sheetAsset = nil } } }
            }
            .environmentObject(session)
        }
    }
}

struct SheetID: Identifiable {
    let id: String
}
