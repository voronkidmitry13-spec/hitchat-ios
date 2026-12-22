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
    @State private var myGifts: [J] = []
    @State private var archive: [J] = []
    @State private var archiveSel: J? = nil
    @State private var giftOpen: J? = nil
    private var gifts: [J] { own && !myGifts.isEmpty ? myGifts : u.a("gifts") }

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
                    HStack(spacing: 8) {
                        MarkedName(u: u, size: 28).font(.system(size: 28, weight: .heavy)).foregroundColor(Pal.onSurface).multilineTextAlignment(.center)
                        if u.b("bot") { Text("БОТ").font(.system(size: 11, weight: .bold)).foregroundColor(Pal.onPrimaryContainer).padding(.horizontal, 8).padding(.vertical, 2).background(Pal.primaryContainer, in: Capsule()) }
                    }.padding(.horizontal, 20)
                    Text(own ? "в сети" : (u.b("online") ? "в сети" : (u.s("lastSeen").isEmpty ? "был(а) недавно" : "был(а) " + ago(u.s("lastSeen"))))).font(.system(size: 15)).foregroundColor(own || u.b("online") ? Color(hex: "2FB36B") : Pal.onVariant)
                }
                if !own { tiles.padding(.top, 18) }
                blocks
                tabBar.padding(.top, 14)
                tabContent.padding(.top, 8)
                Spacer().frame(height: barInset + 30)
            }
        }
        .background(profileBackground)
        .toolbar(.hidden, for: .navigationBar)
        .fullScreenCover(item: $sheet) { s in sheetView(s) }
        .fullScreenCover(item: $storyStart) { v in StoryViewer(groups: myGroups, startGroup: v.group) }
        .fullScreenCover(item: Binding(get: { shown.map { StrBox(id: $0) } }, set: { if $0 == nil { shown = nil } })) { b in
            MediaViewer(items: content.a("media").map { MediaItem(url: $0.s("url"), video: isVideoURL($0.s("url"))) }, index: max(0, content.a("media").firstIndex { $0.s("url") == b.id } ?? 0))
        }
        .task { await load() }
        .confirmationDialog("История из архива", isPresented: Binding(get: { archiveSel != nil }, set: { if !$0 { archiveSel = nil } }), titleVisibility: .visible) {
            Button("Опубликовать снова") { if let a = archiveSel { Task { _ = try? await API.post("/api/stories/archive/\(a.s("id"))/repost", ["hours": 24]); await load(); await st.refresh() } } }
            Button("Удалить", role: .destructive) { if let a = archiveSel { Task { _ = try? await API.delete("/api/stories/archive/\(a.s("id"))"); await load() } } }
            Button("Отмена", role: .cancel) {}
        }
        .fullScreenCover(item: Binding(get: { giftOpen.map { StrBox(id: $0.s("id")) } }, set: { if $0 == nil { giftOpen = nil } })) { _ in
            if let g = giftOpen { GiftDetail(g: g, own: own) }
        }
    }

    // MARK: cover
    private var cover: some View {
        ZStack(alignment: .bottom) {
            BannerView(banner: u.s("banner"), accent: accent, height: 250).frame(maxHeight: .infinity, alignment: .top)

            AvatarView(url: u.s("avatar"), initials: initialsOf(u.s("name")), color: u.s("color"), size: 108)
                .padding(5).background(Pal.pageBg, in: Circle()).shadow(color: .black.opacity(0.2), radius: 8, y: 3)
                .overlay(alignment: .bottomTrailing) { if !own && u.b("online") { Circle().fill(Color(hex: "2FB36B")).frame(width: 20, height: 20).overlay(Circle().stroke(Pal.pageBg, lineWidth: 3)).offset(x: -8, y: -8) } }
        }
        .overlay(alignment: .bottom) { wornGifts }
        .frame(height: 250)
        .overlay(alignment: .topLeading) {
            if !asTab { glassButton("arrow.left") { dismiss() }.padding(10) }
        }
        .overlay(alignment: .topTrailing) {
            if own { glassButton("pencil") { sheet = .edit }.padding(10) }
        }
    }

    private var worn: [J] { Array(gifts.filter { $0.b("pinned") }.prefix(6)) }
    /// Worn gifts hang around the avatar like in Telegram: along an arc over the avatar, each one gently floating.
    private var wornGifts: some View {
        TimelineView(.periodic(from: .now, by: 1.0 / 24)) { tl in
            let t = tl.date.timeIntervalSinceReferenceDate
            ZStack {
                ForEach(Array(worn.enumerated()), id: \.offset) { i, g in
                    let n = Double(worn.count)
                    let base = n <= 1 ? 1.5 * Double.pi : Double.pi + Double.pi * Double(i) / (n - 1)
                    let a = base + 0.07 * sin(t * 0.8 + Double(i))
                    let bob = 3.5 * sin(t * 1.3 + Double(i) * 1.7)
                    let m = g.o("model") ?? [:]
                    Button { giftOpen = g } label: {
                        Group {
                            if let url = API.url(m.s("img")), !m.s("img").isEmpty { CImage(url: url) { x in x.resizable().scaledToFit() } placeholder: { Color.clear } }
                            else { Text(m.s("emoji")).font(.system(size: 32)) }
                        }.frame(width: 42, height: 42).shadow(color: .black.opacity(0.28), radius: 5, y: 2)
                    }.buttonStyle(.plain).offset(x: CGFloat(cos(a) * 112), y: CGFloat(sin(a) * 82 + bob))
                }
            }.frame(width: 320, height: 190)
        }.frame(width: 320, height: 190).offset(y: 36)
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

    // MARK: pinned track and channel
    @ViewBuilder private var musicCard: some View {
        if let mc = u.o("musicCard"), let t = mc.o("track"), !t.s("url").isEmpty {
            Button { player.play(t, in: tracks) } label: {
                HStack(spacing: 12) {
                    CoverThumb(url: t.s("cover"), size: 52, radius: 14)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.s("title").isEmpty ? "Трек" : t.s("title")).font(.system(size: 16, weight: .bold)).foregroundColor(.white).lineLimit(1)
                        Text(t.s("artist").isEmpty ? "hitchat" : t.s("artist")).font(.system(size: 13)).foregroundColor(.white.opacity(0.75)).lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: player.currentId == t.s("id") && player.playing ? "pause.fill" : "play.fill").font(.system(size: 22)).foregroundColor(.white)
                }.padding(14).background(LinearGradient(colors: [Color(hex: mc.s("bg").isEmpty ? "6D4FE0" : String(mc.s("bg").drop(while: { $0 == "#" }))), Color(hex: "3B2A8F")], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 25, style: .continuous))
            }.buttonStyle(BounceStyle()).padding(.horizontal, 17)
        }
    }

    @ViewBuilder private var channelCard: some View {
        if let ch = u.o("channel"), !ch.s("id").isEmpty {
            Button { Task { await st.refresh(); st.tab = 0; st.openChatId = ch.s("id"); dismiss() } } label: {
                HStack(spacing: 12) {
                    AvatarView(url: ch.s("avatar"), initials: String(ch.s("title").prefix(1)).uppercased(), color: ch.s("color").isEmpty ? "1e6fd9" : ch.s("color"), size: 50)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ch.s("title")).font(.system(size: 17, weight: .heavy)).foregroundColor(Pal.onSurface).lineLimit(1)
                        Text("канал · \(ch.i("subscribers")) подписчиков").font(.system(size: 13)).foregroundColor(Pal.onVariant)
                    }
                    Spacer()
                }.padding(14).card(RoundedRectangle(cornerRadius: 25, style: .continuous))
            }.buttonStyle(BounceStyle()).padding(.horizontal, 17)
        }
    }

    // MARK: info card
    @ViewBuilder private var infoCard: some View {
        if !u.s("username").isEmpty || !u.s("about").isEmpty {
            VStack(spacing: 0) {
                if !u.s("username").isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("@" + u.s("username")).font(.system(size: 17, weight: .heavy)).foregroundColor(Pal.onSurface)
                        let extra = extraNames
                        Text(extra.isEmpty ? "Основной username" : "Также " + extra.map { "@" + $0 }.joined(separator: ", ")).font(.system(size: 13)).foregroundColor(Pal.onVariant)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
                }
                if !u.s("about").isEmpty {
                    if !u.s("username").isEmpty { Divider().padding(.horizontal, 16) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(plainCE(u.s("about"))).font(.system(size: 16)).foregroundColor(Pal.onSurface)
                        Text("О себе").font(.system(size: 13)).foregroundColor(Pal.onVariant)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
                }
            }.card(RoundedRectangle(cornerRadius: 25, style: .continuous)).padding(.horizontal, 17)
        }
    }

    // MARK: blocks in the order the owner chose
    private var extraNames: [String] { ((u["usernames"] as? [String]) ?? []).filter { !$0.isEmpty && $0 != u.s("username") } }

    private var profileBackground: some View {
        ZStack(alignment: .top) {
            PageBackground()
            LinearGradient(colors: [accent.opacity(0.32), accent.opacity(0.14), accent.opacity(0.05)], startPoint: .top, endPoint: .bottom)
        }.ignoresSafeArea()
    }

    @ViewBuilder private var blocks: some View {
        let l = (u["layout"] as? [String]) ?? []
        if l.isEmpty {
            musicCard.padding(.top, 12)
            channelCard.padding(.top, 12)
            infoCard.padding(.top, 12)
        } else {
            ForEach(profileLayoutOrder(l), id: \.self) { k in
                switch k {
                case "music": musicCard.padding(.top, 12)
                case "channel": channelCard.padding(.top, 12)
                case "username": usernameCard.padding(.top, 12)
                default: aboutCard.padding(.top, 12)
                }
            }
        }
    }

    @ViewBuilder private var usernameCard: some View {
        if !u.s("username").isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text("@" + u.s("username")).font(.system(size: 17, weight: .heavy)).foregroundColor(Pal.onSurface)
                Text(extraNames.isEmpty ? "Основной username" : "Также " + extraNames.map { "@" + $0 }.joined(separator: ", ")).font(.system(size: 13)).foregroundColor(Pal.onVariant)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(16).card(RoundedRectangle(cornerRadius: 25, style: .continuous)).padding(.horizontal, 17)
        }
    }

    @ViewBuilder private var aboutCard: some View {
        if !u.s("about").isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(plainCE(u.s("about"))).font(.system(size: 16)).foregroundColor(Pal.onSurface)
                Text("О себе").font(.system(size: 13)).foregroundColor(Pal.onVariant)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(16).card(RoundedRectangle(cornerRadius: 25, style: .continuous)).padding(.horizontal, 17)
        }
    }

    // MARK: tabs
    private var tabBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(own ? [0, 1, 6] : Array(0..<tabs.count), id: \.self) { i in
                    Button { tab = i } label: {
                        Text(tabs[i]).font(.system(size: 15, weight: .semibold)).foregroundColor(tab == i ? Pal.onPrimaryContainer : Pal.onVariant).lineLimit(1)
                            .padding(.horizontal, 16).frame(maxWidth: own ? .infinity : nil).frame(height: 36).background(tab == i ? Pal.primaryContainer : Color.clear).clipShape(Capsule())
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
        case 0: VStack(alignment: .leading, spacing: 10) {
            grid(content.a("stories"), "Историй пока нет") { s in
                Button { storyStart = StoryStart(group: 0) } label: { Color.clear.aspectRatio(0.72, contentMode: .fit).overlay(StoryBackdrop(s: s)).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous)) }.buttonStyle(.plain)
            }
            if own {
                Text("Архив историй").font(.system(size: 16, weight: .heavy)).foregroundColor(Pal.onSurface).padding(.horizontal, 21).padding(.top, 6)
                Text("Истории, которые закончились, сохраняются здесь. Их можно опубликовать снова.").font(.system(size: 13)).foregroundColor(Pal.onVariant).padding(.horizontal, 21)
                if archive.isEmpty { Text("В архиве пока пусто").font(.system(size: 14)).foregroundColor(Pal.onVariant).padding(.horizontal, 21) }
                else { grid(archive, "") { s in
                    Button { archiveSel = s } label: { Color.clear.aspectRatio(0.72, contentMode: .fit).overlay(StoryBackdrop(s: s)).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous)).opacity(0.6) }.buttonStyle(.plain)
                } }
            }
        }
        case 1: grid(gifts, "Подарков пока нет") { g in Button { giftOpen = g } label: { giftCell(g) }.buttonStyle(.plain) }
        case 2: grid(content.a("media"), "Медиа пока нет") { m in
            Button { shown = m.s("url") } label: {
                Color.clear.aspectRatio(1, contentMode: .fit).overlay(
                    CImage(url: API.url(m.s("url"))) { i in i.resizable().scaledToFill() } placeholder: { Pal.containerHigh }
                ).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }.buttonStyle(.plain)
        }
        case 3: list(content.a("voice"), "Голосовых нет") { v in AudioBubble(url: v.s("url"), title: "Голосовое · " + ago(v.s("createdAt")), mine: false) }
        case 4: list(content.a("files"), "Файлов нет") { f in fileRow(f) }
        case 5: list(content.a("links"), "Ссылок нет") { l in linkRow(l) }
        default: list(tracks, "Музыки нет") { t in trackRow(t) }
        }
    }

    private func giftCell(_ g: J) -> some View { GiftCard(g: g) }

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
        if own {
            if let m = try? await API.get("/api/market") { myGifts = m.a("myGifts") }
            if let a = try? await API.get("/api/stories/archive") { archive = a.a("stories") }
        }
        if let t = try? await API.get(own ? "/api/music/mine" : "/api/users/\(id)/music") { tracks = t.a("tracks").map { var x = $0; if x["id"] == nil { x["id"] = x.s("url") }; return x } }
        if !own, let c = try? await API.get("/api/contacts") { isContact = c.a("users").contains { $0.s("id") == id } }
    }

    private func message() {
        Task {
            if let d = try? await API.post("/api/chats", ["userId": id]) { let cid = d.o("chat")?.s("id") ?? d.s("id"); await st.refresh(); st.tab = 0; st.openChatId = cid; dismiss() }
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

/// Gift page: big card, name, number, rarity of each part.
struct GiftDetail: View {
    @EnvironmentObject var st: Store
    @Environment(\.dismiss) private var dismiss
    @State var g: J
    let own: Bool
    @State private var panel = ""
    @State private var input = ""
    @State private var busy = false
    @State private var note = ""
    @State private var fee = 0.05

    private var listPrice: Double? { let p = g.o("listing")?.d("price") ?? 0; return p > 0 ? p : nil }
    private func isk(_ v: Double) -> String { v == v.rounded() ? money(v) : fmtP(v) }

    var body: some View {
        let b = g.o("backdrop") ?? [:], m = g.o("model") ?? [:], y = g.o("symbol") ?? [:]
        let lp = listPrice
        AppPage(title: "\(g.s("name")) #\(g.i("number"))") {
        VStack(spacing: 14) {
            GiftCard(g: g).frame(width: 200, height: 200).padding(.top, 20)
            Text("\(g.s("name")) #\(g.i("number"))").font(.system(size: 22, weight: .heavy)).foregroundColor(Pal.onSurface)
            if g.i("supply") > 0 { Text("\(money(Double(g.i("number")))) из \(money(Double(g.i("supply"))))").font(.system(size: 14, weight: .semibold)).foregroundColor(Pal.onVariant) }
            if own {
                HStack(spacing: 10) {
                    tile("Передать", "paperplane.fill", panel == "transfer", lp == nil) { panel = panel == "transfer" ? "" : "transfer"; input = "" }
                    tile(g.b("pinned") ? "Снять" : "Носить", "rosette", g.b("pinned"), lp == nil) {
                        act("/api/market/gifts/\(g.s("id"))/pin", ["pinned": !g.b("pinned")], g.b("pinned") ? "Подарок скрыт из профиля" : "Подарок показывается в профиле")
                    }
                    if lp != nil { tile("Снять с продажи", "xmark", true, true) { act("/api/market/gifts/\(g.s("id"))/list", ["price": NSNull()], "Подарок снят с продажи") } }
                    else { tile("Продать", "diamond.fill", panel == "sell", true) { panel = panel == "sell" ? "" : "sell"; input = "" } }
                }.padding(.horizontal, 16)
                if let p = lp {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("На маркете за \(isk(p)) ISK").font(.system(size: 16, weight: .semibold))
                        Text("После комиссии \(Int(fee * 100))% вы получите \(isk(p * (1 - fee))) ISK").font(.system(size: 13)).opacity(0.85)
                    }.foregroundColor(Pal.onPrimaryContainer).frame(maxWidth: .infinity, alignment: .leading).padding(14).background(Pal.primaryContainer).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous)).padding(.horizontal, 16)
                } else if !panel.isEmpty {
                    HStack(spacing: 8) {
                        TextField(panel == "sell" ? "Цена в ISK" : "@username получателя", text: $input).keyboardType(panel == "sell" ? .numberPad : .asciiCapable)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().padding(.horizontal, 16).frame(height: 54).background(Pal.container).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        Button {
                            if panel == "sell" { act("/api/market/gifts/\(g.s("id"))/list", ["price": Int(input) ?? 0], "Подарок выставлен на маркет") }
                            else { act("/api/market/gifts/\(g.s("id"))/transfer", ["username": input.trimmingCharacters(in: CharacterSet(charactersIn: "@ "))], "Подарок передан") }
                        } label: {
                            Text(panel == "sell" ? "Выставить" : "Передать").font(.system(size: 15, weight: .semibold)).foregroundColor(Pal.onPrimaryContainer).padding(.horizontal, 14).frame(height: 54).background(Pal.primaryContainer).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }.disabled(input.isEmpty || busy)
                    }.padding(.horizontal, 16)
                    if panel == "sell" {
                        Text("Комиссия маркета \(Int(fee * 100))%" + (Double(input).map { " · вы получите \(isk($0 * (1 - fee))) ISK" } ?? "")).font(.system(size: 13)).foregroundColor(Pal.onVariant).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20)
                    }
                }
            } else if let p = lp {
                HStack(spacing: 8) {
                    Button { act("/api/market/gifts/\(g.s("id"))/resell-buy", [:], "Подарок куплен") } label: {
                        Text("Купить за \(isk(p)) ISK").font(.system(size: 16, weight: .bold)).foregroundColor(Pal.onPrimary).frame(maxWidth: .infinity).frame(height: 50).background(Pal.primary).clipShape(Capsule())
                    }.disabled(busy)
                    Button { panel = panel == "offer" ? "" : "offer"; input = "" } label: {
                        Text("Оффер").font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.onPrimaryContainer).padding(.horizontal, 22).frame(height: 50).background(Pal.primaryContainer).clipShape(Capsule())
                    }
                }.padding(.horizontal, 16)
                if panel == "offer" {
                    HStack(spacing: 8) {
                        TextField("Ваша цена, ISK (ниже \(isk(p)))", text: $input).keyboardType(.numberPad).padding(.horizontal, 16).frame(height: 54).background(Pal.container).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        Button { offer() } label: {
                            Text("Отправить").font(.system(size: 15, weight: .semibold)).foregroundColor(Pal.onPrimaryContainer).padding(.horizontal, 14).frame(height: 54).background(Pal.primaryContainer).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }.disabled(input.isEmpty || busy)
                    }.padding(.horizontal, 16)
                    Text("Предложение придёт продавцу в личный чат. Если он согласится, подарок будет куплен за вашу цену.").font(.system(size: 13)).foregroundColor(Pal.onVariant).padding(.horizontal, 20)
                }
            }
            if !note.isEmpty { Text(note).font(.system(size: 14, weight: .semibold)).foregroundColor(Pal.primary).padding(.horizontal, 16) }
            VStack(spacing: 0) {
                row("Модель", m.s("name"), m.i("pct")); Divider()
                row("Фон", b.s("name"), b.i("pct")); Divider()
                row("Узор", y.s("name"), y.i("pct"))
            }.padding(.horizontal, 16).card(RoundedRectangle(cornerRadius: 22, style: .continuous)).padding(.horizontal, 17)
            Spacer(minLength: 20)
        }.frame(maxWidth: .infinity)
        }
        .task { if let d = try? await API.get("/api/market") { fee = d.d("giftFee") > 0 ? d.d("giftFee") : 0.05 } }
    }

    private func tile(_ t: String, _ icon: String, _ on: Bool, _ enabled: Bool, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            VStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 22))
                Text(t).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
            }.foregroundColor(on ? Pal.onPrimary : Pal.primary).frame(maxWidth: .infinity).frame(height: 70).background(on ? Pal.primary : Pal.container).clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous)).opacity(enabled ? 1 : 0.45)
        }.buttonStyle(.plain).disabled(!enabled)
    }

    private func act(_ path: String, _ body: J, _ ok: String) {
        if busy { return }
        busy = true; note = ""
        Task {
            do { _ = try await API.post(path, body); await st.refresh(); note = ok; try? await Task.sleep(nanoseconds: 700_000_000); dismiss() }
            catch { note = error.localizedDescription }
            busy = false
        }
    }

    private func offer() {
        busy = true; note = ""
        Task {
            do {
                let r = try await API.post("/api/market/gifts/\(g.s("id"))/offer", ["price": Int(input) ?? 0])
                await st.refresh(); note = "Оффер отправлен продавцу"
                _ = r
                try? await Task.sleep(nanoseconds: 700_000_000); dismiss()
            } catch { note = error.localizedDescription }
            busy = false
        }
    }

    private func row(_ k: String, _ v: String, _ pct: Int) -> some View {
        HStack { Text(k).foregroundColor(Pal.onVariant); Spacer(); Text(v.isEmpty ? "—" : v).foregroundColor(Pal.onSurface).fontWeight(.semibold); if pct > 0 { Text("\(pct)%").font(.system(size: 12)).foregroundColor(Pal.onVariant) } }.padding(.vertical, 12)
    }
}

/// The four movable blocks of a profile in the owner's order (anything missing goes to the end).
func profileLayoutOrder(_ l: [String]) -> [String] {
    let all = ["music", "channel", "username", "about"]
    var out: [String] = []
    for k in l where all.contains(k) && !out.contains(k) { out.append(k) }
    for k in all where !out.contains(k) { out.append(k) }
    return out
}
