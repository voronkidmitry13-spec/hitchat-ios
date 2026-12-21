import SwiftUI

@main
struct HitchatApp: App {
    @StateObject private var store = Store()
    @StateObject private var player = TrackPlayer()
    @Environment(\.scenePhase) private var phase
    @AppStorage(Pref.theme) private var theme = "system"

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(player)
                .tint(Pal.primary)
                .preferredColorScheme(theme == "dark" ? .dark : theme == "light" ? .light : nil)
                .task { await store.boot() }
                .onChange(of: phase) { p in
                    if p == .active { store.start() } else { store.stop() }
                }
        }
    }
}

@MainActor
final class Store: ObservableObject {
    @Published var loggedIn: Bool? = nil
    @Published var me: J = [:]
    @Published var chats: [J] = []
    @Published var contacts: [J] = []
    @Published var messages: [String: [J]] = [:]
    @Published var offline = false
    private var poll: Task<Void, Never>?

    func boot() async {
        await refresh()
        if loggedIn == true { start() }
    }

    func start() {
        poll?.cancel()
        guard loggedIn == true else { return }
        poll = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                await self?.refresh()
            }
        }
    }

    func stop() { poll?.cancel() }

    func refresh() async {
        do {
            let d = try await API.get("/api/state")
            me = d.o("currentUser") ?? [:]
            chats = d.a("chats")
            contacts = d.a("contacts")
            if let m = d["messages"] as? [String: [J]] { messages = m }
            loggedIn = true; offline = false
        } catch let e as API.Err where e.status == 401 {
            loggedIn = false
        } catch {
            offline = true
            if loggedIn == nil { loggedIn = false }
        }
    }

    func logout() async {
        _ = try? await API.post("/api/auth/logout")
        stop()
        loggedIn = false
        me = [:]; chats = []; messages = [:]; contacts = []
    }

    var hasUnread: Bool { chats.contains { $0.i("unread") > 0 && !$0.b("muted") } }
}

struct RootView: View {
    @EnvironmentObject var st: Store
    var body: some View {
        Group {
            switch st.loggedIn {
            case .none:
                ZStack { Pal.surface.ignoresSafeArea(); ProgressView().controlSize(.large) }
            case .some(false):
                LoginView()
            case .some(true):
                MainShell()
            }
        }
    }
}

struct MainShell: View {
    @EnvironmentObject var st: Store
    @EnvironmentObject var player: TrackPlayer
    @State private var tab = 0
    @State private var fullPlayer = false

    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                switch tab {
                case 0: ChatsView()
                case 1: FriendsView()
                case 2: WallView()
                case 3: CallsView()
                case 4: SettingsView()
                default: ProfilePage()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.bottom, player.current != nil ? 142 : 76)

            VStack(spacing: 8) {
                if player.current != nil { MiniPlayer { fullPlayer = true } }
                HomeBar(tab: $tab, unread: st.hasUnread)
            }
        }
        .background(Pal.surface.ignoresSafeArea())
        .sheet(isPresented: $fullPlayer) { FullPlayerView().environmentObject(player) }
    }
}
