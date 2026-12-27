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
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            switch session.phase {
            case .starting, .loading:
                ZStack {
                    Brand.navy.ignoresSafeArea()
                    VStack(spacing: 28) {
                        Image("Logo").resizable().scaledToFit().frame(width: 120).accessibilityHidden(true)
                        ProgressView().controlSize(.large)
                    }
                }
                .environment(\.colorScheme, .dark)
                .accessibilityLabel("Loading the service desk")
            case .signedOut:
                SignInView()
            case .failed(let message):
                ZStack {
                    Brand.navy.ignoresSafeArea()
                    ContentUnavailableView {
                        Label("Service Desk Unavailable", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(message)
                    } actions: {
                        Button("Try Again") { Task { await session.loadBoot() } }
                            .primaryButtonStyle()
                            .controlSize(.large)
                        Button("Sign Out", role: .destructive) { session.signOut() }
                    }
                }
                .environment(\.colorScheme, .dark)
            case .ready:
                MainTabs()
            }
        }
        .task { await session.start() }
        .overlay {
            // Hide ticket and asset details from the app switcher snapshot.
            if scenePhase != .active, case .ready = session.phase {
                ZStack {
                    Brand.navy.ignoresSafeArea()
                    Image("Logo").resizable().scaledToFit().frame(width: 120)
                }
                .accessibilityHidden(true)
            }
        }
    }
}

struct SignInView: View {
    @EnvironmentObject private var session: AppSession
    @State private var busy = false

    var body: some View {
        ZStack {
            Brand.navy.ignoresSafeArea()
            VStack(spacing: 0) {
                Spacer(minLength: 40)
                Image("Logo")
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 140)
                    .accessibilityHidden(true)
                Spacer(minLength: 32)
                VStack(spacing: 10) {
                    Text("Studio Ulster")
                        .font(.subheadline.weight(.semibold))
                        .textCase(.uppercase)
                        .tracking(2.5)
                        .foregroundStyle(.secondary)
                    Text("Service Desk")
                        .font(.largeTitle.bold())
                    Text("Log and track IT tickets, and check equipment in and out.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .accessibilityElement(children: .combine)
                Spacer(minLength: 40)
                VStack(spacing: 14) {
                    if let error = session.signInError {
                        Label(error, systemImage: "exclamationmark.circle.fill")
                            .font(.callout)
                            .foregroundStyle(.red)
                            .multilineTextAlignment(.center)
                    }
                    Button {
                        busy = true
                        Task { await session.signIn(); busy = false }
                    } label: {
                        HStack(spacing: 10) {
                            if busy { ProgressView().tint(Brand.onAccent) }
                            Text(busy ? "Signing In…" : "Sign In with Google").fontWeight(.semibold)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .primaryButtonStyle()
                    .controlSize(.large)
                    .disabled(busy || session.signingOut)
                    Text("Use your @studioulster.com account.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 28)
            .padding(.bottom, 12)
            .frame(maxWidth: 520)
        }
        .environment(\.colorScheme, .dark)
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
        .minimizingTabBar()
        #if SCREENSHOTS
        .task { ScreenshotMode.route(router) }
        #endif
        .sheet(isPresented: $router.sheetNewTicket) {
            NewTicketView { id in router.openTicket(id) }
                .environmentObject(session)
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
