import SwiftUI

/// Mining: tap the coin to mine it (energy-limited); boosters raise the yield per tap.
struct MiningPage: View {
    @EnvironmentObject var st: Store
    @Environment(\.dismiss) private var dismiss
    @State private var v: J = [:]
    @State private var queued = 0
    @State private var flushTask: Task<Void, Never>?
    @State private var error = ""
    @State private var loaded = false

    private var tap: Double { v.d("tap") }
    private var maxEnergy: Int { max(1, v.i("maxEnergy")) }
    private var energy: Int { max(0, min(maxEnergy, v.i("energy") - queued)) }
    private var pending: Double { v.d("pending") + Double(queued) * tap }
    private var coin: J? { v.o("coin") }
    private var secondsPerEnergy: Int { let r = v.d("regen"); return r > 0 ? max(1, Int((1 / r).rounded())) : 2 }
    private var miners: [J] { v.a("miners") }

    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: "Майнинг", back: { dismiss() })
            ScrollView {
                VStack(spacing: 12) {
                    coinPicker
                    energyCard
                    tapButton
                    Text("+\(fmt(tap)) за тап · энергия +1 каждые \(secondsPerEnergy) с").font(.system(size: 13)).foregroundColor(Pal.onVariant)
                    pendingCard
                    boosters
                    if !error.isEmpty { Text(error).foregroundColor(Pal.error).font(.footnote).padding(.horizontal, 20) }
                }.padding(.top, 8).padding(.bottom, 40)
            }
            .refreshable { await reload() }
        }
        .background(PageBackground()).toolbar(.hidden, for: .navigationBar)
        .onAppear { st.depth += 1 }.onDisappear { st.depth = max(0, st.depth - 1) }
        .task { await reload() }
    }

    // MARK: pieces
    private var coinPicker: some View {
        Menu {
            ForEach(v.a("coins").map(Box.init)) { c in
                Button(c.j.s("symbol") + " · " + c.j.s("name")) { act("/coin", ["coinId": c.id]) }
            }
        } label: {
            HStack(spacing: 14) {
                Text(String((coin?.s("symbol") ?? "?").prefix(2))).font(.system(size: 17, weight: .bold)).foregroundColor(.white)
                    .frame(width: 48, height: 48).background(Color(hex: (coin?.s("color") ?? "").isEmpty ? "6D4FE0" : (coin?.s("color") ?? ""))).clipShape(Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(coin?.s("name") ?? "Монета не выбрана").font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onSurface)
                    Text(coin == nil ? "Выберите, что добывать" : coin!.s("symbol")).font(.system(size: 14)).foregroundColor(Pal.onVariant)
                }
                Spacer()
                Text("Сменить").font(.system(size: 15, weight: .semibold)).foregroundColor(Pal.primary)
            }.padding(14).card(RoundedRectangle(cornerRadius: 24, style: .continuous)).padding(.horizontal, 14)
        }
    }

    private var energyCard: some View {
        VStack(spacing: 8) {
            HStack { Text("Энергия").foregroundColor(Pal.onVariant); Spacer(); Text("\(energy) / \(maxEnergy)").font(.system(size: 16, weight: .bold)).foregroundColor(Pal.onSurface) }.font(.system(size: 15))
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Pal.onSurface.opacity(0.12))
                    Capsule().fill(Pal.primary).frame(width: g.size.width * CGFloat(Double(energy) / Double(maxEnergy)))
                }
            }.frame(height: 10)
        }.padding(16).card(RoundedRectangle(cornerRadius: 24, style: .continuous)).padding(.horizontal, 14)
    }

    private var tapButton: some View {
        Button(action: hit) {
            ZStack {
                Circle().fill(LinearGradient(colors: [Color(hex: "9D84FF"), Pal.primary], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .shadow(color: Pal.primary.opacity(0.45), radius: 18, y: 8)
                Text(coin?.s("symbol") ?? "?").font(.system(size: 52, weight: .heavy)).foregroundColor(.white).minimumScaleFactor(0.5).padding(24)
            }.frame(width: 220, height: 220)
        }
        .buttonStyle(TapStyle()).accessibilityIdentifier("mine-tap")
        .disabled(coin == nil || energy < 1)
        .padding(.vertical, 8)
    }

    private var pendingCard: some View {
        VStack(spacing: 10) {
            Text("Накоплено").foregroundColor(Pal.onVariant)
            Text(fmt(pending) + " " + (coin?.s("symbol") ?? "")).font(.system(size: 34, weight: .bold)).foregroundColor(Pal.onSurface).minimumScaleFactor(0.6).lineLimit(1)
            Button { act("/claim", [:]) } label: {
                Text("Вывести в кошелёк").font(.system(size: 17, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 50)
                    .background(pending > 0 ? Pal.primary : Pal.primary.opacity(0.4)).foregroundColor(Pal.onPrimary).clipShape(Capsule())
            }.disabled(pending <= 0).buttonStyle(BounceStyle())
            Text("Всего добыто: \(fmt(v.d("total"))) · в кошельке: \(fmt(v.d("held")))").font(.system(size: 13)).foregroundColor(Pal.onVariant)
        }.padding(16).frame(maxWidth: .infinity).card(RoundedRectangle(cornerRadius: 24, style: .continuous)).padding(.horizontal, 14)
    }

    private var boosters: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Усилители · \(miners.count)/\(v.i("maxMiners"))").font(.system(size: 17, weight: .bold)).foregroundColor(Pal.onSurface).padding(16)
            ForEach(Array(miners.enumerated()), id: \.offset) { i, m in
                Divider().padding(.leading, 16)
                HStack(spacing: 12) {
                    Image(systemName: "bolt.fill").foregroundColor(Pal.onPrimaryContainer).frame(width: 40, height: 40).background(Pal.primaryContainer).clipShape(Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Усилитель \(i + 1) · ур. \(m.i("level"))").font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.onSurface)
                        Text("+\(fmt(m.d("tap"))) за тап").font(.system(size: 13)).foregroundColor(Pal.onVariant)
                    }
                    Spacer()
                    Button { act("/upgrade", ["minerId": m.s("id")]) } label: {
                        Text("Улучшить · \(m.i("upCost")) ISK").font(.system(size: 13, weight: .bold)).padding(.horizontal, 12).frame(height: 34)
                            .background(Pal.primaryContainer).foregroundColor(Pal.onPrimaryContainer).clipShape(Capsule())
                    }.buttonStyle(.plain)
                }.padding(.horizontal, 16).padding(.vertical, 10)
            }
            Divider().padding(.leading, 16)
            Button { act("/buy", [:]) } label: {
                HStack { Image(systemName: "plus.circle.fill"); Text("Новый усилитель · \(v.i("minerPrice")) ISK"); Spacer() }
                    .font(.system(size: 16, weight: .semibold)).foregroundColor(miners.count >= v.i("maxMiners") ? Pal.onVariant : Pal.primary).padding(16)
            }.disabled(miners.count >= v.i("maxMiners") && v.i("maxMiners") > 0)
        }.card(RoundedRectangle(cornerRadius: 24, style: .continuous)).padding(.horizontal, 14)
    }

    // MARK: logic
    private func fmt(_ d: Double) -> String {
        let f = NumberFormatter(); f.locale = Locale(identifier: "ru_RU"); f.maximumFractionDigits = d < 1 ? 4 : 2; f.minimumFractionDigits = 0
        return f.string(from: NSNumber(value: d.isFinite ? d : 0)) ?? "0"
    }

    private func reload() async {
        if Store.demo { v = Demo.mining; loaded = true; return }
        do { v = try await API.get("/api/mining"); queued = 0; error = "" } catch { self.error = error.localizedDescription }
        loaded = true
    }

    private func act(_ path: String, _ body: J) {
        if Store.demo { return }
        Task {
            await flush()
            do { v = try await API.post("/api/mining" + path, body); queued = 0; error = "" } catch { self.error = error.localizedDescription }
        }
    }

    private func hit() {
        guard energy >= 1 else { return }
        queued += 1
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        flushTask?.cancel()
        if queued >= 40 { Task { await flush() } } else {
            flushTask = Task { try? await Task.sleep(nanoseconds: 1_000_000_000); if !Task.isCancelled { await flush() } }
        }
    }

    private func flush() async {
        let n = queued
        guard n > 0, !Store.demo else { return }
        do {
            let d = try await API.post("/api/mining/tap", ["n": n])
            queued = max(0, queued - n)
            v = d
        } catch { self.error = error.localizedDescription }
    }
}

struct TapStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.94 : 1).animation(.spring(response: 0.25, dampingFraction: 0.5), value: configuration.isPressed)
    }
}
