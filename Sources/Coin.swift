import SwiftUI

// MARK: - trade maths (the same as on Android; the server rounds the same way)

struct CoinInfo {
    let id: String, symbol: String, name: String
    let price: Double, held: Double, supply: Double, reserve: Double, pool: Double
    let system: Bool, mine: Bool

    init(_ j: J) {
        id = j.s("id"); symbol = j.s("symbol"); name = j.s("name"); price = j.d("price"); held = j.d("held"); supply = j.d("supply")
        reserve = (j["reserve"] is NSNull || j["reserve"] == nil) ? -1 : j.d("reserve")
        pool = (j["pool"] is NSNull || j["pool"] == nil) ? -1 : j.d("pool")
        system = j.b("system"); mine = j.b("mine")
    }

    /// (cost in ISK, new price, price impact)
    func quote(_ a: Double, buy: Bool) -> (Double, Double, Double) {
        if system || supply <= 0 { return (a * price, price, 0) }
        let imp = min(0.05, a / supply)
        let raw = buy ? price * (1 + imp) : max(0.01, price * (1 - imp))
        let np = Double(String(format: "%.5g", raw)) ?? raw
        return ((a * (price + np) / 2 * 1e4).rounded() / 1e4, np, np / price - 1)
    }
    func fee(_ cost: Double) -> Double { (system || mine) ? 0 : (cost * 0.05 * 1e4).rounded() / 1e4 }

    func maxTrade(buy: Bool, balance: Double) -> Double {
        var hi = buy ? ((system || reserve < 0) ? balance / price : min(reserve, balance / price)) : held
        if hi <= 0 { return 0 }
        func ok(_ a: Double) -> Bool {
            let q = quote(a, buy: buy).0
            return buy ? q + fee(q) <= balance + 1e-9 : (system || pool < 0 || q <= pool + 1e-9)
        }
        if ok(hi) { return (hi * 1e6).rounded(.down) / 1e6 }
        var lo = 0.0
        for _ in 0..<40 { let mid = (lo + hi) / 2; if ok(mid) { lo = mid } else { hi = mid } }
        return (lo * 1e6).rounded(.down) / 1e6
    }
}

private let upColor = Color(hex: "16A34A")
private let downColor = Color(hex: "DC2626")

// MARK: - chart you can touch: a finger shows the price at that moment

struct ScrubChart: View {
    let vals: [Double]
    let times: [Double]
    let range: String
    let up: Bool
    @State private var touch: CGFloat? = nil

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let lo = vals.min() ?? 0, hi = vals.max() ?? 1, rng = hi - lo == 0 ? 1 : hi - lo
            let col = up ? upColor : downColor
            let pts: [CGPoint] = vals.enumerated().map { i, v in CGPoint(x: w * CGFloat(i) / CGFloat(max(1, vals.count - 1)), y: h * CGFloat(0.08 + 0.84 * (1 - (v - lo) / rng))) }
            ZStack(alignment: .topLeading) {
                Canvas { ctx, size in
                    guard pts.count > 1 else { return }
                    var line = Path(); line.move(to: pts[0]); for p in pts.dropFirst() { line.addLine(to: p) }
                    var area = line; area.addLine(to: CGPoint(x: size.width, y: size.height)); area.addLine(to: CGPoint(x: 0, y: size.height)); area.closeSubpath()
                    ctx.fill(area, with: .linearGradient(Gradient(colors: [col.opacity(0.3), .clear]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
                    ctx.stroke(line, with: .color(col), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    if let t = touch, !pts.isEmpty {
                        let i = idx(t, w), p = pts[i]
                        var v = Path(); v.move(to: CGPoint(x: p.x, y: 0)); v.addLine(to: CGPoint(x: p.x, y: size.height))
                        ctx.stroke(v, with: .color(col.opacity(0.55)), lineWidth: 1.5)
                        ctx.fill(Path(ellipseIn: CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14)), with: .color(.white))
                        ctx.fill(Path(ellipseIn: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10)), with: .color(col))
                    }
                }
                if let t = touch, vals.count > 1 {
                    let i = idx(t, w)
                    VStack(spacing: 1) {
                        Text(priceText(vals[i]) + " ISK").font(.system(size: 13, weight: .bold))
                        if i < times.count { Text(timeLabel(times[i])).font(.system(size: 11)).opacity(0.8) }
                    }
                    .foregroundColor(Pal.surface).padding(.horizontal, 10).padding(.vertical, 5).background(Pal.onSurface).clipShape(RoundedRectangle(cornerRadius: 12))
                    .offset(x: min(max(0, pts[i].x - 50), max(0, w - 100)), y: 0)
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in touch = v.location.x }.onEnded { _ in touch = nil })
        }
    }

    private func idx(_ x: CGFloat, _ w: CGFloat) -> Int { max(0, min(vals.count - 1, Int((x / max(1, w) * CGFloat(vals.count - 1)).rounded()))) }
    private func timeLabel(_ ms: Double) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "ru_RU"); f.dateFormat = range == "7d" ? "d MMM, HH:mm" : "HH:mm"
        return f.string(from: Date(timeIntervalSince1970: ms / 1000))
    }
}

// MARK: - coin screen

struct CoinDetail: View {
    @Environment(\.dismiss) private var dismiss
    let coin: J
    @State private var live: J? = nil
    @State private var all: [J] = []
    @State private var balance = 0.0
    @State private var range = "24h"
    @State private var pts: [Double] = []
    @State private var times: [Double] = []
    @State private var change = 0.0
    @State private var hi = 0.0
    @State private var lo = 0.0
    @State private var trade: Bool? = nil     // true buy / false sell
    @State private var swap = false

    private var c: CoinInfo { CoinInfo(live ?? coin) }
    private var cj: J { live ?? coin }
    private let ranges = [("1h", "1Ч"), ("24h", "24Ч"), ("7d", "7Д")]

    var body: some View {
        let c = self.c
        VStack(spacing: 0) {
            AppPage(title: c.name.isEmpty ? coin.s("symbol") : c.name) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        CoinIconView(c: cj, size: 52)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(c.name).font(.system(size: 22, weight: .bold)).foregroundColor(Pal.onSurface)
                            Text(c.symbol).foregroundColor(Pal.onVariant)
                        }
                    }.padding(.horizontal, 16)
                    Text(fmtP(c.price) + " ISK").font(.system(size: 34, weight: .bold)).foregroundColor(Pal.onSurface).padding(.horizontal, 16)
                    Text(String(format: "%+.2f%%", change)).font(.system(size: 15, weight: .semibold)).foregroundColor(change >= 0 ? upColor : downColor).padding(.horizontal, 16)
                    ScrubChart(vals: pts, times: times, range: range, up: change >= 0).frame(height: 220).padding(8).background(Pal.container).clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous)).padding(.horizontal, 16)
                    HStack(spacing: 0) {
                        ForEach(ranges, id: \.0) { k, t in
                            Button { range = k; Task { await loadChart() } } label: {
                                Text(t).font(.system(size: 14, weight: .semibold)).foregroundColor(range == k ? Pal.onPrimaryContainer : Pal.onVariant)
                                    .frame(maxWidth: .infinity).frame(height: 38).background(range == k ? Pal.primaryContainer : Color.clear).clipShape(Capsule())
                            }.buttonStyle(.plain)
                        }
                    }.padding(3).background(Pal.container).clipShape(Capsule()).padding(.horizontal, 16)
                    HStack(spacing: 8) { stat("Максимум", fmtP(hi)); stat("Минимум", fmtP(lo)) }.padding(.horizontal, 16)
                    HStack(spacing: 8) { stat("У вас", fmtAmt(c.held) + " " + c.symbol); stat("Стоимость", fmtP(c.held * c.price) + " ISK") }.padding(.horizontal, 16)
                    Spacer().frame(height: 90)
                }
            }
            .overlay(alignment: .bottom) { bar(c) }
        }
        .task { await loop() }
        .fullScreenCover(item: Binding(get: { trade.map { BoolBox(v: $0) } }, set: { if $0 == nil { trade = nil } }), onDismiss: { Task { await refresh() } }) { b in TradePage(coin: c, buy: b.v, balance: balance) }
        .fullScreenCover(isPresented: $swap, onDismiss: { Task { await refresh() } }) { SwapPage(from: c, coins: all.map { CoinInfo($0) }) }
    }

    private func stat(_ l: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(l).font(.system(size: 12)).foregroundColor(Pal.onVariant)
            Text(v).font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.onSurface).lineLimit(1)
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).padding(.vertical, 10).background(Pal.container).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    @ViewBuilder private func bar(_ c: CoinInfo) -> some View {
        let canBuy = c.system || c.reserve < 0 || c.reserve > 1e-6
        let canSell = c.held > 1e-9 && (c.system || c.pool < 0 || c.pool >= 0.01)
        VStack(spacing: 6) {
            if !canBuy && !canSell {
                Text(c.held > 0 ? "В пуле монеты пока нет ISK, продать сейчас нельзя." : "Монеты закончились, купить сейчас нельзя.").font(.system(size: 14)).foregroundColor(Pal.onVariant).multilineTextAlignment(.center)
            } else {
                HStack(spacing: 10) {
                    if canBuy { pill("Купить", Pal.primary, Pal.onPrimary) { trade = true } }
                    if canSell { pill("Продать", downColor, .white) { trade = false } }
                    if c.held > 1e-9 { pill("Обмен", Pal.primaryContainer, Pal.onPrimaryContainer) { swap = true } }
                }
            }
        }.padding(.horizontal, 16).padding(.vertical, 10).background(.ultraThinMaterial)
    }

    private func pill(_ t: String, _ bg: Color, _ fg: Color, _ a: @escaping () -> Void) -> some View {
        Button(action: a) { Text(t).font(.system(size: 17, weight: .bold)).foregroundColor(fg).frame(maxWidth: .infinity).frame(height: 54).background(bg).clipShape(Capsule()) }.buttonStyle(.plain)
    }

    private func loop() async {
        while !Task.isCancelled { await refresh(); try? await Task.sleep(nanoseconds: 6_000_000_000) }
    }
    private func refresh() async {
        if let d = try? await API.get("/api/coins") {
            balance = d.d("balance"); all = d.a("coins"); if let m = all.first(where: { $0.s("id") == coin.s("id") }) { live = m }
        }
        await loadChart()
    }
    private func loadChart() async {
        if let d = try? await API.get("/api/coins/\(coin.s("id"))/chart?range=\(range)"), let p = d["points"] as? [[Any]] {
            func num(_ x: Any) -> Double { (x as? NSNumber)?.doubleValue ?? 0 }
            pts = p.map { $0.count > 1 ? num($0[1]) : 0 }; times = p.map { $0.count > 0 ? num($0[0]) : 0 }
            change = d.d("change"); hi = d.d("high"); lo = d.d("low")
        }
    }
}

struct BoolBox: Identifiable { let v: Bool; var id: String { v ? "buy" : "sell" } }

// MARK: - buy / sell

struct TradePage: View {
    @Environment(\.dismiss) private var dismiss
    let coin: CoinInfo
    let buy: Bool
    let balance: Double
    @State private var amount = ""
    @State private var busy = false
    @State private var msg = ""

    private var amt: Double { Double(amount.replacingOccurrences(of: ",", with: ".")) ?? 0 }

    var body: some View {
        let q = coin.quote(amt, buy: buy)
        let cost = q.0, fee = coin.fee(cost)
        let problem: String = {
            if amt <= 0 { return "" }
            if cost < 0.01 { return "Минимальная сумма — 0,01 ISK" }
            if buy && cost + fee > balance + 1e-9 { return "Недостаточно ISK (нужно \(fmtP(cost + fee)) с комиссией)" }
            if !buy && amt > coin.held + 1e-9 { return "Недостаточно монет" }
            if buy && !coin.system && coin.reserve >= 0 && amt > coin.reserve + 1e-9 { return "В продаже только \(fmtAmt(coin.reserve)) \(coin.symbol)" }
            if !buy && !coin.system && coin.pool >= 0 && cost > coin.pool + 1e-9 { return "В пуле монеты пока \(fmtP(coin.pool)) ISK: продайте меньше" }
            return ""
        }()
        return AppPage(title: (buy ? "Купить " : "Продать ") + coin.symbol) {
            VStack(spacing: 12) {
                HStack {
                    TextField("0", text: $amount).keyboardType(.decimalPad).font(.system(size: 26, weight: .bold))
                    Text(coin.symbol).font(.system(size: 18, weight: .semibold)).foregroundColor(Pal.onVariant)
                }.padding(.horizontal, 18).frame(height: 62).background(Pal.container).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        chip(buy ? "Максимум" : "Всё") { let a = coin.maxTrade(buy: buy, balance: balance); amount = a > 0 ? fmtAmt(a) : "" }
                        if buy {
                            ForEach([10.0, 50.0, 100.0, 500.0], id: \.self) { v in
                                chip("\(Int(v)) ISK") { let a = min((v / coin.price * 1e6).rounded(.down) / 1e6, coin.maxTrade(buy: true, balance: balance)); amount = a > 0 ? fmtAmt(a) : "" }
                            }
                        } else {
                            ForEach([0.25, 0.5, 0.75], id: \.self) { v in
                                chip("\(Int(v * 100))%") { let a = (coin.maxTrade(buy: false, balance: balance) * v * 1e6).rounded(.down) / 1e6; amount = a > 0 ? fmtAmt(a) : "" }
                            }
                        }
                    }
                }
                if amt > 0 {
                    row(buy ? "Вы заплатите" : "Вы получите", fmtP(buy ? cost + fee : cost) + " ISK", bold: true)
                    if buy && fee > 0 { Text("В том числе комиссия создателю 5%: \(fmtP(fee)) ISK").font(.system(size: 12)).foregroundColor(Pal.onVariant).frame(maxWidth: .infinity, alignment: .leading) }
                    if q.2 != 0 { Text(String(format: "Цена после сделки %@ (%+.2f%%)", fmtP(q.1), q.2 * 100)).font(.system(size: 12)).foregroundColor(q.2 > 0 ? upColor : downColor).frame(maxWidth: .infinity, alignment: .leading) }
                    if !problem.isEmpty { Text(problem).font(.system(size: 13, weight: .semibold)).foregroundColor(Pal.error).frame(maxWidth: .infinity, alignment: .leading) }
                } else {
                    Text("Доступно: " + (buy ? fmtP(balance) + " ISK" : fmtAmt(coin.held) + " " + coin.symbol)).font(.system(size: 13)).foregroundColor(Pal.onVariant).frame(maxWidth: .infinity, alignment: .leading)
                }
                if !msg.isEmpty { Text(msg).font(.system(size: 14, weight: .semibold)).foregroundColor(Pal.error) }
                Button { run() } label: {
                    Text(buy ? "Купить" : "Продать").font(.system(size: 17, weight: .bold)).foregroundColor(buy ? Pal.onPrimary : .white).frame(maxWidth: .infinity).frame(height: 54)
                        .background((buy ? Pal.primary : downColor).opacity(amt > 0 && problem.isEmpty && !busy ? 1 : 0.4)).clipShape(Capsule())
                }.disabled(amt <= 0 || !problem.isEmpty || busy)
            }.padding(.horizontal, 16).padding(.top, 8)
        }
    }

    private func chip(_ t: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) { Text(t).font(.system(size: 14, weight: .semibold)).foregroundColor(Pal.onPrimaryContainer).padding(.horizontal, 14).frame(height: 36).background(Pal.primaryContainer).clipShape(Capsule()) }.buttonStyle(.plain)
    }
    private func row(_ l: String, _ v: String, bold: Bool) -> some View {
        HStack { Text(l).foregroundColor(Pal.onVariant); Spacer(); Text(v).font(.system(size: 17, weight: bold ? .heavy : .regular)).foregroundColor(Pal.onSurface) }
    }
    private func run() {
        busy = true; msg = ""
        Task {
            do {
                _ = try await API.post("/api/market/trade", ["coinId": coin.id, "side": buy ? "buy" : "sell", "amount": amt])
                dismiss()
            } catch { msg = error.localizedDescription }
            busy = false
        }
    }
}

// MARK: - swap coin for coin (3 % commission, server quote)

struct SwapPage: View {
    @Environment(\.dismiss) private var dismiss
    let from: CoinInfo
    let coins: [CoinInfo]
    @State private var to: CoinInfo? = nil
    @State private var amount = ""
    @State private var quote: J? = nil
    @State private var err = ""
    @State private var busy = false

    private var others: [CoinInfo] { coins.filter { $0.id != from.id } }
    private var amt: Double { Double(amount.replacingOccurrences(of: ",", with: ".")) ?? 0 }

    var body: some View {
        AppPage(title: "Обмен " + from.symbol) {
            VStack(spacing: 12) {
                if others.isEmpty { Text("Других монет пока нет").foregroundColor(Pal.onVariant).padding(30) }
                else {
                    HStack {
                        TextField("0", text: $amount).keyboardType(.decimalPad).font(.system(size: 26, weight: .bold))
                        Text(from.symbol).font(.system(size: 18, weight: .semibold)).foregroundColor(Pal.onVariant)
                    }.padding(.horizontal, 18).frame(height: 62).background(Pal.container).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach([(0.25, "25%"), (0.5, "50%"), (0.75, "75%"), (1.0, "Всё")], id: \.0) { v, t in
                                Button { amount = fmtAmt((from.held * v * 1e6).rounded(.down) / 1e6) } label: {
                                    Text(t).font(.system(size: 14, weight: .semibold)).foregroundColor(Pal.onPrimaryContainer).padding(.horizontal, 14).frame(height: 36).background(Pal.primaryContainer).clipShape(Capsule())
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                    Text("Получить").font(.system(size: 13)).foregroundColor(Pal.onVariant).frame(maxWidth: .infinity, alignment: .leading)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(others, id: \.id) { o in
                                Button { to = o } label: {
                                    Text(o.symbol).font(.system(size: 14, weight: .semibold)).foregroundColor(to?.id == o.id ? Pal.onPrimary : Pal.onSurface).padding(.horizontal, 14).frame(height: 36)
                                        .background(to?.id == o.id ? Pal.primary : Pal.container).clipShape(Capsule())
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                    if let q = quote {
                        HStack { Text("Вы получите").foregroundColor(Pal.onVariant); Spacer(); Text(fmtAmt(q.d("amountB")) + " " + q.s("toSymbol")).font(.system(size: 17, weight: .heavy)).foregroundColor(Pal.onSurface) }
                        Text("Комиссия обмена 3%: \(fmtP(q.d("fee"))) ISK · стоимость \(fmtP(q.d("net"))) ISK").font(.system(size: 12)).foregroundColor(Pal.onVariant).frame(maxWidth: .infinity, alignment: .leading)
                    } else if !err.isEmpty { Text(err).font(.system(size: 13, weight: .semibold)).foregroundColor(Pal.error).frame(maxWidth: .infinity, alignment: .leading) }
                    else { Text("Доступно: \(fmtAmt(from.held)) \(from.symbol)").font(.system(size: 13)).foregroundColor(Pal.onVariant).frame(maxWidth: .infinity, alignment: .leading) }
                    Button { run() } label: {
                        Text("Обменять").font(.system(size: 17, weight: .bold)).foregroundColor(Pal.onPrimary).frame(maxWidth: .infinity).frame(height: 54)
                            .background(Pal.primary.opacity(quote != nil && amt > 0 && amt <= from.held + 1e-9 && !busy ? 1 : 0.4)).clipShape(Capsule())
                    }.disabled(quote == nil || amt <= 0 || amt > from.held + 1e-9 || busy)
                }
            }.padding(.horizontal, 16).padding(.top, 8)
        }
        .onAppear { if to == nil { to = others.first } }
        .task(id: "\(amt)|\(to?.id ?? "")") {
            quote = nil; err = ""
            guard amt > 0, let t = to else { return }
            try? await Task.sleep(nanoseconds: 250_000_000)
            if Task.isCancelled { return }
            do { quote = try await API.post("/api/market/swap", ["fromId": from.id, "toId": t.id, "amount": amt, "dry": true]).o("quote") }
            catch { err = error.localizedDescription }
        }
    }

    private func run() {
        guard let t = to else { return }
        busy = true
        Task {
            do { _ = try await API.post("/api/market/swap", ["fromId": from.id, "toId": t.id, "amount": amt]); dismiss() }
            catch { err = error.localizedDescription }
            busy = false
        }
    }
}
