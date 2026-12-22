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
        .fullScreenCover(item: Binding(get: { sel.map { Box(j: $0) } }, set: { if $0 == nil { sel = nil; Task { await load() } } })) { b in NavigationStack { CoinDetail(coin: b.j) } }
    }
    private func load() async {
        if let d = try? await API.get("/api/coins") { coins = d.a("coins"); balance = d.d("balance") }
        loaded = true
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
                if !m.s("img").isEmpty, let u = API.url(m.s("img")) { CImage(url: u) { i in i.resizable().scaledToFit() } placeholder: { ProgressView().tint(.white) }.padding(14) }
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
