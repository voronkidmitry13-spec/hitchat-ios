import SwiftUI

// MARK: - gift picture: backdrop gradient, ring of pattern symbols, the model; alive like on Android

private let giftRings: [(x: Double, y: Double, s: Double, a: Double)] = {
    var out: [(Double, Double, Double, Double)] = []
    let rs: [(Int, Double, Double, Double)] = [(8, 0.31, 0.105, 0.55), (12, 0.405, 0.085, 0.36), (17, 0.475, 0.07, 0.22)]
    for (k, r) in rs.enumerated() {
        for i in 0..<r.0 { let t = Double(i) / Double(r.0) * .pi * 2 + Double(k) * 0.45; out.append((0.5 + cos(t) * r.1, 0.5 + sin(t) * r.1, r.2, r.3)) }
    }
    return out
}()

struct GiftArt: View {
    let g: J
    var body: some View {
        let b = g.o("backdrop") ?? [:], m = g.o("model") ?? [:], y = g.o("symbol") ?? [:]
        let c1 = b.s("c1").isEmpty ? (g.s("bg").isEmpty ? "6750A4" : g.s("bg")) : b.s("c1"), c2 = b.s("c2").isEmpty ? "2B2140" : b.s("c2")
        let tint = b.s("pc").isEmpty ? Color.white : Color(hex: b.s("pc"))
        let symImg = y.s("img"), symEmoji = y.s("emoji"), modImg = m.s("img"), modEmoji = m.s("emoji").isEmpty ? "🎁" : m.s("emoji")
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height, mn = min(w, h), wide = w / max(h, 1) > 1.2
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { tl in
                let ph = (tl.date.timeIntervalSinceReferenceDate / 4.4).truncatingRemainder(dividingBy: 1)
                let tau = Double.pi * 2
                ZStack {
                    RadialGradient(colors: [Color(hex: c1), Color(hex: c2)], center: .center, startRadius: 0, endRadius: max(w, h) * 0.75)
                    if !symImg.isEmpty || !symEmoji.isEmpty {
                        ForEach(0..<giftRings.count, id: \.self) { i in
                            let p = giftRings[i], sz = mn * p.s * 1.25
                            let k = 0.5 + 0.5 * sin(ph * tau + Double(i) * 0.9)
                            Group {
                                if !symImg.isEmpty, let u = API.url(symImg) { CImage(url: u) { im in im.resizable().renderingMode(.template).scaledToFit().foregroundColor(tint) } placeholder: { Color.clear } }
                                else { Text(symEmoji).font(.system(size: sz * 0.8)) }
                            }
                            .frame(width: sz, height: sz).opacity(p.a * (0.45 + 0.55 * k)).scaleEffect(0.9 + 0.16 * k)
                            .position(x: w * p.x, y: h * p.y)
                        }
                    }
                    Group {
                        if !modImg.isEmpty, let u = API.url(modImg) { CImage(url: u) { im in im.resizable().scaledToFit() } placeholder: { Color.clear } }
                        else { Text(modEmoji).font(.system(size: mn * 0.45)) }
                    }
                    .frame(width: modImg.isEmpty ? nil : (wide ? h * 0.86 : mn * 0.62), height: modImg.isEmpty ? nil : (wide ? h * 0.86 : mn * 0.62))
                    .offset(y: -CGFloat(sin(ph * tau)) * h * 0.03).rotationEffect(.degrees(sin(ph * tau + 0.8) * 3))
                    let x = ph * 2.6 - 0.8
                    LinearGradient(colors: [.clear, Color.white.opacity(0.26), .clear], startPoint: UnitPoint(x: x, y: 0), endPoint: UnitPoint(x: x + 0.4, y: 0.4)).allowsHitTesting(false)
                }
                .frame(width: w, height: h).clipped()
            }
        }
    }
}

// MARK: - gift card inside a chat (like Android: 190 pt tile + pill under it)

struct GiftMessageCard: View {
    let m: J
    let mine: Bool
    var onTap: (J) -> Void
    var body: some View {
        let g = (m["gift"] as? J) ?? [:]
        let offer = m["offer"] is J
        let who = offer ? (mine ? "Вы предложили цену" : "Вам предложили цену") : (mine ? "Вы отправили подарок" : "Вам подарили подарок")
        VStack(spacing: 8) {
            VStack(spacing: 0) {
                GiftArt(g: g).aspectRatio(1, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                Text(g.s("name").isEmpty ? "Подарок" : g.s("name")).font(.system(size: 16, weight: .heavy)).foregroundColor(Pal.onSurface).lineLimit(1).padding(.top, 8)
                if g.i("number") > 0 { Text("#\(g.i("number"))" + (g.i("supply") > 0 ? " из \(g.i("supply"))" : "")).font(.system(size: 12, weight: .semibold)).foregroundColor(Pal.primary) }
            }
            .padding(10).frame(width: 190).background(Pal.containerHigh).clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .onTapGesture { onTap(g) }
            Text("🎁 " + who).font(.system(size: 13, weight: .semibold)).foregroundColor(Pal.onPrimaryContainer).lineLimit(1).padding(.horizontal, 12).padding(.vertical, 5).background(Pal.primaryContainer).clipShape(Capsule())
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }
}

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

    var ownerName = ""
    var fresh = false

    var body: some View {
        let b = g.o("backdrop") ?? [:], m = g.o("model") ?? [:], y = g.o("symbol") ?? [:]
        let lp = listPrice
        let supply = g.i("supply"), num = g.i("number")
        ScrollView {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                GiftArt(g: g).aspectRatio(1.6, contentMode: .fit).frame(maxHeight: 270)
                HStack {
                    if fresh { Text("Новый подарок").font(.system(size: 13, weight: .bold)).foregroundColor(.white).padding(.horizontal, 12).padding(.vertical, 5).background(Color.black.opacity(0.4)).clipShape(Capsule()) }
                    Spacer()
                    Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 16, weight: .bold)).foregroundColor(.white).frame(width: 40, height: 40).background(Color.black.opacity(0.4)).clipShape(Circle()) }
                }.padding(14)
            }
            VStack(spacing: 14) {
                (Text(g.s("name")) + (num > 0 ? Text("  #\(num)").foregroundColor(Pal.primary) : Text(""))).font(.system(size: 22, weight: .heavy)).foregroundColor(Pal.onSurface).multilineTextAlignment(.center).padding(.top, 12)
                if supply > 0 { Text("\(money(Double(num))) из \(money(Double(supply)))").font(.system(size: 15, weight: .semibold)).foregroundColor(Pal.onVariant).padding(.top, -10) }
                if own {
                    HStack(spacing: 10) {
                        tile("Передать", "paperplane.fill", panel == "transfer", lp == nil) { panel = panel == "transfer" ? "" : "transfer"; input = "" }
                        tile(g.b("pinned") ? "Снять" : "Носить", "rosette", g.b("pinned"), lp == nil) {
                            act("/api/market/gifts/\(g.s("id"))/pin", ["pinned": !g.b("pinned")], g.b("pinned") ? "Подарок скрыт из профиля" : "Подарок показывается в профиле")
                        }
                        if lp != nil { tile("Снять с продажи", "xmark", true, true) { act("/api/market/gifts/\(g.s("id"))/list", ["price": NSNull()], "Подарок снят с продажи") } }
                        else { tile("Продать", "diamond.fill", panel == "sell", true) { panel = panel == "sell" ? "" : "sell"; input = "" } }
                    }
                    if let p = lp {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("На маркете за \(isk(p)) ISK").font(.system(size: 16, weight: .semibold))
                            Text("После комиссии \(Int(fee * 100))% вы получите \(isk(p * (1 - fee))) ISK").font(.system(size: 13)).opacity(0.85)
                        }.foregroundColor(Pal.onPrimaryContainer).frame(maxWidth: .infinity, alignment: .leading).padding(14).background(Pal.primaryContainer).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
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
                        }
                        if panel == "sell" {
                            Text("Комиссия маркета \(Int(fee * 100))%" + (Double(input).map { " · вы получите \(isk($0 * (1 - fee))) ISK" } ?? "")).font(.system(size: 13)).foregroundColor(Pal.onVariant).frame(maxWidth: .infinity, alignment: .leading)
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
                    }
                    if panel == "offer" {
                        HStack(spacing: 8) {
                            TextField("Ваша цена, ISK (ниже \(isk(p)))", text: $input).keyboardType(.numberPad).padding(.horizontal, 16).frame(height: 54).background(Pal.container).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            Button { offer() } label: {
                                Text("Отправить").font(.system(size: 15, weight: .semibold)).foregroundColor(Pal.onPrimaryContainer).padding(.horizontal, 14).frame(height: 54).background(Pal.primaryContainer).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                            }.disabled(input.isEmpty || busy)
                        }
                        Text("Предложение придёт продавцу в личный чат. Если он согласится, подарок будет куплен за вашу цену.").font(.system(size: 13)).foregroundColor(Pal.onVariant).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                if !note.isEmpty { Text(note).font(.system(size: 14, weight: .semibold)).foregroundColor(Pal.primary) }
                VStack(spacing: 0) {
                    if !b.s("name").isEmpty || !y.s("name").isEmpty {
                        row("Владелец", false) { Text(ownerName.isEmpty ? "—" : "@" + ownerName).fontWeight(.semibold).lineLimit(1) }
                        row("Модель", false) { glyph(m.s("emoji"), m.s("img")); Text(m.s("name")).fontWeight(.semibold).lineLimit(1); chip(m.d("pct")) }
                        row("Фон", false) { Text(b.s("name")).fontWeight(.semibold).lineLimit(1); chip(b.d("pct")) }
                        row("Узор", false) { glyph(y.s("emoji"), y.s("img")); Text(y.s("name")).fontWeight(.semibold).lineLimit(1); chip(y.d("pct")) }
                        row("Выпуск", lp == nil) { Text("\(money(Double(num))) из \(money(Double(supply)))").fontWeight(.semibold) }
                    } else {
                        row("Название", num <= 0 && lp == nil) { Text(g.s("name")).fontWeight(.semibold) }
                        if num > 0 { row("Номер", lp == nil) { Text("#\(num)").fontWeight(.semibold) } }
                    }
                    if let p = lp { row("Цена на маркете", true) { Text("\(isk(p)) ISK").fontWeight(.semibold) } }
                }.padding(.horizontal, 14).background(Pal.container).clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                Spacer(minLength: 20)
            }.padding(.horizontal, 20)
        }
        }
        .background(Pal.surface.ignoresSafeArea())
        .task { if let d = try? await API.get("/api/market") { fee = d.d("giftFee") > 0 ? d.d("giftFee") : 0.05 } }
    }

    @ViewBuilder private func glyph(_ emoji: String, _ img: String) -> some View {
        if !img.isEmpty, let u = API.url(img) { CImage(url: u) { i in i.resizable().scaledToFit() } placeholder: { Color.clear }.frame(width: 24, height: 24) }
        else if !emoji.isEmpty { Text(emoji).font(.system(size: 19)) }
    }
    @ViewBuilder private func chip(_ p: Double) -> some View {
        if p > 0 { Text((p == p.rounded() ? "\(Int(p))" : "\(p)") + "%").font(.system(size: 11.5, weight: .bold)).foregroundColor(Pal.onPrimaryContainer).padding(.horizontal, 8).padding(.vertical, 3).background(Pal.primaryContainer).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous)) }
    }
    private func row<C: View>(_ k: String, _ last: Bool, @ViewBuilder _ v: () -> C) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) { Text(k).foregroundColor(Pal.onVariant); Spacer(minLength: 8); v().foregroundColor(Pal.onSurface) }.padding(.vertical, 11)
            if !last { Divider().opacity(0.5) }
        }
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

}
