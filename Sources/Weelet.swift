import SwiftUI

// MARK: - helpers shared with the coin pages

func money(_ v: Double) -> String {
    let f = NumberFormatter()
    f.numberStyle = .decimal; f.usesGroupingSeparator = true; f.groupingSeparator = " "; f.maximumFractionDigits = 0; f.locale = Locale(identifier: "en_US")
    return f.string(from: NSNumber(value: v)) ?? "0"
}

func fmtP(_ p: Double) -> String {
    if p >= 1000 {
        let f = NumberFormatter()
        f.numberStyle = .decimal; f.groupingSeparator = " "; f.minimumFractionDigits = 2; f.maximumFractionDigits = 2; f.locale = Locale(identifier: "en_US")
        return f.string(from: NSNumber(value: p)) ?? String(format: "%.2f", p)
    }
    if p >= 1 { return String(format: "%.2f", p) }
    if p >= 0.01 { return String(format: "%.4f", p) }
    return String(format: "%.6f", p)
}

func fmtAmt(_ a: Double) -> String {
    var s = String(format: "%.6f", a)
    while s.hasSuffix("0") { s.removeLast() }
    if s.hasSuffix(".") { s.removeLast() }
    return s.isEmpty ? "0" : s
}

let weeletUp = Color(hex: "16A34A")
let weeletDown = Color(hex: "DC2626")

let weeletTypes: [String: String] = [
    "swap": "Обмен монет", "streak": "Награда за огонёк", "mine": "Вывод из майнинга", "buy": "Покупка монет", "sell": "Продажа монет",
    "create": "Создание монеты", "username-mint": "NFT-username", "username-buy": "Покупка username", "gift-buy": "Покупка подарка",
    "gift-send": "Отправка подарка", "gift-resale-buy": "Покупка на маркете", "gift-sale": "Продажа подарка", "admin-grant": "Начисление от администратора",
    "coin-fee": "Комиссия с покупки вашей монеты", "admin-debit": "Списание администратором", "admin-reset": "Счёт обнулён администратором",
    "transfer-out": "Перевод", "transfer-in": "Получен перевод"
]
let weeletPlus: Set<String> = ["sell", "gift-sale", "admin-grant", "coin-fee", "transfer-in", "streak"]

struct IskCoin: View {
    var size: CGFloat
    var body: some View {
        CImage(url: API.url("/assets/isk.png")) { i in i.resizable().scaledToFit() } placeholder: { Color.clear }
            .frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
    }
}

struct BottomRound: Shape {
    var r: CGFloat = 40
    func path(in rect: CGRect) -> Path {
        Path(UIBezierPath(roundedRect: rect, byRoundingCorners: [.bottomLeft, .bottomRight], cornerRadii: CGSize(width: r, height: r)).cgPath)
    }
}

struct CoinIconView: View {
    let c: J
    var size: CGFloat = 44
    private static let glyphs = ["BTC": "₿", "ETH": "Ξ", "USDT": "₮", "DOGE": "Ð", "SOL": "◎"]
    var body: some View {
        let sym = c.s("symbol")
        ZStack {
            Circle().fill(Color(hex: c.s("color").isEmpty ? "6750A4" : c.s("color")))
            if !c.s("logo").isEmpty, let u = API.url(c.s("logo")) {
                CImage(url: u) { i in i.resizable().scaledToFill() } placeholder: { Color.clear }.clipShape(Circle())
            } else {
                Text(CoinIconView.glyphs[sym] ?? String(sym.prefix(1))).font(.system(size: size * 0.45, weight: .bold)).foregroundColor(.white)
            }
        }.frame(width: size, height: size)
    }
}

struct CoinLine: View {
    let c: J
    let held: Double
    var body: some View {
        let up = c.d("change24") >= 0
        HStack(spacing: 12) {
            CoinIconView(c: c, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(c.s("name")).font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.onSurface).lineLimit(1)
                Text(c.s("symbol") + (held > 0 ? " · " + fmtAmt(held) : "")).font(.system(size: 13)).foregroundColor(Pal.onVariant).lineLimit(1)
            }
            Spacer(minLength: 4)
            LineChart(values: (c["spark"] as? [Double]) ?? [], color: up ? weeletUp : weeletDown).frame(width: 56, height: 28)
            VStack(alignment: .trailing, spacing: 2) {
                Text(fmtP(c.d("price"))).font(.system(size: 15, weight: .semibold)).foregroundColor(Pal.onSurface).lineLimit(1)
                Text(String(format: "%@%.2f%%", up ? "▲ " : "▼ ", abs(c.d("change24")))).font(.system(size: 12, weight: .semibold)).foregroundColor(up ? weeletUp : weeletDown)
            }
        }.padding(.vertical, 8).contentShape(Rectangle())
    }
}

struct BlockCard<Content: View>: View {
    let title: String
    let count: Int
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title).font(.system(size: 20, weight: .heavy)).foregroundColor(Pal.onSurface)
                Spacer()
                Text("\(count)").font(.system(size: 14, weight: .bold)).foregroundColor(Pal.onSurface).padding(.horizontal, 12).padding(.vertical, 4)
                    .background(Pal.secondaryContainer).clipShape(Capsule())
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(18)
        .card(RoundedRectangle(cornerRadius: 28, style: .continuous)).padding(.horizontal, 14)
    }
}

struct GiftArtBox: View {
    let c1: String, c2: String, img: String, emoji: String
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: c1.isEmpty ? "6750A4" : c1), Color(hex: c2.isEmpty ? "2B2140" : c2)], startPoint: .topLeading, endPoint: .bottomTrailing)
            if !img.isEmpty, let u = API.url(img) {
                CImage(url: u) { i in i.resizable().scaledToFit() } placeholder: { ProgressView().tint(.white) }.padding(16)
            } else {
                Text(emoji.isEmpty ? "🎁" : emoji).font(.system(size: 52))
            }
        }.aspectRatio(1, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

/// Catalog collection as a tile: art, name, price and what is left.
struct CatalogTile: View {
    let c: J
    var body: some View {
        let art = c.o("art") ?? [:]
        let m0 = ((c["models"] as? [[Any]]) ?? []).first
        let img: String = (m0?.count ?? 0) > 3 ? ((m0?[3] as? String) ?? "") : ""
        VStack(alignment: .leading, spacing: 4) {
            GiftArtBox(c1: art.s("c1"), c2: art.s("c2"), img: img, emoji: art.s("sym"))
            Text(c.s("name")).font(.system(size: 14, weight: .semibold)).foregroundColor(Pal.onSurface).lineLimit(1).padding(.horizontal, 4)
            Text("\(money(c.d("price"))) ISK · ост. \(c.i("supply") - c.i("minted"))").font(.system(size: 12)).foregroundColor(Pal.onVariant).lineLimit(1).padding(.horizontal, 4)
        }
    }
}

// MARK: - Weelet (wallet) like the Android app

enum WCover: Identifiable {
    case pick, send(String), coin(J), catalog(J), listing(J), gift(J), newCoin
    var id: String {
        switch self {
        case .pick: return "pick"
        case .send(let c): return "send" + c
        case .coin(let j): return "coin" + j.s("id")
        case .catalog(let j): return "cat" + j.s("id")
        case .listing(let j): return "lst" + j.s("id")
        case .gift(let j): return "gift" + j.s("id")
        case .newCoin: return "newcoin"
        }
    }
}

struct WalletPage: View {
    @EnvironmentObject var st: Store
    @Environment(\.dismiss) private var dismiss
    @State private var tab = 0
    @State private var section = 0
    @State private var market: J = [:]
    @State private var coins: [J] = []
    @State private var loaded = false
    @State private var cover: WCover? = nil
    @State private var note = ""
    @State private var uname = ""
    @State private var uprice = "100"
    @State private var prices: [String: String] = [:]
    @State private var busy = false
    @State private var q = ""

    private var wallet: J { market.o("wallet") ?? [:] }
    private var balance: Double { wallet.d("balance") }
    private var inCoins: Double { coins.reduce(0) { $0 + $1.d("held") * $1.d("price") } }
    private var myGifts: [J] { market.a("myGifts") }
    private var names: [J] { market.a("myUsernames") }
    private var heldCoins: [J] { coins.filter { $0.d("held") > 0 } }
    private var meId: String { st.me.s("id") }

    var body: some View {
        VStack(spacing: 0) {
            header
            if !loaded {
                Spacer(); ProgressView(); Spacer()
            } else {
                GeometryReader { geo in
                    ScrollView {
                        VStack(spacing: 0) { content }.frame(width: geo.size.width).padding(.bottom, 16)
                    }
                }
            }
            bottomBar
        }
        .background(PageBackground())
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { st.depth += 1 }.onDisappear { st.depth = max(0, st.depth - 1) }
        .task { await poll() }
        .fullScreenCover(item: $cover, onDismiss: { Task { await load() } }) { c in coverView(c) }
    }

    // MARK: shell

    private var header: some View {
        HStack(spacing: 10) {
            RoundIconButton(icon: "arrow.left", size: 46) { dismiss() }.accessibilityIdentifier("back")
            HStack(spacing: 12) {
                LogoView(size: 28)
                Text("Weelet").font(.system(size: 18, weight: .heavy)).foregroundColor(Pal.onSurface)
                Spacer()
            }.padding(.horizontal, 14).frame(height: 46).glass(Capsule())
        }.padding(.horizontal, 14).padding(.vertical, 6)
    }

    private var bottomBar: some View {
        HStack(spacing: 0) {
            ForEach(0..<3, id: \.self) { i in
                let on = tab == i
                Button { tab = i; note = "" } label: {
                    VStack(spacing: 2) {
                        Image(systemName: ["diamond.fill", "gift.fill", "clock.arrow.circlepath"][i]).font(.system(size: 17, weight: .semibold))
                            .foregroundColor(on ? Pal.onPrimaryContainer : Pal.onVariant)
                            .frame(width: 64, height: 30).background(on ? Pal.primaryContainer : Color.clear).clipShape(Capsule())
                        Text(["Кошелёк", "Магазин", "История"][i]).font(.system(size: 11, weight: on ? .bold : .semibold)).foregroundColor(on ? Pal.onSurface : Pal.onVariant)
                    }.frame(maxWidth: .infinity).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }.padding(.vertical, 8).padding(.horizontal, 8).glass(RoundedRectangle(cornerRadius: 30, style: .continuous)).padding(.horizontal, 14).padding(.bottom, 6)
    }

    @ViewBuilder private var content: some View {
        switch tab {
        case 0: walletTab
        case 1: shopTab
        default: historyTab
        }
    }

    // MARK: tab 0

    private var walletTab: some View {
        VStack(spacing: 14) {
            hero
            BlockCard(title: "Мои NFT-подарки", count: myGifts.count) {
                if myGifts.isEmpty {
                    Text("Подарков пока нет.").foregroundColor(Pal.onVariant).frame(maxWidth: .infinity).padding(.vertical, 8)
                    outlined("В магазин") { section = 0; tab = 1 }
                } else {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                        ForEach(myGifts.map(Box.init)) { g in
                            Button { cover = .gift(g.j) } label: { GiftCard(g: g.j) }.buttonStyle(.plain)
                        }
                    }
                }
            }
            BlockCard(title: "NFT-юзернеймы", count: names.count) {
                if names.isEmpty { Text("Пока нет").foregroundColor(Pal.onVariant) }
                else {
                    FlowLayout {
                        ForEach(names.map(Box.init)) { n in
                            Text("@" + n.j.s("name") + (n.j.b("forSale") ? " · продаётся" : "")).font(.system(size: 14, weight: .semibold)).foregroundColor(Pal.onSurface)
                                .padding(.horizontal, 12).padding(.vertical, 7).background(Pal.secondaryContainer).clipShape(Capsule()).padding(.trailing, 8).padding(.bottom, 8)
                        }
                    }
                }
            }
            BlockCard(title: "Монеты", count: heldCoins.count) {
                if heldCoins.isEmpty {
                    Text("Монет пока нет.").foregroundColor(Pal.onVariant).frame(maxWidth: .infinity).padding(.vertical, 8)
                    outlined("Открыть монеты") { section = 3; tab = 1 }
                } else {
                    ForEach(heldCoins.map(Box.init)) { c in
                        Button { cover = .coin(c.j) } label: { CoinLine(c: c.j, held: c.j.d("held")) }.buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func outlined(_ t: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            Text(t).font(.system(size: 15, weight: .semibold)).foregroundColor(Pal.primary).frame(maxWidth: .infinity).frame(height: 42)
                .overlay(Capsule().stroke(Pal.primary.opacity(0.5), lineWidth: 1.2))
        }.buttonStyle(.plain)
    }

    private var hero: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                AvatarView(url: st.me.s("avatar"), initials: initialsOf(st.me.s("name")), color: st.me.s("color"), size: 34).overlay(Circle().stroke(Color.white, lineWidth: 2))
                Text("@" + st.me.s("username")).font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.onPrimaryContainer).lineLimit(1)
                Spacer()
            }
            IskCoin(size: 84).padding(.top, 14)
            Text("БАЛАНС").font(.system(size: 13, weight: .semibold)).tracking(2).foregroundColor(Pal.onVariant).padding(.top, 8)
            HStack(alignment: .lastTextBaseline, spacing: 8) {
                Text(money(balance + inCoins)).font(.system(size: 48, weight: .heavy)).foregroundColor(Pal.onPrimaryContainer).lineLimit(1).minimumScaleFactor(0.5)
                Text("ISK").font(.system(size: 22, weight: .bold)).italic().foregroundColor(Pal.onVariant)
            }
            Text(inCoins > 0 ? "Свободно \(money(balance)) · в монетах \(money(inCoins)) ISK" : "Искра · внутренняя валюта hitchat")
                .font(.system(size: 13)).foregroundColor(Pal.onVariant).padding(.top, 2).padding(.bottom, 16)
            HStack(spacing: 10) {
                heroAction("Отправить", "arrow.left.arrow.right") { cover = .pick }
                heroAction("Подарки", "gift.fill") { section = 0; tab = 1 }
                heroAction("Юзернеймы", "person.2.fill") { section = 2; tab = 1 }
                heroAction("История", "clock.arrow.circlepath") { tab = 2 }
            }
        }
        .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 22).frame(maxWidth: .infinity)
        .background(LinearGradient(colors: [Pal.primaryContainer.opacity(0.7), Pal.secondaryContainer.opacity(0.5)], startPoint: .topLeading, endPoint: .bottomTrailing).clipShape(BottomRound(r: 40)))
    }

    private func heroAction(_ t: String, _ icon: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 21, weight: .semibold)).foregroundColor(Pal.onPrimaryContainer)
                    .frame(width: 56, height: 56).background(Pal.surface.opacity(0.75)).clipShape(Circle())
                Text(t).font(.system(size: 12, weight: .semibold)).foregroundColor(Pal.onPrimaryContainer).lineLimit(1).minimumScaleFactor(0.8)
            }.frame(maxWidth: .infinity)
        }.buttonStyle(BounceStyle())
    }

    // MARK: tab 1 (shop)

    private var shopTab: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Магазин").font(.system(size: 26, weight: .heavy)).foregroundColor(Pal.onSurface)
                Spacer()
                Text(String(format: "%.2f ISK", balance)).font(.system(size: 14, weight: .bold)).foregroundColor(Pal.onPrimaryContainer).padding(.horizontal, 12).padding(.vertical, 6)
                    .background(Pal.primaryContainer).clipShape(Capsule())
            }.padding(.horizontal, 20).padding(.top, 8)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(0..<4, id: \.self) { i in
                        let on = section == i
                        Button { section = i; note = "" } label: {
                            HStack(spacing: 6) {
                                if on { Image(systemName: "checkmark").font(.system(size: 12, weight: .bold)) }
                                Text(["Подарки", "Маркет", "Юзернеймы", "Монеты"][i]).font(.system(size: 14, weight: .semibold))
                            }
                            .foregroundColor(Pal.onSurface).padding(.horizontal, 16).frame(height: 36)
                            .background(on ? Pal.secondaryContainer : Color.clear).clipShape(Capsule())
                            .overlay(Capsule().stroke(Pal.onSurface.opacity(on ? 0 : 0.18), lineWidth: 1))
                        }.buttonStyle(.plain)
                    }
                }.padding(.horizontal, 16)
            }
            if !note.isEmpty { Text(note).font(.system(size: 14, weight: .semibold)).foregroundColor(Pal.primary).padding(.horizontal, 20).frame(maxWidth: .infinity, alignment: .leading) }
            switch section {
            case 0: catalogSection
            case 1: marketSection
            case 2: usernamesSection
            default: coinsSection
            }
        }
    }

    private var catalogSection: some View {
        let needle = q.trimmingCharacters(in: .whitespaces)
        let list = market.a("giftCatalog").filter { needle.isEmpty || $0.s("name").localizedCaseInsensitiveContains(needle) }
        return VStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundColor(Pal.onVariant)
                TextField("Поиск коллекции", text: $q)
            }.padding(.horizontal, 16).frame(height: 46).glass(Capsule()).padding(.horizontal, 16)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 12) {
                ForEach(list.map(Box.init)) { c in
                    Button { cover = .catalog(c.j) } label: { CatalogTile(c: c.j) }.buttonStyle(BounceStyle())
                }
            }.padding(.horizontal, 12)
        }
    }

    private var marketSection: some View {
        let list = market.a("giftMarket")
        return Group {
            if list.isEmpty {
                VStack(spacing: 4) {
                    Text("На маркете пока пусто").font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onSurface)
                    Text("Здесь продают свои подарки другие пользователи").font(.system(size: 14)).foregroundColor(Pal.onVariant)
                }.padding(40)
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 12) {
                    ForEach(list.map(Box.init)) { g in
                        Button { cover = .listing(g.j) } label: {
                            VStack(spacing: 4) {
                                GiftCard(g: g.j)
                                Text("\(money((g.j.o("listing") ?? [:]).d("price"))) ISK").font(.system(size: 13, weight: .bold)).foregroundColor(Pal.primary)
                            }
                        }.buttonStyle(BounceStyle())
                    }
                }.padding(.horizontal, 12)
            }
        }
    }

    private var usernamesSection: some View {
        let items = market.a("usernames").filter { $0.s("ownerId") == meId || $0.b("forSale") }
        return VStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Создать NFT-username").font(.system(size: 18, weight: .heavy)).foregroundColor(Pal.onSurface)
                Text("Редкий короткий @username, которым можно торговать.").font(.system(size: 14)).foregroundColor(Pal.onVariant)
                HStack(spacing: 4) {
                    Text("@").foregroundColor(Pal.onVariant)
                    TextField("username", text: $uname).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .onChange(of: uname) { v in
                            let f = String(v.lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }.prefix(24))
                            if f != v { uname = f }
                        }
                }.padding(14).background(Pal.containerHigh).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                Text("5–24 символа: латиница, цифры и _").font(.system(size: 12)).foregroundColor(Pal.onVariant)
                TextField("Цена продажи, ISK", text: $uprice).keyboardType(.numberPad).padding(14).background(Pal.containerHigh).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                Button {
                    let n = uname, p = Int(uprice) ?? 100
                    run({ _ = try await API.post("/api/market/usernames", ["name": n, "price": p]) }, ok: "Username @\(n) создан")
                } label: {
                    Text("Создать · 50 ISK").font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.onPrimary).frame(maxWidth: .infinity).frame(height: 50)
                        .background(Pal.primary.opacity(uname.count >= 5 && !busy ? 1 : 0.35)).clipShape(Capsule())
                }.disabled(uname.count < 5 || busy)
            }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Pal.container).clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous)).padding(.horizontal, 16)

            if items.isEmpty {
                VStack(spacing: 4) {
                    Text("Предложений пока нет.").font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onSurface)
                    Text("Создайте юзернейм — и его можно продать").font(.system(size: 14)).foregroundColor(Pal.onVariant)
                }.padding(30)
            } else {
                SectionCard {
                    ForEach(items.map(Box.init)) { n in usernameRow(n.j) }
                }
            }
        }
    }

    private func usernameRow(_ n: J) -> some View {
        let id = n.s("id"), mine = n.s("ownerId") == meId, sale = n.b("forSale")
        let defPrice = String(Int(n.d("price")))
        let ownerName = n.o("owner")?.s("name") ?? ""
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("@" + n.s("name")).font(.system(size: 16, weight: .heavy)).foregroundColor(Pal.onSurface).lineLimit(1)
                Text(mine ? (sale ? "Ваш · на продаже" : "Ваш NFT-username") : "Продавец: " + (ownerName.isEmpty ? "—" : ownerName))
                    .font(.system(size: 13)).foregroundColor(Pal.onVariant).lineLimit(1)
            }
            Spacer(minLength: 4)
            if mine {
                TextField("100", text: Binding(get: { prices[id] ?? defPrice }, set: { prices[id] = String($0.filter(\.isNumber).prefix(7)) }))
                    .keyboardType(.numberPad).multilineTextAlignment(.center).frame(width: 80).padding(.vertical, 8).background(Pal.containerHigh).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)).disabled(sale)
                Button {
                    let p = Int(prices[id] ?? defPrice) ?? 100
                    run({ _ = try await API.patch("/api/market/usernames/\(id)", ["forSale": !sale, "price": p]) }, ok: sale ? "Снято с продажи" : "Выставлено на продажу")
                } label: {
                    Text(sale ? "Снять" : "Продать").font(.system(size: 14, weight: .semibold)).foregroundColor(Pal.primary).padding(.horizontal, 14).frame(height: 38).overlay(Capsule().stroke(Pal.primary.opacity(0.5), lineWidth: 1.2))
                }.buttonStyle(.plain).disabled(busy)
            } else {
                Text(money(n.d("price"))).font(.system(size: 15, weight: .heavy)).foregroundColor(Pal.onSurface)
                IskCoin(size: 18)
                Button {
                    run({ _ = try await API.post("/api/market/usernames/\(id)/buy") }, ok: "Куплено @" + n.s("name"))
                } label: {
                    Text("Купить").font(.system(size: 14, weight: .semibold)).foregroundColor(Pal.onPrimary).padding(.horizontal, 14).frame(height: 38).background(Pal.primary).clipShape(Capsule())
                }.buttonStyle(.plain).disabled(busy)
            }
        }.padding(.horizontal, 16).padding(.vertical, 10)
    }

    private var coinsSection: some View {
        let own = coins.filter { !$0.b("system") }
        return VStack(spacing: 8) {
            HStack {
                Text("Монеты сообщества").font(.system(size: 18, weight: .heavy)).foregroundColor(Pal.onSurface)
                Spacer()
                Button { cover = .newCoin } label: {
                    Text("+ Создать").font(.system(size: 14, weight: .semibold)).foregroundColor(Pal.onSurface).padding(.horizontal, 14).frame(height: 36).background(Pal.secondaryContainer).clipShape(Capsule())
                }.buttonStyle(.plain)
            }.padding(.leading, 20).padding(.trailing, 16).padding(.top, 6)
            if own.isEmpty {
                Text("Монет сообщества пока нет — создайте первую.").foregroundColor(Pal.onVariant).padding(30)
            } else {
                SectionCard {
                    ForEach(own.map(Box.init)) { c in
                        Button { cover = .coin(c.j) } label: { CoinLine(c: c.j, held: c.j.d("held")).padding(.horizontal, 12) }.buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: tab 2

    private var historyTab: some View {
        let h = wallet.a("history")
        return VStack(alignment: .leading, spacing: 8) {
            Text("История").font(.system(size: 26, weight: .heavy)).foregroundColor(Pal.onSurface).padding(.horizontal, 20).padding(.vertical, 8)
            if h.isEmpty {
                Text("Операций пока нет.").foregroundColor(Pal.onVariant).frame(maxWidth: .infinity).padding(40)
            } else {
                SectionCard {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(h.enumerated()), id: \.offset) { _, o in historyRow(o) }
                    }
                }
            }
        }
    }

    private func historyRow(_ o: J) -> some View {
        let type = o.s("type"), plus = weeletPlus.contains(type), total = o.d("total")
        let sub = ago(o.s("createdAt")) + (o.s("symbol").isEmpty ? "" : " · " + o.s("symbol"))
        let amount = total == 0 ? "—" : (plus ? "+" : "−") + money(total)
        return HStack(spacing: 12) {
            Image(systemName: type.hasPrefix("gift") ? "gift.fill" : "arrow.left.arrow.right").font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.onPrimaryContainer)
                .frame(width: 40, height: 40).background(Pal.primaryContainer).clipShape(Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(weeletTypes[type] ?? type).font(.system(size: 16, weight: .bold)).foregroundColor(Pal.onSurface).lineLimit(1)
                Text(sub).font(.system(size: 12)).foregroundColor(Pal.onVariant).lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(amount).font(.system(size: 16, weight: .heavy)).foregroundColor(plus ? weeletUp : Pal.onSurface).lineLimit(1)
        }.padding(.horizontal, 16).padding(.vertical, 10)
    }

    // MARK: covers & data

    @ViewBuilder private func coverView(_ c: WCover) -> some View {
        Group {
            switch c {
            case .pick: ContactPick { uid in startSend(uid) }
            case .send(let cid): SendMoneySheet(chatId: cid)
            case .coin(let j): NavigationStack { CoinDetail(coin: j) }
            case .catalog(let j): CatalogGiftPage(c: j)
            case .listing(let j): ListingPage(g: j)
            case .gift(let j): GiftDetail(g: j, own: true)
            case .newCoin: NewCoinPage()
            }
        }.environmentObject(st)
    }

    private func startSend(_ uid: String) {
        Task {
            if let d = try? await API.post("/api/chats", ["userId": uid]) {
                let cid = d.o("chat")?.s("id") ?? d.s("id")
                await st.refresh(); cover = .send(cid)
            }
        }
    }

    private func run(_ f: @escaping () async throws -> Void, ok: String) {
        if busy { return }
        busy = true
        Task {
            do { try await f(); note = ok; await load() } catch { note = error.localizedDescription }
            busy = false
        }
    }

    private func poll() async {
        while !Task.isCancelled {
            await load()
            try? await Task.sleep(nanoseconds: 6_000_000_000)
        }
    }

    private func load() async {
        if Store.demo { loaded = true; return }
        if let m = try? await API.get("/api/market"), !NSDictionary(dictionary: m).isEqual(to: market) { market = m }
        if let c = try? await API.get("/api/coins") {
            let l = c.a("coins")
            if !(l as NSArray).isEqual(to: coins) { coins = l }
        }
        loaded = true
    }
}

// MARK: - pages opened from the wallet

struct ContactPick: View {
    @EnvironmentObject var st: Store
    var onPick: (String) -> Void
    var body: some View {
        let list = st.contacts.filter { !$0.b("bot") }
        AppPage(title: "Кому отправить?") {
            if list.isEmpty {
                Text("Добавьте людей в друзья — и сможете отправлять им монеты и искры.").foregroundColor(Pal.onVariant).multilineTextAlignment(.center).padding(30)
            } else {
                SectionCard {
                    ForEach(list.map(Box.init)) { u in
                        Button { onPick(u.id) } label: {
                            HStack(spacing: 12) {
                                AvatarView(url: u.j.s("avatar"), initials: initialsOf(u.j.s("name")), color: u.j.s("color"), size: 42)
                                MarkedName(u: u.j, size: 17).foregroundColor(Pal.onSurface)
                                Spacer()
                            }.padding(.horizontal, 16).padding(.vertical, 8).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }
}

struct CatalogGiftPage: View {
    @EnvironmentObject var st: Store
    @Environment(\.dismiss) private var dismiss
    let c: J
    @State private var busy = false
    @State private var note = ""
    @State private var wheelOn = false
    @State private var wheelWin: Int? = nil

    private var models: [[Any]] { (c["models"] as? [[Any]]) ?? [] }
    private func weight(_ m: [Any]) -> Double { m.count > 2 ? ((m[2] as? NSNumber)?.doubleValue ?? 0) : 0 }
    private func text(_ m: [Any], _ i: Int) -> String { m.count > i ? ((m[i] as? String) ?? "") : "" }

    var body: some View {
        let art = c.o("art") ?? [:]
        let total = max(models.reduce(0) { $0 + weight($1) }, 1)
        let firstImg: String = models.first.map { text($0, 3) } ?? ""
        AppPage(title: c.s("name")) {
            GiftArtBox(c1: art.s("c1"), c2: art.s("c2"), img: firstImg, emoji: art.s("sym")).frame(width: 220).padding(.top, 8)
            Text(c.s("name")).font(.system(size: 22, weight: .bold)).foregroundColor(Pal.onSurface)
            Text("Цена \(money(c.d("price"))) ISK · осталось \(c.i("supply") - c.i("minted")) из \(c.i("supply"))").foregroundColor(Pal.onVariant).multilineTextAlignment(.center)
            Text("Купите случайный вид по шансам за цену самого дешёвого или выберите нужный: редкие дороже.").font(.system(size: 13)).foregroundColor(Pal.onVariant).multilineTextAlignment(.center).padding(.horizontal, 24)
            Button { spin() } label: {
                Text(busy ? "…" : "Колесо · \(money(c.d("price")))").font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onPrimary).frame(maxWidth: .infinity).frame(height: 50)
                    .background(Pal.primary).clipShape(Capsule())
            }.disabled(busy || c.i("supply") - c.i("minted") <= 0).padding(.horizontal, 20)
            if !note.isEmpty { Text(note).font(.system(size: 14, weight: .semibold)).foregroundColor(Pal.error) }
            if !models.isEmpty {
                FSection(title: "Возможные модели") {
                    ForEach(models.indices, id: \.self) { i in modelRow(i, total) }
                }
            }
        }
        .fullScreenCover(isPresented: $wheelOn) {
            GiftWheel(cells: models.map { (name: text($0, 0), emoji: text($0, 1), img: text($0, 3)) }, winner: wheelWin) {
                wheelOn = false
                Task { await st.refresh(); dismiss() }
            }
        }
    }

    private func modelRow(_ i: Int, _ total: Double) -> some View {
        let m = models[i], p = weight(m) / total * 100
        let img = text(m, 3), emoji = text(m, 1)
        return HStack(spacing: 10) {
            Group {
                if !img.isEmpty, let u = API.url(img) { CImage(url: u) { im in im.resizable().scaledToFit() } placeholder: { Color.clear } }
                else { Text(emoji.isEmpty ? "🎁" : emoji) }
            }.frame(width: 30, height: 30)
            Text(text(m, 0)).font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.onSurface).lineLimit(1)
            Spacer()
            Text(String(format: p < 10 ? "%.1f%%" : "%.0f%%", p)).font(.system(size: 12, weight: .bold)).foregroundColor(Pal.onPrimaryContainer).padding(.horizontal, 8).padding(.vertical, 3).background(Pal.primaryContainer).clipShape(Capsule())
            Button { buy(i) } label: {
                Text("Купить").font(.system(size: 13, weight: .semibold)).foregroundColor(Pal.primary).padding(.horizontal, 12).frame(height: 32).overlay(Capsule().stroke(Pal.primary.opacity(0.5), lineWidth: 1.2))
            }.buttonStyle(.plain).disabled(busy)
        }.padding(.horizontal, 16).padding(.vertical, 7)
    }

    /// The wheel gives a random variant for the price of the cheapest one.
    private func spin() {
        wheelWin = nil; wheelOn = true; busy = true; note = ""
        Task {
            do {
                let r = try await API.post("/api/market/gifts/\(c.s("id"))/buy", [:])
                let g = r.o("gift") ?? [:]
                let nm = (g.o("model") ?? [:]).s("name")
                wheelWin = Swift.max(0, models.firstIndex { text($0, 0) == nm } ?? 0)
            } catch { wheelOn = false; note = error.localizedDescription }
            busy = false
        }
    }

    private func buy(_ model: Int?) {
        busy = true; note = ""
        Task {
            do {
                var body: J = [:]
                if let m = model { body["model"] = m }
                _ = try await API.post("/api/market/gifts/\(c.s("id"))/buy", body)
                await st.refresh(); dismiss()
            } catch { note = error.localizedDescription }
            busy = false
        }
    }
}

struct ListingPage: View {
    @EnvironmentObject var st: Store
    @Environment(\.dismiss) private var dismiss
    let g: J
    @State private var busy = false
    @State private var note = ""
    var body: some View {
        let price = (g.o("listing") ?? [:]).d("price")
        let seller = g.o("seller")?.s("name") ?? ""
        AppPage(title: g.s("name")) {
            GiftCard(g: g).frame(width: 200).padding(.top, 8)
            Text("\(g.s("name")) #\(g.i("number"))").font(.system(size: 22, weight: .heavy)).foregroundColor(Pal.onSurface)
            if !seller.isEmpty { Text("Продавец: " + seller).foregroundColor(Pal.onVariant) }
            Button { buy() } label: {
                Text(busy ? "…" : "Купить за \(money(price)) ISK").font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onPrimary).frame(maxWidth: .infinity).frame(height: 50)
                    .background(Pal.primary).clipShape(Capsule())
            }.disabled(busy).padding(.horizontal, 20)
            if !note.isEmpty { Text(note).font(.system(size: 14, weight: .semibold)).foregroundColor(Pal.error) }
        }
    }
    private func buy() {
        busy = true; note = ""
        Task {
            do { _ = try await API.post("/api/market/gifts/\(g.s("id"))/resell-buy"); await st.refresh(); dismiss() }
            catch { note = error.localizedDescription }
            busy = false
        }
    }
}

struct NewCoinPage: View {
    @EnvironmentObject var st: Store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var sym = ""
    @State private var supply = "1000000"
    @State private var price = "1"
    @State private var busy = false
    @State private var note = ""

    private var supN: Int { Int(supply) ?? 0 }
    private var prN: Double { Double(price.replacingOccurrences(of: ",", with: ".")) ?? 0 }
    private var valid: Bool { name.trimmingCharacters(in: .whitespaces).count >= 2 && sym.count >= 2 && supN >= 100 && supN <= 1_000_000_000 && prN >= 0.01 && prN <= 100_000 }

    var body: some View {
        AppPage(title: "Новая монета", action: busy ? "…" : "Создать за 100 ISK", actionDisabled: busy || !valid, onAction: { create() }) {
            HStack(spacing: 14) {
                Text(String((sym.isEmpty ? "+" : sym).prefix(2))).font(.system(size: 26, weight: .heavy)).foregroundColor(Pal.onPrimary).frame(width: 72, height: 72).background(Pal.primary).clipShape(Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(name.isEmpty ? "Название монеты" : name).font(.system(size: 18, weight: .bold)).foregroundColor(Pal.onPrimaryContainer).lineLimit(1)
                    Text((sym.isEmpty ? "СИМВОЛ" : sym) + " · " + (prN > 0 ? fmtP(prN) : "0") + " ISK").font(.system(size: 14)).foregroundColor(Pal.onPrimaryContainer.opacity(0.8))
                }
                Spacer()
            }.padding(16).background(Pal.primaryContainer).clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous)).padding(.horizontal, 16)
            FSection(title: "Название") { TextField("Название", text: Binding(get: { name }, set: { name = String($0.prefix(40)) })).font(.system(size: 17)).padding(16) }
            FSection(title: "Символ (2–6 знаков)") {
                TextField("СИМВОЛ", text: Binding(get: { sym }, set: { sym = String($0.uppercased().filter { $0.isLetter || $0.isNumber }.prefix(6)) })).textInputAutocapitalization(.characters).autocorrectionDisabled().font(.system(size: 17)).padding(16)
            }
            FSection(title: "Выпуск (от 100 до 1 млрд)") { TextField("1000000", text: Binding(get: { supply }, set: { supply = String($0.filter(\.isNumber).prefix(10)) })).keyboardType(.numberPad).font(.system(size: 17)).padding(16) }
            FSection(title: "Цена, ISK") { TextField("1", text: $price).keyboardType(.decimalPad).font(.system(size: 17)).padding(16) }
            if !note.isEmpty { Text(note).foregroundColor(Pal.error).font(.footnote).padding(.horizontal, 24) }
        }
    }

    private func create() {
        busy = true; note = ""
        Task {
            do {
                _ = try await API.post("/api/market/coins", ["name": name.trimmingCharacters(in: .whitespaces), "symbol": sym, "supply": supN, "price": prN, "logo": ""])
                await st.refresh(); dismiss()
            } catch { note = error.localizedDescription }
            busy = false
        }
    }
}
