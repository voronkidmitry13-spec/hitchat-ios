import SwiftUI

/// The profile page, same layout as Android: banner that dissolves into the page, big avatar, name and status,
/// quick tiles, username / about card, tabs (stories, gifts, media, voice, files, links, music).
struct ProfileScreen: View {
    @EnvironmentObject var st: Store
    @EnvironmentObject var player: TrackPlayer
    @Environment(\.dismiss) private var dismiss
    @Environment(\.barInset) private var barInset
    let user: J
    var asTab = false

    @State private var content: J = [:]
    @State private var tracks: [J] = []
    @State private var tab = 0
    @State private var isContact = false
    @State private var sheet: ProfileSheet? = nil
    @State private var storyStart: StoryStart? = nil
    @State private var shown: String? = nil

    private let tabs = ["Истории", "Подарки", "Медиа", "Голосовые", "Файлы", "Ссылки", "Музыка"]
    private var id: String { user.s("id") }
    private var own: Bool { id == st.me.s("id") }
    private var u: J { own ? st.me.merging(user) { a, _ in a } : user }
    private var accent: Color { Color(hex: u.s("color").isEmpty ? "6D4FE0" : u.s("color")) }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                cover
                VStack(spacing: 2) {
                    Text(u.s("name")).font(.system(size: 28, weight: .heavy)).foregroundColor(Pal.onSurface).multilineTextAlignment(.center).padding(.horizontal, 20)
                    Text(own ? "в сети" : (u.b("online") ? "в сети" : "был(а) недавно")).font(.system(size: 15)).foregroundColor(own || u.b("online") ? Color(hex: "2FB36B") : Pal.onVariant)
                }
                tiles.padding(.top, 18)
                infoCard.padding(.top, 12)
                tabBar.padding(.top, 14)
                tabContent.padding(.top, 8)
                Spacer().frame(height: barInset + 30)
            }
        }
        .background(PageBackground())
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $sheet) { s in sheetView(s) }
        .fullScreenCover(item: $storyStart) { v in StoryViewer(groups: myGroups, startGroup: v.group) }
        .fullScreenCover(item: Binding(get: { shown.map { StrBox(id: $0) } }, set: { if $0 == nil { shown = nil } })) { b in ImageViewer(url: b.id) { shown = nil } }
        .task { await load() }
    }

    // MARK: cover
    private var cover: some View {
        ZStack(alignment: .bottom) {
            GeometryReader { geo in
                ZStack {
                    LinearGradient(colors: [accent, accent.opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    if !u.s("banner").isEmpty, let url = API.url(u.s("banner")) {
                        AsyncImage(url: url) { i in i.resizable().scaledToFill() } placeholder: { Color.clear }.frame(width: geo.size.width, height: 200).clipped()
                    }
                }.frame(width: geo.size.width, height: 200).clipped()
                    .overlay(LinearGradient(colors: [.clear, Pal.pageBg], startPoint: .init(x: 0.5, y: 0.35), endPoint: .bottom))
            }.frame(height: 200).frame(maxHeight: .infinity, alignment: .top)

            AvatarView(url: u.s("avatar"), initials: initialsOf(u.s("name")), color: u.s("color"), size: 108)
                .padding(5).background(Pal.pageBg, in: Circle()).shadow(color: .black.opacity(0.2), radius: 8, y: 3)
                .overlay(alignment: .bottomTrailing) { if !own && u.b("online") { Circle().fill(Color(hex: "2FB36B")).frame(width: 20, height: 20).overlay(Circle().stroke(Pal.pageBg, lineWidth: 3)).offset(x: -8, y: -8) } }
        }
        .frame(height: 250)
        .overlay(alignment: .topLeading) {
            if !asTab { glassButton("arrow.left") { dismiss() }.padding(10) }
        }
        .overlay(alignment: .topTrailing) {
            if own { glassButton("pencil") { sheet = .edit }.padding(10) }
        }
    }

    private func glassButton(_ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 17, weight: .semibold)).foregroundColor(.white).frame(width: 42, height: 42).background(.black.opacity(0.35), in: Circle())
        }.buttonStyle(.plain)
    }

    // MARK: tiles
    private var tiles: some View {
        HStack(spacing: 8) {
            if own {
                tile("pencil", "Изменить") { sheet = .edit }
                tile("diamond.fill", "Кошелёк") { sheet = .wallet }
                tile("chart.line.uptrend.xyaxis", "Монеты") { sheet = .coins }
                tile("hammer.fill", "Майнинг") { sheet = .mining }
            } else {
                tile("bubble.left.fill", "Сообщение") { message() }
                tile("phone.fill", "Звонок") { call(video: false) }
                tile("video.fill", "Видео") { call(video: true) }
                tile(isContact ? "person.badge.minus" : "person.badge.plus", isContact ? "Убрать" : "В друзья", tint: isContact ? Pal.error : nil) { toggleContact() }
            }
        }.padding(.horizontal, 17)
    }

    private func tile(_ icon: String, _ label: String, tint: Color? = nil, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 22)).foregroundColor(tint ?? Pal.primary)
                Text(label).font(.system(size: 12, weight: .bold)).foregroundColor(Pal.onVariant).lineLimit(1).minimumScaleFactor(0.8)
            }.frame(maxWidth: .infinity).frame(height: 66).card(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }.buttonStyle(BounceStyle())
    }

    // MARK: info card
    @ViewBuilder private var infoCard: some View {
        if !u.s("username").isEmpty || !u.s("about").isEmpty {
            VStack(spacing: 0) {
                if !u.s("username").isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("@" + u.s("username")).font(.system(size: 17, weight: .heavy)).foregroundColor(Pal.onSurface)
                        Text("Имя пользователя").font(.system(size: 13)).foregroundColor(Pal.onVariant)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
                }
                if !u.s("about").isEmpty {
                    if !u.s("username").isEmpty { Divider().padding(.horizontal, 16) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(u.s("about")).font(.system(size: 16)).foregroundColor(Pal.onSurface)
                        Text("О себе").font(.system(size: 13)).foregroundColor(Pal.onVariant)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
                }
            }.card(RoundedRectangle(cornerRadius: 25, style: .continuous)).padding(.horizontal, 17)
        }
    }

    // MARK: tabs
    private var tabBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(0..<tabs.count, id: \.self) { i in
                    Button { tab = i } label: {
                        Text(tabs[i]).font(.system(size: 15, weight: .semibold)).foregroundColor(tab == i ? Pal.onPrimaryContainer : Pal.onVariant)
                            .padding(.horizontal, 16).frame(height: 36).background(tab == i ? Pal.primaryContainer : Color.clear).clipShape(Capsule())
                    }.buttonStyle(.plain)
                }
            }.padding(.horizontal, 17)
        }
    }

    private var myGroups: [StoryGroup] {
        let l = content.a("stories").map { s -> J in var x = s; x["author"] = u; return x }
        return l.isEmpty ? [] : [StoryGroup(id: id, author: u, stories: l)]
    }

    @ViewBuilder private var tabContent: some View {
        switch tab {
        case 0: grid(content.a("stories"), "Историй пока нет") { s in
            Button { storyStart = StoryStart(group: 0) } label: { StoryBackdrop(s: s).aspectRatio(0.72, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous)) }.buttonStyle(.plain)
        }
        case 1: grid(u.a("gifts"), "Подарков пока нет") { g in giftCell(g) }
        case 2: grid(content.a("media"), "Медиа пока нет") { m in
            Button { shown = m.s("url") } label: {
                AsyncImage(url: API.url(m.s("url"))) { i in i.resizable().scaledToFill() } placeholder: { Pal.containerHigh }
                    .frame(maxWidth: .infinity).aspectRatio(1, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }.buttonStyle(.plain)
        }
        case 3: list(content.a("voice"), "Голосовых нет") { v in AudioBubble(url: v.s("url"), title: "Голосовое · " + ago(v.s("createdAt")), mine: false) }
        case 4: list(content.a("files"), "Файлов нет") { f in fileRow(f) }
        case 5: list(content.a("links"), "Ссылок нет") { l in linkRow(l) }
        default: list(tracks, "Музыки нет") { t in trackRow(t) }
        }
    }

    private func giftCell(_ g: J) -> some View {
        VStack(spacing: 4) {
            Group {
                if !g.s("modelImg").isEmpty, let url = API.url(g.s("modelImg")) { AsyncImage(url: url) { i in i.resizable().scaledToFit() } placeholder: { Color.clear } }
                else { Text(g.s("modelEmoji").isEmpty ? "🎁" : g.s("modelEmoji")).font(.system(size: 40)) }
            }.frame(height: 64)
            Text(g.s("name")).font(.system(size: 12, weight: .semibold)).foregroundColor(Pal.onSurface).lineLimit(1)
        }.frame(maxWidth: .infinity).padding(10).card(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder private func fileRow(_ f: J) -> some View {
        if let url = API.url(f.s("url")) {
            Link(destination: url) {
                HStack { Image(systemName: "doc.fill").foregroundColor(Pal.primary); Text(f.s("name")).foregroundColor(Pal.onSurface).lineLimit(1); Spacer(); Text(sizeText(f.i("size"))).font(.system(size: 13)).foregroundColor(Pal.onVariant) }
            }
        }
    }

    @ViewBuilder private func linkRow(_ l: J) -> some View {
        if let url = URL(string: l.s("url")) {
            Link(destination: url) { HStack { Image(systemName: "link").foregroundColor(Pal.primary); Text(l.s("url")).foregroundColor(Pal.primary).lineLimit(1); Spacer() } }
        }
    }

    private func trackRow(_ t: J) -> some View {
        Button { player.play(t, in: tracks) } label: {
            HStack(spacing: 12) {
                CoverThumb(url: t.s("cover"), size: 44, radius: 12)
                VStack(alignment: .leading) { Text(t.s("title")).font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.onSurface).lineLimit(1); Text(t.s("artist")).font(.system(size: 13)).foregroundColor(Pal.onVariant) }
                Spacer()
                Image(systemName: player.currentId == t.s("id") && player.playing ? "pause.fill" : "play.fill").foregroundColor(Pal.primary)
            }
        }.buttonStyle(.plain)
    }

    private func grid<V: View>(_ items: [J], _ empty: String, @ViewBuilder cell: @escaping (J) -> V) -> some View {
        Group {
            if items.isEmpty { emptyText(empty) } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, it in cell(it) }
                }.padding(.horizontal, 17)
            }
        }
    }

    private func list<V: View>(_ items: [J], _ empty: String, @ViewBuilder row: @escaping (J) -> V) -> some View {
        Group {
            if items.isEmpty { emptyText(empty) } else {
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, it in row(it).padding(.horizontal, 16).padding(.vertical, 10) }
                }.card(RoundedRectangle(cornerRadius: 25, style: .continuous)).padding(.horizontal, 17)
            }
        }
    }

    private func emptyText(_ t: String) -> some View { Text(t).foregroundColor(Pal.onVariant).frame(maxWidth: .infinity).padding(.vertical, 30) }
    private func sizeText(_ b: Int) -> String { b > 1_048_576 ? String(format: "%.1f МБ", Double(b) / 1_048_576) : "\(max(1, b / 1024)) КБ" }

    // MARK: sheets & actions
    enum ProfileSheet: String, Identifiable { case edit, wallet, coins, mining; var id: String { rawValue } }

    @ViewBuilder private func sheetView(_ s: ProfileSheet) -> some View {
        NavigationStack {
            switch s {
            case .edit: ProfileSettings()
            case .wallet: WalletPage()
            case .coins: CoinsPage()
            case .mining: MiningPage()
            }
        }.environmentObject(st).environmentObject(player)
    }

    private func load() async {
        if Store.demo { content = Demo.profileContent; tracks = []; return }
        if let c = try? await API.get("/api/users/\(id)/profile-content") { content = c }
        if let t = try? await API.get(own ? "/api/music/mine" : "/api/users/\(id)/music") { tracks = t.a("tracks").map { var x = $0; if x["id"] == nil { x["id"] = x.s("url") }; return x } }
        if !own, let c = try? await API.get("/api/contacts") { isContact = c.a("users").contains { $0.s("id") == id } }
    }

    private func message() {
        Task {
            if (try? await API.post("/api/chats", ["userId": id])) != nil { await st.refresh(); st.tab = 0; dismiss() }
        }
    }

    private func call(video: Bool) {
        Task {
            if let d = try? await API.post("/api/chats", ["userId": id]) {
                let cid = d.o("chat")?.s("id") ?? d.s("id")
                if !cid.isEmpty { CallManager.shared.start(chatId: cid, video: video) }
            }
        }
    }

    private func toggleContact() {
        Task {
            if isContact { _ = try? await API.delete("/api/contacts/\(id)") } else { _ = try? await API.post("/api/contacts/\(id)") }
            isContact.toggle(); await st.refresh()
        }
    }
}

/// Bottom-bar tab with your own profile.
struct ProfilePage: View {
    @EnvironmentObject var st: Store
    var body: some View {
        NavigationStack { ProfileScreen(user: st.me, asTab: true) }
    }
}

/// Somebody else's profile (from a chat, search, contacts).
struct UserProfileView: View {
    let user: J
    var body: some View { ProfileScreen(user: user) }
}
