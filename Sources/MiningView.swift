import SwiftUI

struct MiningView: View {
    @State private var v: J = [:]
    @State private var queued = 0
    @State private var floats: [Float] = []
    @State private var flushTask: Task<Void, Never>?
    @State private var error = ""

    private var tap: Double { v.d("tap") }
    private var energy: Int { max(0, Int(v.d("energy").rounded(.down)) - queued) }
    private var pending: Double { v.d("pending") + Double(queued) * tap }
    private var coin: J? { v.o("coin") }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    Menu {
                        ForEach(v.a("coins").map(Box.init)) { c in
                            Button(c.j.s("symbol") + " · " + c.j.s("name")) { act("/coin", ["coinId": c.id]) }
                        }
                    } label: {
                        HStack {
                            Image(systemName: "bitcoinsign.circle.fill")
                            Text(coin.map { $0.s("symbol") + " · " + $0.s("name") } ?? "Выберите монету")
                            Spacer(); Image(systemName: "chevron.up.chevron.down").font(.caption)
                        }.padding(14).background(Color(.secondarySystemBackground)).cornerRadius(16)
                    }

                    VStack(spacing: 6) {
                        HStack { Text("Энергия"); Spacer(); Text("\(energy) / \(v.i("maxEnergy"))").bold() }.font(.subheadline)
                        ProgressView(value: Double(energy), total: Double(max(1, v.i("maxEnergy")))).tint(.brand)
                    }

                    Button(action: hit) {
                        ZStack {
                            Circle().fill(LinearGradient(colors: [Color(hex: "8C6BFF"), Color.brand], startPoint: .topLeading, endPoint: .bottomTrailing))
                                .shadow(color: Color.brand.opacity(0.5), radius: 18, y: 8)
                            Text(coin?.s("symbol") ?? "?").font(.system(size: 54, weight: .heavy)).foregroundColor(.white)
                        }.frame(width: 230, height: 230)
                    }
                    .buttonStyle(TapStyle())
                    .disabled(coin == nil || energy < 1)
                    .padding(.vertical, 6)

                    Text("+\(fmt(tap)) за тап · энергия +1 каждые \(Int(max(1, (1 / max(0.01, v.d("regen")).rounded())))) с")
                        .font(.footnote).foregroundColor(.secondary)

                    VStack(spacing: 8) {
                        Text("Накоплено").foregroundColor(.secondary)
                        Text(fmt(pending) + " " + (coin?.s("symbol") ?? "")).font(.system(size: 34, weight: .bold))
                        Button { act("/claim", [:]) } label: {
                            Text("Вывести в кошелёк").font(.headline).frame(maxWidth: .infinity).padding(14)
                                .background(Color.brand).foregroundColor(.white).cornerRadius(16)
                        }.disabled(pending <= 0)
                    }.padding(16).frame(maxWidth: .infinity).background(Color(.secondarySystemBackground)).cornerRadius(22)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Усилители \(v.a("miners").count)/\(v.i("maxMiners"))").font(.headline)
                        ForEach(Array(v.a("miners").enumerated()), id: \.offset) { i, m in
                            HStack {
                                Text("Усилитель \(i + 1) · ур. \(m.i("level"))")
                                Spacer()
                                Text("+\(fmt(m.d("tap"))) за тап").foregroundColor(.secondary).font(.footnote)
                            }.padding(12).background(Color(.secondarySystemBackground)).cornerRadius(14)
                        }
                    }
                    if !error.isEmpty { Text(error).foregroundColor(.red).font(.footnote) }
                }.padding(16)
            }
            .navigationTitle("Майнинг")
            .task { await reload() }
            .refreshable { await reload() }
        }
    }

    private func fmt(_ d: Double) -> String {
        let f = NumberFormatter(); f.locale = Locale(identifier: "ru_RU"); f.maximumFractionDigits = d < 1 ? 4 : 2; f.minimumFractionDigits = 0
        return f.string(from: NSNumber(value: d)) ?? "\(d)"
    }

    private func reload() async {
        do { v = try await API.get("/api/mining"); queued = 0 } catch { self.error = error.localizedDescription }
    }

    private func act(_ path: String, _ body: J) {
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
        guard n > 0 else { return }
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

struct ProfileView: View {
    @EnvironmentObject var st: Store
    @State private var confirm = false
    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        AvatarView(url: st.me.s("avatar"), initials: initialsOf(st.me.s("name")), color: st.me.s("color"), size: 64)
                        VStack(alignment: .leading) {
                            Text(st.me.s("name")).font(.title3.bold())
                            if !st.me.s("username").isEmpty { Text("@" + st.me.s("username")).foregroundColor(.secondary) }
                            Text(st.me.s("email")).font(.footnote).foregroundColor(.secondary)
                        }
                    }.padding(.vertical, 6)
                }
                Section {
                    Link(destination: API.base) { Label("Открыть hitchat.fun", systemImage: "globe") }
                }
                Section {
                    Button(role: .destructive) { confirm = true } label: { Label("Выйти", systemImage: "rectangle.portrait.and.arrow.right") }
                }
                Section { Text("hitchat для iOS · 1.0").font(.footnote).foregroundColor(.secondary) }
            }
            .navigationTitle("Профиль")
            .confirmationDialog("Выйти из аккаунта?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Выйти", role: .destructive) { Task { await st.logout() } }
            }
        }
    }
}
