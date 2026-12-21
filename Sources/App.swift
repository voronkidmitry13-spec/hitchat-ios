import SwiftUI

@main
struct HitchatApp: App {
    @StateObject private var store = Store()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .tint(.brand)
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
    @Published var messages: [String: [J]] = [:]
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
            if let m = d["messages"] as? [String: [J]] { messages = m }
            loggedIn = true
        } catch let e as API.Err where e.status == 401 {
            loggedIn = false
        } catch {
            if loggedIn == nil { loggedIn = false }
        }
    }

    func logout() async {
        _ = try? await API.post("/api/auth/logout")
        stop()
        loggedIn = false
        me = [:]; chats = []; messages = [:]
    }
}

struct RootView: View {
    @EnvironmentObject var st: Store
    var body: some View {
        Group {
            switch st.loggedIn {
            case .none:
                ProgressView().controlSize(.large)
            case .some(false):
                LoginView()
            case .some(true):
                MainTabs()
            }
        }
    }
}

struct MainTabs: View {
    var body: some View {
        TabView {
            ChatsView().tabItem { Label("Чаты", systemImage: "bubble.left.and.bubble.right.fill") }
            WallView().tabItem { Label("Стена", systemImage: "newspaper.fill") }
            MiningView().tabItem { Label("Майнинг", systemImage: "hammer.fill") }
            ProfileView().tabItem { Label("Профиль", systemImage: "person.crop.circle.fill") }
        }
    }
}
