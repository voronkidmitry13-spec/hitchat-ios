import SwiftUI

struct LineChart: View {
    let values: [Double]
    var color: Color = Pal.primary
    var body: some View {
        Canvas { g, size in
            guard values.count > 1, let lo = values.min(), let hi = values.max() else { return }
            let span = max(hi - lo, 0.000001)
            var line = Path()
            for (i, v) in values.enumerated() {
                let x = size.width * CGFloat(i) / CGFloat(values.count - 1)
                let y = size.height - size.height * CGFloat((v - lo) / span) * 0.9 - size.height * 0.05
                if i == 0 { line.move(to: CGPoint(x: x, y: y)) } else { line.addLine(to: CGPoint(x: x, y: y)) }
            }
            var fill = line
            fill.addLine(to: CGPoint(x: size.width, y: size.height)); fill.addLine(to: CGPoint(x: 0, y: size.height)); fill.closeSubpath()
            g.fill(fill, with: .color(color.opacity(0.14)))
            g.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
        }
    }
}

func priceText(_ p: Double) -> String { p >= 100 ? String(format: "%.2f", p) : p >= 1 ? String(format: "%.3f", p) : String(format: "%.5f", p) }

struct CoinsPage: View {
    @State private var coins: [J] = []
    @State private var balance = 0.0
    @State private var loaded = false
    @State private var sel: J? = nil
    var body: some View {
        SubPage(title: "Монеты сообщества") {
            VStack(spacing: 4) {
                Text("Баланс").foregroundColor(Pal.onVariant)
                Text(String(format: "%.2f ISK", balance)).font(.system(size: 34, weight: .bold)).foregroundColor(Pal.onSurface)
            }.frame(maxWidth: .infinity).padding(.vertical, 20).card(RoundedRectangle(cornerRadius: 28, style: .continuous)).padding(.horizontal, 14)
            SectionCard {
                if loaded && coins.isEmpty { Text("Монет пока нет").foregroundColor(Pal.onVariant).padding(18) }
                ForEach(coins.map(Box.init)) { c in
                    Button { sel = c.j } label: {
                        HStack(spacing: 12) {
                            Text(String(c.j.s("symbol").prefix(2))).font(.system(size: 15, weight: .bold)).foregroundColor(.white)
                                .frame(width: 44, height: 44).background(Color(hex: c.j.s("color").isEmpty ? "6D4FE0" : c.j.s("color"))).clipShape(Circle())
                            VStack(alignment: .leading) { Text(c.j.s("name")).font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onSurface); Text(c.j.s("symbol")).font(.system(size: 13)).foregroundColor(Pal.onVariant) }
                            Spacer()
                            LineChart(values: ((c.j["spark"] as? [Double]) ?? []), color: c.j.d("change24") >= 0 ? Color(hex: "22B573") : Pal.error).frame(width: 70, height: 30)
                            VStack(alignment: .trailing) {
                                Text(priceText(c.j.d("price"))).font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.onSurface)
                                Text(String(format: "%+.2f%%", c.j.d("change24"))).font(.system(size: 12, weight: .semibold)).foregroundColor(c.j.d("change24") >= 0 ? Color(hex: "22B573") : Pal.error)
                            }
                        }.padding(.horizontal, 16).padding(.vertical, 10)
                    }.buttonStyle(.plain)
                }
            }
        }
        .task { await load() }
        .sheet(item: Binding(get: { sel.map { Box(j: $0) } }, set: { if $0 == nil { sel = nil; Task { await load() } } })) { b in NavigationStack { CoinDetail(coin: b.j) } }
    }
    private func load() async {
        if let d = try? await API.get("/api/coins") { coins = d.a("coins"); balance = d.d("balance") }
        loaded = true
    }
}

struct CoinDetail: View {
    @Environment(\.dismiss) private var dismiss
    let coin: J
    @State private var range = "24h"
    @State private var pts: [Double] = []
    @State private var amount = ""
    @State private var msg = ""
    @State private var busy = false
    private let ranges = ["24h", "7d", "30d"]

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                Text(coin.s("name")).font(.system(size: 26, weight: .bold)).foregroundColor(Pal.onSurface).padding(.top, 14)
                Text(priceText(coin.d("price")) + " ISK").font(.system(size: 34, weight: .bold)).foregroundColor(Pal.primary)
                LineChart(values: pts).frame(height: 190).padding(.horizontal, 16)
                HStack(spacing: 8) {
                    ForEach(ranges, id: \.self) { r in
                        Button { range = r; Task { await loadChart() } } label: {
                            Text(r).font(.system(size: 14, weight: .semibold)).padding(.horizontal, 14).padding(.vertical, 7)
                                .background(range == r ? Pal.primary : Pal.containerHigh).foregroundColor(range == r ? Pal.onPrimary : Pal.onSurface).clipShape(Capsule())
                        }
                    }
                }
                SectionCard {
                    VStack(spacing: 12) {
                        TextField("Количество \(coin.s("symbol"))", text: $amount).keyboardType(.decimalPad).padding(14).background(Pal.containerHigh).clipShape(RoundedRectangle(cornerRadius: 14))
                        HStack(spacing: 10) {
                            Button { trade("buy") } label: { Text("Купить").font(.system(size: 17, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 48).background(Color(hex: "22B573")).foregroundColor(.white).clipShape(Capsule()) }
                            Button { trade("sell") } label: { Text("Продать").font(.system(size: 17, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 48).background(Pal.error).foregroundColor(Pal.surface).clipShape(Capsule()) }
                        }.disabled(busy)
                        if !msg.isEmpty { Text(msg).font(.footnote).foregroundColor(Pal.onVariant) }
                    }.padding(16)
                }
            }
        }
        .background(PageBackground())
        .navigationTitle(coin.s("symbol")).navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } } }
        .task { await loadChart() }
    }

    private func loadChart() async {
        if let d = try? await API.get("/api/coins/\(coin.s("id"))/chart?range=\(range)"), let p = d["points"] as? [[Any]] {
            pts = p.compactMap { $0.count > 1 ? (($0[1] as? Double) ?? Double(($0[1] as? Int) ?? 0)) : nil }
        }
    }

    private func trade(_ side: String) {
        let a = Double(amount.replacingOccurrences(of: ",", with: ".")) ?? 0
        guard a > 0 else { msg = "Введите количество"; return }
        busy = true; msg = ""
        Task {
            do { _ = try await API.post("/api/market/trade", ["coinId": coin.s("id"), "amount": a, "side": side]); msg = side == "buy" ? "Куплено" : "Продано"; amount = ""; await loadChart() }
            catch { msg = error.localizedDescription }
            busy = false
        }
    }
}

/// A collectible gift: backdrop gradient, model picture (or emoji), name and number.
struct GiftCard: View {
    let g: J
    var body: some View {
        let b = g.o("backdrop") ?? [:], m = g.o("model") ?? [:]
        let c1 = b.s("c1").isEmpty ? g.s("bg") : b.s("c1"), c2 = b.s("c2").isEmpty ? "2B2140" : b.s("c2")
        VStack(spacing: 6) {
            ZStack {
                LinearGradient(colors: [Color(hex: c1.isEmpty ? "6750A4" : c1), Color(hex: c2)], startPoint: .topLeading, endPoint: .bottomTrailing)
                if !m.s("img").isEmpty, let u = API.url(m.s("img")) { AsyncImage(url: u) { i in i.resizable().scaledToFit() } placeholder: { ProgressView().tint(.white) }.padding(14) }
                else { Text(m.s("emoji").isEmpty ? "🎁" : m.s("emoji")).font(.system(size: 52)) }
                if g.b("pinned") { Image(systemName: "pin.fill").font(.system(size: 11)).foregroundColor(.white).padding(6).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing) }
            }.frame(height: 104).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            VStack(spacing: 1) {
                Text(g.s("name")).font(.system(size: 13, weight: .bold)).foregroundColor(Pal.onSurface).lineLimit(1)
                Text("#\(g.i("number"))" + (g.i("supply") > 0 ? " из \(g.i("supply"))" : "")).font(.system(size: 11)).foregroundColor(Pal.onVariant)
            }
        }
    }
}

/// One wallet like in the Android app: balance, the coin market, your gifts and the history.
struct WalletPage: View {
    @EnvironmentObject var st: Store
    @State private var market: J = [:]
    @State private var coins: [J] = []
    @State private var sel: J? = nil
    @State private var loaded = false

    private var balance: Double { (market.o("wallet") ?? [:]).d("balance") }
    private var holdings: [String: Double] { ((market.o("wallet") ?? [:])["holdings"] as? [String: Double]) ?? [:] }
    private var inCoins: Double { coins.reduce(0) { $0 + (holdings[$1.s("id")] ?? 0) * $1.d("price") } }
    private var gifts: [J] { market.a("myGifts") }
    private var history: [J] { Array(((market.o("wallet") ?? [:]).a("history")).prefix(15)) }

    var body: some View {
        SubPage(title: "Кошелёк") {
            VStack(alignment: .leading, spacing: 4) {
                Text("БАЛАНС").font(.system(size: 12, weight: .bold)).foregroundColor(Pal.onPrimaryContainer)
                Text(String(format: "%.2f ISK", balance)).font(.system(size: 38, weight: .heavy)).foregroundColor(Pal.onPrimaryContainer).minimumScaleFactor(0.6).lineLimit(1)
                if inCoins > 0 { Text(String(format: "В монетах: %.2f ISK", inCoins)).font(.system(size: 14)).foregroundColor(Pal.onPrimaryContainer.opacity(0.8)) }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(20).background(Pal.primaryContainer).clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous)).padding(.horizontal, 14)

            SectionLabel("Рынок монет")
            SectionCard {
                if loaded && coins.isEmpty { Text("Монет пока нет").foregroundColor(Pal.onVariant).padding(18) }
                ForEach(coins.map(Box.init)) { c in
                    Button { sel = c.j } label: {
                        HStack(spacing: 12) {
                            Text(String(c.j.s("symbol").prefix(2))).font(.system(size: 15, weight: .bold)).foregroundColor(.white)
                                .frame(width: 44, height: 44).background(Color(hex: c.j.s("color").isEmpty ? "6D4FE0" : c.j.s("color"))).clipShape(Circle())
                            VStack(alignment: .leading, spacing: 2) {
                                Text(c.j.s("name")).font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onSurface)
                                Text((holdings[c.id] ?? 0) > 0 ? "У вас: \(trimmed(holdings[c.id] ?? 0)) \(c.j.s("symbol"))" : c.j.s("symbol")).font(.system(size: 13)).foregroundColor(Pal.onVariant)
                            }
                            Spacer()
                            LineChart(values: ((c.j["spark"] as? [Double]) ?? []), color: c.j.d("change24") >= 0 ? Color(hex: "22B573") : Pal.error).frame(width: 64, height: 28)
                            VStack(alignment: .trailing) {
                                Text(priceText(c.j.d("price"))).font(.system(size: 15, weight: .semibold)).foregroundColor(Pal.onSurface)
                                Text(String(format: "%@%.2f%%", c.j.d("change24") >= 0 ? "▲ " : "▼ ", abs(c.j.d("change24")))).font(.system(size: 12, weight: .semibold)).foregroundColor(c.j.d("change24") >= 0 ? Color(hex: "22B573") : Pal.error)
                            }
                        }.padding(.horizontal, 16).padding(.vertical, 10)
                    }.buttonStyle(.plain)
                }
            }

            SectionLabel("Мои подарки")
            if gifts.isEmpty {
                SectionCard { Text("Подарков пока нет").foregroundColor(Pal.onVariant).padding(18).frame(maxWidth: .infinity, alignment: .leading) }
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                    ForEach(gifts.map(Box.init)) { g in GiftCard(g: g.j) }
                }.padding(.horizontal, 14)
            }

            if !history.isEmpty {
                SectionLabel("История")
                SectionCard {
                    ForEach(history.map(Box.init)) { h in
                        HStack {
                            Image(systemName: h.j.s("type") == "buy" ? "arrow.down.circle.fill" : "arrow.up.circle.fill").foregroundColor(h.j.s("type") == "buy" ? Pal.primary : Color(hex: "22B573")).font(.system(size: 24))
                            VStack(alignment: .leading) {
                                Text((h.j.s("type") == "buy" ? "Покупка " : "Продажа ") + h.j.s("symbol")).font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.onSurface)
                                Text(ago(h.j.s("createdAt"))).font(.system(size: 12)).foregroundColor(Pal.onVariant)
                            }
                            Spacer()
                            Text(String(format: "%@%.2f ISK", h.j.s("type") == "buy" ? "−" : "+", h.j.d("total"))).font(.system(size: 15, weight: .semibold)).foregroundColor(Pal.onSurface)
                        }.padding(.horizontal, 16).padding(.vertical, 8)
                    }
                }
            }
        }
        .task { await load() }
        .sheet(item: Binding(get: { sel.map { Box(j: $0) } }, set: { if $0 == nil { sel = nil; Task { await load() } } })) { b in NavigationStack { CoinDetail(coin: b.j) } }
    }

    private func trimmed(_ d: Double) -> String { String(format: "%.4f", d).replacingOccurrences(of: "0+$", with: "", options: .regularExpression).replacingOccurrences(of: "\\.$", with: "", options: .regularExpression) }

    private func load() async {
        if Store.demo { loaded = true; return }
        if let m = try? await API.get("/api/market") { market = m }
        if let c = try? await API.get("/api/coins") { coins = c.a("coins") }
        loaded = true
    }
}
