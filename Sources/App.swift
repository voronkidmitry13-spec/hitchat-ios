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
    /// channels found through search and opened without joining (read-only preview)
    @Published var peeked: [String: J] = [:]
    @Published var peekMsgs: [String: [J]] = [:]
    @Published var offline = false
    @Published var tab = 0
    @Published var openChatId: String? = nil   // set to open a chat from anywhere (the chats list picks it up)
    @Published var stories: [J] = []
    @Published var folders: [J] = []
    @Published var refreshing = false   // a slow refresh is running: the title says "Обновление…"
    @Published var depth = 0   // number of pushed screens: the bottom bar hides while it is above zero
    static let demo = ProcessInfo.processInfo.arguments.contains("-demo")
    private var poll: Task<Void, Never>?

    func boot() async {
        if Store.demo { Demo.load(self); return }
        loadCache()   // opens at once from the saved copy, no loading screen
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

    private var cacheURL: URL? { FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?.appendingPathComponent("state-cache.json") }
    private var lastSave = Date.distantPast
    private func loadCache() {
        guard loggedIn == nil, let u = cacheURL, let data = try? Data(contentsOf: u), let d = (try? JSONSerialization.jsonObject(with: data)) as? J,
              let m = d.o("currentUser"), !m.isEmpty else { return }
        me = m; chats = d.a("chats"); contacts = d.a("contacts"); folders = d.a("folders")
        loggedIn = true; refreshing = true
    }
    private func saveCache(_ d: J) {
        guard Date().timeIntervalSince(lastSave) > 20, let u = cacheURL else { return }
        lastSave = Date()
        var slim: J = [:]
        for k in ["currentUser", "chats", "contacts", "folders"] { slim[k] = d[k] }
        if let data = try? JSONSerialization.data(withJSONObject: slim) { try? data.write(to: u, options: .atomic) }
    }

    func refresh() async {
        if Store.demo { return }
        let slow = Task { try? await Task.sleep(nanoseconds: 600_000_000); if !Task.isCancelled { refreshing = true } }
        defer { slow.cancel(); refreshing = false }
        do {
            let d = try await API.get("/api/state")
            // compare with what we show on a background thread and assign only what really changed:
            // every assignment redraws every screen that watches the store
            let oMe = me, oChats = chats, oContacts = contacts, oFolders = folders, oMessages = messages
            let diff = await Task.detached(priority: .userInitiated) { () -> (J?, [J]?, [J]?, [J]?, [String: [J]]?) in
                func same(_ a: Any?, _ b: Any?) -> Bool { (a as? NSObject)?.isEqual(b) ?? false }
                let nm = d.o("currentUser") ?? [:]
                let nc = d.a("chats"), nk = d.a("contacts"), nf = d.a("folders")
                let msg = d["messages"] as? [String: [J]]
                return (same(nm as NSDictionary, oMe as NSDictionary) ? nil : nm,
                        same(nc as NSArray, oChats as NSArray) ? nil : nc,
                        same(nk as NSArray, oContacts as NSArray) ? nil : nk,
                        same(nf as NSArray, oFolders as NSArray) ? nil : nf,
                        (msg != nil && !same(msg! as NSDictionary, oMessages as NSDictionary)) ? msg : nil)
            }.value
            if let v = diff.0 { me = v }
            if let v = diff.1 { chats = v }
            if let v = diff.2 { contacts = v }
            if let v = diff.3 { folders = v }
            if let v = diff.4 { messages = v }
            loggedIn = true; offline = false
            if ProxyCfg.shared.active { ProxyCfg.shared.state = "ok" }
            saveCache(d)
            Task { await Plugins.shared.load() }
        } catch let e as API.Err where e.status == 401 {
            loggedIn = false
        } catch {
            offline = true
            if ProxyCfg.shared.active { ProxyCfg.shared.state = "fail" }
            if loggedIn == nil { loggedIn = false }
        }
    }

    func peekChannel(_ id: String) async throws -> J {
        let d = try await API.get("/api/channels/" + id)
        guard let c = d.o("chat") else { throw API.Err(msg: "Канал не найден") }
        peeked[id] = c; peekMsgs[id] = d.a("messages")
        return c
    }

    func joinChannel(_ id: String) async throws {
        _ = try await API.post("/api/channels/\(id)/join", [:])
        await refresh()
        peeked[id] = nil; peekMsgs[id] = nil
    }

    func loadStories() async {
        if Store.demo { return }
        if let d = try? await API.get("/api/stories") { stories = d.a("stories") }
    }

    func logout() async {
        _ = try? await API.post("/api/auth/logout")
        ThemeStore.shared.reset()
        if let u = cacheURL { try? FileManager.default.removeItem(at: u) }
        stop()
        loggedIn = false
        Plugins.shared.reset()
        me = [:]; chats = []; messages = [:]; contacts = []
    }

    var hasUnread: Bool { chats.contains { $0.i("unread") > 0 && !$0.b("muted") } }
}

struct RootView: View {
    @EnvironmentObject var st: Store
    @AppStorage("pref.accent") private var accent = -1.0
    @AppStorage("pref.lang") private var lang = "system"
    @State private var signing = false
    @State private var welcomed = false
    var body: some View {
        Group {
            switch st.loggedIn {
            case .none:
                Pal.surface.ignoresSafeArea()
            case .some(false):
                if welcomed { LoginView().transition(.opacity) } else { WelcomeScreen { withAnimation(.easeInOut(duration: 0.35)) { welcomed = true } }.transition(.opacity) }
            case .some(true):
                if (st.me.b("needsUsername") || st.me.s("username").isEmpty) && !st.me.isEmpty || signing {
                    SignupFlow { signing = false }.onAppear { signing = true }
                } else {
                    MainShell().id(accent)
                }
            }
        }
        .environment(\.locale, lang == "system" ? Locale.autoupdatingCurrent : Locale(identifier: lang))
    }
}

struct MainShell: View {
    @EnvironmentObject var st: Store
    @EnvironmentObject var player: TrackPlayer
    @State private var fullPlayer = false
    @ObservedObject private var call = CallManager.shared
    private var tab: Int { st.tab }
    @State private var seen: Set<Int> = [0]

    @ViewBuilder private func tabView(_ i: Int) -> some View {
        switch i {
        case 0: ChatsView()
        case 1: FriendsView()
        case 2: WallView()
        case 3: CallsView()
        case 4: SettingsView()
        default: ProfilePage()
        }
    }

    var body: some View {
        ZStack {
            ForEach(0..<6, id: \.self) { i in
                if seen.contains(i) || i == tab {
                    tabView(i).opacity(i == tab ? 1 : 0).scaleEffect(i == tab ? 1 : 0.985).animation(.easeInOut(duration: 0.2), value: tab).allowsHitTesting(i == tab).zIndex(i == tab ? 1 : 0)
                }
            }
        }
        .onChange(of: st.tab) { t in seen.insert(t) }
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
