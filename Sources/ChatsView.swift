import SwiftUI

struct ChatsView: View {
    @EnvironmentObject var st: Store
    @Environment(\.barInset) private var barInset
    @State private var q = ""
    @State private var folder = 0
    @State private var open: J? = nil
    @State private var pushed = false
    @State private var remote: J = [:]
    @State private var sheet: NewKind? = nil
    @State private var confirm: (String, String)? = nil
    @State private var didHide = false
    @State private var storiesOpen = false
    @ObservedObject private var px = ProxyCfg.shared
    @State private var newStory = false

    private var customFolders: [J] { st.folders.filter { $0.s("id").hasPrefix("f_") && !$0.b("hidden") } }

    private var list: [Box] {
        var l = st.chats
        if folder == -1 { l = l.filter { $0.b("archived") }
        } else if folder == 0 { l = l.filter { !$0.b("archived") }
        } else if folder - 1 < customFolders.count { let f = customFolders[folder - 1]; l = l.filter { folderMatches(f, $0) } }
        if !q.isEmpty { l = l.filter { $0.s("title").localizedCaseInsensitiveContains(q) } }
        return l.map(Box.init)
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottomTrailing) {
                FxOverlay().frame(height: 230).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                VStack(spacing: 0) {
                    if st.chats.isEmpty && !Store.demo {
                        chatsHeader
                        Spacer(); ProgressView(); Spacer()
                    } else {
                        GeometryReader { geo in
                            ScrollViewReader { proxy in
                                ScrollView {
                                    VStack(spacing: 0) {
                                        // stories and the search field sit above the list: hidden by default, a pull down shows them (like Telegram)
                                        if q.isEmpty && storiesOpen { StoriesBar().transition(.move(edge: .top).combined(with: .opacity)) }
                                        searchField
                                        Color.clear.frame(height: 1).id("chatsTop")
                                        folderBar
                                        LazyVStack(spacing: 0) {
                                            ForEach(list) { c in
                                                Button { openChat(c.j) } label: { ChatRow(c: c.j, meId: st.me.s("id")) }.buttonStyle(.plain)
                                                    .contextMenu { chatMenu(c.j) }
                                            }
                                            if q.count >= 2 { remoteResults }
                                            if list.isEmpty && q.isEmpty { Text("Здесь пусто").foregroundColor(Pal.onVariant).padding(.top, 60) }
                                        }
                                        Color.clear.frame(height: barInset + 20)
                                    }
                                    .frame(minHeight: geo.size.height + 170, alignment: .top)
                                    .background(PullObserver { y in
                                        if y > 40 && !storiesOpen && q.isEmpty { withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { storiesOpen = true } }
                                        else if y < -30 && storiesOpen { withAnimation(.easeOut(duration: 0.25)) { storiesOpen = false } }
                                    })
                                }
                                .safeAreaInset(edge: .top, spacing: 0) { chatsHeader }
                                .refreshable { await st.refresh(); await st.loadStories() }
                                .onAppear { hideTop(proxy) }
                                .onChange(of: st.chats.count) { _ in if !didHide { hideTop(proxy) } }
                                .onChange(of: folder) { _ in withAnimation { proxy.scrollTo("chatsTop", anchor: .top) } }
                            }
                        }
                    }
                }

            }
            .background(PageBackground())
            .navigationDestination(isPresented: $pushed) { if let c = open { ChatView(chat: c) } }
            .toolbar(.hidden, for: .navigationBar)
            .fullScreenCover(item: $sheet) { k in NewChatSheet(kind: k) { id in goTo(id) } }
            .fullScreenCover(isPresented: $newStory) { NewStorySheet().environmentObject(st) }
            .onChange(of: q) { v in search(v) }
            .onChange(of: st.openChatId) { _ in pickup() }
            .onAppear { pickup() }
            .confirmationDialog(confirm?.0 == "delete" ? "Удалить чат?" : "Очистить историю?", isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }), titleVisibility: .visible) {
                Button(confirm?.0 == "delete" ? "Удалить" : "Очистить", role: .destructive) { if let c = confirm { act(c.1, c.0) } }
            }
        }
    }

    private var chatsHeader: some View {
        let me = st.me.s("id")
        let others = groupStories(st.stories, me: me).filter { $0.id != me }
        let mine = groupStories(st.stories, me: me).filter { $0.id == me }
        let pool = Array((others.filter { !$0.allViewed } + others.filter { $0.allViewed } + mine).prefix(3))
        let status: String? = (px.active && (px.state == "connecting" || st.offline)) ? "Подключение прокси…" : st.offline ? "Соединение…" : st.refreshing ? "Обновление…" : nil
        return HStack(spacing: 10) {
            LogoView(size: 50).padding(.leading, 2)
            if storiesOpen || status != nil || pool.isEmpty { Text(status ?? "hitchat").font(.system(size: 20, weight: .bold)).foregroundColor(Pal.onSurface).lineLimit(1).minimumScaleFactor(0.7) }
            Spacer(minLength: 4)
            if status != nil {
                ProgressView().padding(.horizontal, 6)
            } else if !storiesOpen && !pool.isEmpty {
                Button { withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { storiesOpen = true } } label: {
                    ZStack(alignment: .leading) {
                        ForEach(Array(pool.enumerated()).reversed(), id: \.element.id) { i, g in
                            AvatarView(url: g.author.s("avatar"), initials: initialsOf(g.author.s("name")), color: g.author.s("color"), size: 38).padding(2.5)
                                .background(Pal.pageBg, in: Circle())
                                .overlay(SegmentedRing(viewed: g.stories.map { $0.b("viewed") }, lineWidth: 2.5))
                                .offset(x: CGFloat(i) * 24)
                        }
                    }.frame(width: 43 + CGFloat(max(0, pool.count - 1)) * 24, height: 43, alignment: .leading)
                }.buttonStyle(.plain)
            }
            Button { newStory = true } label: {
                ZStack {
                    Circle().strokeBorder(Pal.onSurface, style: StrokeStyle(lineWidth: 2, dash: [4.5, 4])).frame(width: 30, height: 30)
                    Image(systemName: "plus").font(.system(size: 15, weight: .bold)).foregroundColor(Pal.onSurface)
                }.frame(width: 54, height: 54).background(Pal.surface, in: Circle()).shadow(color: .black.opacity(0.10), radius: 8, y: 2)
            }.buttonStyle(.plain)
            Menu {
                Button { sheet = .priv } label: { Label("Новый чат", systemImage: "square.and.pencil") }
                Button { sheet = .group } label: { Label("Новая группа", systemImage: "person.3.fill") }
                Button { sheet = .channel } label: { Label("Новый канал", systemImage: "megaphone.fill") }
                Divider()
                Button { folder = folder == -1 ? 0 : -1 } label: { Label(folder == -1 ? "Все чаты" : "Архив", systemImage: "archivebox") }
            } label: {
                Image(systemName: "square.and.pencil").font(.system(size: 22, weight: .semibold)).foregroundColor(Pal.onPrimary).frame(width: 54, height: 54).background(Pal.primary, in: Circle())
                    .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
            }.accessibilityIdentifier("fab")
        }.padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 10)
        .background(alignment: .top) {
            Rectangle().fill(.thinMaterial)
                .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.72), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                .ignoresSafeArea(edges: .top)
        }
    }

    private var searchField: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass").font(.system(size: 19, weight: .medium)).foregroundColor(Pal.onSurface)
            TextField("Поиск людей, чатов и сообщений", text: $q).font(.system(size: 17)).accessibilityIdentifier("search")
            if !q.isEmpty { Button { q = "" } label: { Image(systemName: "xmark.circle.fill").foregroundColor(Pal.onVariant) } }
        }
        .padding(.horizontal, 18).frame(height: 54).glass(Capsule())
        .padding(.horizontal, 16).padding(.bottom, 8)
    }

    private func hideTop(_ proxy: ScrollViewProxy) { didHide = true }

    @ViewBuilder private var folderBar: some View {
        if !customFolders.isEmpty && folder != -1 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip(0, "Все")
                    ForEach(Array(customFolders.enumerated()), id: \.offset) { i, f in
                        let n = st.chats.filter { folderMatches(f, $0) && $0.i("unread") > 0 }.count
                        chip(i + 1, (f.s("emoji").isEmpty ? "" : f.s("emoji") + " ") + f.s("name") + (n > 0 ? " · \(n)" : ""))
                    }
                }.padding(.horizontal, 16)
            }.padding(.bottom, 6)
        } else if folder == -1 {
            Text("Архив").font(.system(size: 15, weight: .semibold)).foregroundColor(Pal.onVariant).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.bottom, 4)
        }
    }

    private func chip(_ i: Int, _ title: String) -> some View {
        Button { folder = i } label: {
            Text(title).font(.system(size: 15, weight: .semibold)).foregroundColor(folder == i ? Pal.onPrimaryContainer : Pal.onVariant)
                .padding(.horizontal, 16).frame(height: 36).background(folder == i ? Pal.primaryContainer : Color.clear).clipShape(Capsule())
        }.buttonStyle(.plain)
    }

    @ViewBuilder private var remoteResults: some View {
        let users = remote.a("users"), msgs = remote.a("messages"), chans = remote.a("channels")
        if !users.isEmpty {
            SectionLabel("Люди")
            ForEach(users.map(Box.init)) { u in
                Button { startWith(u.id) } label: {
                    HStack(spacing: 14) {
                        AvatarView(url: u.j.s("avatar"), initials: initialsOf(u.j.s("name")), color: u.j.s("color"), size: 48)
                        VStack(alignment: .leading) {
                            MarkedName(u: u.j, size: 17).font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onSurface)
                            if !u.j.s("username").isEmpty { Text("@" + u.j.s("username")).font(.system(size: 14)).foregroundColor(Pal.onVariant) }
                        }
                        Spacer()
                    }.padding(.horizontal, 16).padding(.vertical, 6)
                }.buttonStyle(.plain)
            }
        }
        if !chans.isEmpty {
            SectionLabel("Каналы")
            ForEach(chans.map(Box.init)) { ch in
                Button { peek(ch.id) } label: {
                    HStack(spacing: 14) {
                        AvatarView(url: ch.j.s("avatar"), initials: initialsOf(ch.j.s("title")), color: ch.j.s("color"), size: 48)
                        VStack(alignment: .leading) {
                            Text(ch.j.s("title")).font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onSurface).lineLimit(1)
                            if ch.j.i("memberCount") > 0 { Text("\(ch.j.i("memberCount")) подписчиков").font(.system(size: 14)).foregroundColor(Pal.onVariant) }
                        }
                        Spacer()
                    }.padding(.horizontal, 16).padding(.vertical, 6)
                }.buttonStyle(.plain)
            }
        }
        if !msgs.isEmpty {
            SectionLabel("Сообщения")
            ForEach(Array(msgs.enumerated()), id: \.offset) { _, m in
                Button { goTo(m.s("chatId")) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(m.s("chatTitle")).font(.system(size: 15, weight: .semibold)).foregroundColor(Pal.onSurface)
                        Text(plainCE(m.s("text"))).font(.system(size: 15)).foregroundColor(Pal.onVariant).lineLimit(2)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 6)
                }.buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder private func chatMenu(_ c: J) -> some View {
        let id = c.s("id"), t = c.s("type")
        Button { act(id, "pin") } label: { Label(c.b("pinned") ? "Открепить" : "Закрепить", systemImage: "pin") }
        Button { act(id, "mute") } label: { Label(c.b("muted") ? "Включить звук" : "Без звука", systemImage: c.b("muted") ? "bell" : "bell.slash") }
        Button { act(id, "archive") } label: { Label(c.b("archived") ? "Из архива" : "В архив", systemImage: "archivebox") }
        Button { confirm = ("clear", id) } label: { Label("Очистить историю", systemImage: "eraser") }
        if t == "group" || t == "channel" { Button(role: .destructive) { act(id, "leave") } label: { Label("Покинуть", systemImage: "rectangle.portrait.and.arrow.right") } }
        else { Button(role: .destructive) { confirm = ("delete", id) } label: { Label("Удалить чат", systemImage: "trash") } }
    }

    private func openChat(_ c: J) { open = c; pushed = true }
    private func pickup() { if let id = st.openChatId { st.openChatId = nil; goTo(id) } }

    private func goTo(_ id: String) {
        Task {
            await st.refresh()
            if let c = st.chats.first(where: { $0.s("id") == id }) { q = ""; openChat(c) }
        }
    }

    private func peek(_ id: String) {
        Task {
            if let c = st.chats.first(where: { $0.s("id") == id }) { q = ""; openChat(c); return }
            if let c = try? await st.peekChannel(id) { q = ""; openChat(c) }
        }
    }

    private func startWith(_ userId: String) {
        Task {
            if let d = try? await API.post("/api/chats", ["userId": userId]), let c = d.o("chat") ?? (d["id"] != nil ? d : nil) { goTo(c.s("id")) }
        }
    }

    private func act(_ id: String, _ action: String) {
        Task { _ = try? await API.patch("/api/chats/\(id)", ["action": action]); await st.refresh() }
    }

    private func search(_ v: String) {
        guard v.count >= 2 else { remote = [:]; return }
        Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard v == q else { return }
            if let d = try? await API.get("/api/search?q=\(API.enc(v))") { remote = d }
        }
    }
}

enum NewKind: String, Identifiable { case priv, group, channel; var id: String { rawValue } }

struct NewChatSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var st: Store
    let kind: NewKind
    var done: (String) -> Void
    @State private var title = ""
    @State private var q = ""
    @State private var found: [J] = []
    @State private var picked: Set<String> = []
    @State private var busy = false
    @State private var error = ""

    var body: some View {
        AppPage(title: kind == .priv ? "Новый чат" : kind == .group ? "Новая группа" : "Новый канал",
                action: kind == .priv ? nil : (busy ? "…" : "Создать"),
                actionDisabled: busy || title.trimmingCharacters(in: .whitespaces).isEmpty,
                onAction: { create() }) {
            if kind != .priv {
                SectionCard { TextField(kind == .group ? "Название группы" : "Название канала", text: $title).font(.system(size: 17)).padding(16) }
            }
            SectionCard {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundColor(Pal.onVariant)
                    TextField("Найти человека", text: $q).onChange(of: q) { v in find(v) }
                }.padding(16)
            }
            SectionCard {
                ForEach((q.count >= 2 ? found : st.contacts).map(Box.init)) { u in
                    Button { tap(u.id) } label: {
                        HStack(spacing: 12) {
                            AvatarView(url: u.j.s("avatar"), initials: initialsOf(u.j.s("name")), color: u.j.s("color"), size: 44)
                            VStack(alignment: .leading) {
                                MarkedName(u: u.j, size: 17).font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onSurface)
                                if !u.j.s("username").isEmpty { Text("@" + u.j.s("username")).font(.system(size: 14)).foregroundColor(Pal.onVariant) }
                            }
                            Spacer()
                            if kind != .priv { Image(systemName: picked.contains(u.id) ? "checkmark.circle.fill" : "circle").foregroundColor(Pal.primary) }
                        }.padding(.horizontal, 16).padding(.vertical, 8).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
            if !error.isEmpty { Text(error).foregroundColor(Pal.error).padding(8) }
        }
    }

    private func find(_ v: String) {
        guard v.count >= 2 else { found = []; return }
        Task {
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard v == q else { return }
            if let d = try? await API.get("/api/users?search=\(API.enc(v))") { found = d.a("users") }
        }
    }

    private func tap(_ id: String) {
        if kind == .priv {
            busy = true
            Task {
                do {
                    let d = try await API.post("/api/chats", ["userId": id])
                    let cid = d.o("chat")?.s("id") ?? d.s("id")
                    dismiss(); done(cid)
                } catch { self.error = error.localizedDescription }
                busy = false
            }
        } else {
            if picked.contains(id) { picked.remove(id) } else { picked.insert(id) }
        }
    }

    private func create() {
        busy = true; error = ""
        Task {
            do {
                let d = try await API.post("/api/chats", ["type": kind == .group ? "group" : "channel", "title": title.trimmingCharacters(in: .whitespaces), "memberIds": Array(picked)])
                let cid = d.o("chat")?.s("id") ?? d.s("id")
                dismiss(); done(cid)
            } catch { self.error = error.localizedDescription }
            busy = false
        }
    }
}

struct ChatRow: View {
    let c: J
    let meId: String
    var body: some View {
        HStack(spacing: 14) {
            ChatAvatar(c: c, size: 56)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    (peerUser(c, me: meId).map { MarkedName(u: $0, size: 18, name: c.s("title")) } ?? MarkedName(c.s("title"), size: 18)).font(.system(size: 18, weight: .semibold)).foregroundColor(Pal.onSurface).lineLimit(1)
                    if c.b("pinned") { Image(systemName: "pin.fill").font(.system(size: 12)).foregroundColor(Pal.onVariant) }
                    if c.b("muted") { Image(systemName: "bell.slash.fill").font(.system(size: 12)).foregroundColor(Pal.onVariant) }
                    if let n = c.o("streak")?.i("count"), n > 0 {
                        HStack(spacing: 1) { Image(systemName: "flame.fill").font(.system(size: 12)); Text("\(n)").font(.system(size: 13, weight: .bold)) }
                            .foregroundColor(Color(hex: "F97316").opacity(c.o("streak")?.b("doneToday") == true ? 1 : 0.5))
                    }
                    Spacer()
                    Text(clock(c.o("lastMessage")?.s("createdAt") ?? c.s("createdAt"))).font(.system(size: 14)).foregroundColor(Pal.onVariant)
                }
                HStack {
                    Text(preview).font(.system(size: 16)).foregroundColor(Pal.onVariant).lineLimit(1)
                    Spacer()
                    if c.i("unread") > 0 {
                        Text("\(c.i("unread"))").font(.system(size: 13, weight: .bold)).foregroundColor(Pal.onPrimary)
                            .padding(.horizontal, 8).frame(minWidth: 24, minHeight: 24)
                            .background(c.b("muted") ? Pal.onVariant : Pal.primary).clipShape(Capsule())
                    }
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(c.b("pinned") ? Pal.primary.opacity(0.07) : Color.clear)
        .contentShape(Rectangle())
    }
    private var preview: String {
        guard let m = c.o("lastMessage") else { return "Нет сообщений" }
        let t = m.s("text")
        if !t.isEmpty { return plainCE(t) }
        if m["sticker"] is J { return "Стикер" }
        if m["poll"] is J { return "Опрос" }
        if m["geo"] is J { return "Геопозиция" }
        if m["list"] is J { return "Список" }
        if let a = m["attachment"] as? J {
            let ty = a.s("type")
            return ty.hasPrefix("image") ? "Фото" : ty.hasPrefix("video") ? "Видео" : ty.hasPrefix("audio") ? "Голосовое" : "Файл"
        }
        return "Сообщение"
    }
}

/// Call history line like on Android: direction, missed / rejected / cancelled / duration.
private func callSummary(_ c: J, meId: String) -> (text: String, bad: Bool, outgoing: Bool) {
    let f1 = ISO8601DateFormatter(); f1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let f2 = ISO8601DateFormatter()
    func ms(_ s: String) -> Double? { (f1.date(from: s) ?? f2.date(from: s))?.timeIntervalSince1970 }
    let out = c.s("caller") == meId
    let kind = c.s("mode") == "video" ? "видеозвонок" : "аудиозвонок"
    let status = c.s("status")
    var secs = 0
    if let a = ms(c.s("answeredAt")), let e = ms(c.s("endedAt")), e > a { secs = Int(e - a) }
    if (status == "missed" || status == "cancelled") && !out { return ("Пропущенный " + kind, true, out) }
    if status == "rejected" { return (out ? "Отклонённый " + kind : "Вы отклонили " + kind, true, out) }
    if status == "cancelled" { return ("Отменённый " + kind, true, out) }
    if status == "missed" { return ("Нет ответа · " + kind, true, out) }
    if status == "active" || status == "ringing" { return ("Идёт " + kind, false, out) }
    if secs > 0 { return ((out ? "Исходящий " : "Входящий ") + kind + String(format: " · %d:%02d", secs / 60, secs % 60), false, out) }
    return ((out ? "Исходящий " : "Входящий ") + kind, false, out)
}

struct CallsView: View {
    @EnvironmentObject var st: Store
    @Environment(\.barInset) private var barInset
    @State private var calls: [J] = []
    @State private var loaded = false
    private var callsHeader: some View { TabTitle(title: "Звонки") { EmptyView() } }
    var body: some View {
        VStack(spacing: 0) {
            if loaded && calls.isEmpty {
                callsHeader
                Spacer()
                Text("Звонков пока нет").font(.system(size: 20, weight: .semibold)).foregroundColor(Pal.onSurface)
                Text("История звонков появится здесь").foregroundColor(Pal.onVariant).padding(.top, 4)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(calls.map(Box.init)) { c in
                            Button { if !c.j.s("chatId").isEmpty { CallManager.shared.start(chatId: c.j.s("chatId"), video: c.j.s("mode") == "video") } } label: { HStack(spacing: 14) {
                                Image(systemName: c.j.s("mode") == "video" ? "video.fill" : "phone.fill").foregroundColor(Pal.onPrimaryContainer)
                                    .frame(width: 48, height: 48).background(Pal.primaryContainer).clipShape(Circle())
                                let sm = callSummary(c.j, meId: st.me.s("id"))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(c.j.s("title").isEmpty ? (c.j.o("peer")?.s("name") ?? "Звонок") : c.j.s("title")).font(.system(size: 17, weight: .semibold)).foregroundColor(sm.bad && !sm.outgoing ? Pal.error : Pal.onSurface)
                                    HStack(spacing: 4) {
                                        Image(systemName: sm.bad ? "phone.arrow.down.left" : (sm.outgoing ? "phone.arrow.up.right" : "phone.arrow.down.left")).font(.system(size: 12, weight: .bold)).foregroundColor(sm.bad ? Pal.error : Color(hex: "2FB36B"))
                                        Text(sm.text + " · " + ago(c.j.s("startedAt").isEmpty ? c.j.s("createdAt") : c.j.s("startedAt"))).font(.system(size: 14)).foregroundColor(Pal.onVariant).lineLimit(1)
                                    }
                                }
                                Spacer()
                                Image(systemName: c.j.s("mode") == "video" ? "video" : "phone").foregroundColor(Pal.primary)
                            }.padding(.horizontal, 16).padding(.vertical, 8) }.buttonStyle(.plain)
                        }
                    }
                }
                .safeAreaInset(edge: .top, spacing: 0) { callsHeader }
            }
        }
        .background(PageBackground())
        .task { if Store.demo { loaded = true; return }; if let d = try? await API.get("/api/calls/mine") { calls = d.a("calls") }; loaded = true }
    }
}

/// Reports how far the enclosing scroll view is pulled down (positive) or scrolled up (negative).
struct PullObserver: UIViewRepresentable {
    var onChange: (CGFloat) -> Void
    func makeUIView(context: Context) -> Probe { let v = Probe(); v.cb = onChange; return v }
    func updateUIView(_ v: Probe, context: Context) { v.cb = onChange }
    final class Probe: UIView {
        var cb: ((CGFloat) -> Void)?
        private var obs: NSKeyValueObservation?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            var s: UIView? = superview
            while let x = s, !(x is UIScrollView) { s = x.superview }
            guard let sv = s as? UIScrollView else { return }
            obs = sv.observe(\.contentOffset, options: [.new]) { [weak self] sv, _ in
                let y = -(sv.contentOffset.y + sv.adjustedContentInset.top)
                DispatchQueue.main.async { self?.cb?(y) }
            }
        }
    }
}
