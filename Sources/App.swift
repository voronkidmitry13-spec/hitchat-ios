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
    @Published var tab = 0
    @Published var openChatId: String? = nil   // set to open a chat from anywhere (the chats list picks it up)
    @Published var stories: [J] = []
    @Published var folders: [J] = []
    @Published var depth = 0   // number of pushed screens: the bottom bar hides while it is above zero
    static let demo = ProcessInfo.processInfo.arguments.contains("-demo")
    private var poll: Task<Void, Never>?

    func boot() async {
        if Store.demo { Demo.load(self); return }
        await refresh()
        if loggedIn == true { start(); await loadStories() }
    }

    func start() {
        poll?.cancel()
        guard loggedIn == true, !Store.demo else { return }
        poll = Task { [weak self] in
            var n = 0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_500_000_000)
                await self?.refresh()
                n += 1
                if n % 12 == 0 { _ = try? await API.post("/api/presence", ["on": true]); await self?.loadStories() }
            }
        }
    }

    func stop() { poll?.cancel() }

    func refresh() async {
        if Store.demo { return }
        do {
            let d = try await API.get("/api/state")
            // assign only what really changed: every assignment redraws every screen that watches the store
            func same(_ a: Any?, _ b: Any?) -> Bool { (a as? NSObject)?.isEqual(b) ?? false }
            let nm = d.o("currentUser") ?? [:]; if !same(nm as NSDictionary, me as NSDictionary) { me = nm }
            let nc = d.a("chats"); if !same(nc as NSArray, chats as NSArray) { chats = nc }
            let nk = d.a("contacts"); if !same(nk as NSArray, contacts as NSArray) { contacts = nk }
            let nf = d.a("folders"); if !same(nf as NSArray, folders as NSArray) { folders = nf }
            if let m = d["messages"] as? [String: [J]], !same(m as NSDictionary, messages as NSDictionary) { messages = m }
            loggedIn = true; offline = false
        } catch let e as API.Err where e.status == 401 {
            loggedIn = false
        } catch {
            offline = true
            if loggedIn == nil { loggedIn = false }
        }
    }

    func loadStories() async {
        if Store.demo { return }
        if let d = try? await API.get("/api/stories") { stories = d.a("stories") }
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
    @AppStorage("pref.accent") private var accent = -1.0
    var body: some View {
        Group {
            switch st.loggedIn {
            case .none:
                ZStack { Pal.surface.ignoresSafeArea(); ProgressView().controlSize(.large) }
            case .some(false):
                LoginView()
            case .some(true):
                MainShell().id(accent)
            }
        }
    }
}

struct MainShell: View {
    @EnvironmentObject var st: Store
    @EnvironmentObject var player: TrackPlayer
    @State private var fullPlayer = false
    @ObservedObject private var call = CallManager.shared
    private var tab: Int { st.tab }

    var body: some View {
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
        .environment(\.barInset, st.depth == 0 ? (player.current != nil ? 148 : 82) : (player.current != nil ? 70 : 0))
        .overlay(alignment: .bottom) {
            VStack(spacing: 6) {
                if player.current != nil { MiniPlayer { fullPlayer = true } }
                if st.depth == 0 { HomeBar(tab: $st.tab, unread: st.hasUnread) }
            }
        }
        .background(PageBackground())
        .fullScreenCover(isPresented: $fullPlayer) { FullPlayerView().environmentObject(player) }
        .fullScreenCover(isPresented: Binding(get: { call.phase != .idle }, set: { _ in })) { CallView(call: call) }
        .overlay { MiniAppHost() }
        .environment(\.openURL, inAppOpenURL)
        .overlay(alignment: .top) {
            if !call.notice.isEmpty {
                Text(call.notice).font(.system(size: 15, weight: .semibold)).foregroundColor(Pal.onSurface).padding(.horizontal, 18).padding(.vertical, 10).glass(Capsule()).padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task(id: call.notice) { try? await Task.sleep(nanoseconds: 3_000_000_000); call.notice = "" }
            }
        }
        .animation(.easeOut(duration: 0.25), value: call.notice)
        .task {
            if !Store.demo { call.startPolling() }
            else if ProcessInfo.processInfo.arguments.contains("-democall") {
                call.peer = ["id": "u1", "name": "Алиса", "avatar": "", "color": "#C2185B"]
                call.video = true; call.status = "Входящий видеозвонок"; call.phase = .incoming
            }
        }
        .onDisappear { call.stopPolling() }
    }
}
