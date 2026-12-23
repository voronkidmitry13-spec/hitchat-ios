import SwiftUI

/// Connection through the user's own SOCKS5 / HTTP proxy (every request of the app goes through API.session).
final class ProxyCfg: ObservableObject {
    static let shared = ProxyCfg()
    @Published var mode: String          // off | socks5 | http
    @Published var host: String
    @Published var port: String
    @Published var user: String
    @Published var pass: String
    @Published var state = "idle"        // idle | connecting | ok | fail
    @Published var pingMs = -1

    var active: Bool { (mode == "socks5" || mode == "http") && !host.isEmpty && (Int(port) ?? 0) > 0 && (Int(port) ?? 0) < 65536 }

    init() {
        let d = UserDefaults.standard
        mode = d.string(forKey: "px.mode") ?? "off"
        host = d.string(forKey: "px.host") ?? ""
        port = d.string(forKey: "px.port") ?? ""
        user = d.string(forKey: "px.user") ?? ""
        pass = d.string(forKey: "px.pass") ?? ""
        if active { state = "connecting" }
    }

    func configuration() -> URLSessionConfiguration {
        let c = URLSessionConfiguration.default
        if active, let p = Int(port) {
            if mode == "socks5" {
                var dict: [String: Any] = ["SOCKSEnable": 1, "SOCKSProxy": host, "SOCKSPort": p]
                if !user.isEmpty { dict["SOCKSUser"] = user; dict["SOCKSPassword"] = pass }
                c.connectionProxyDictionary = dict
            } else {
                c.connectionProxyDictionary = ["HTTPEnable": 1, "HTTPProxy": host, "HTTPPort": p, "HTTPSEnable": 1, "HTTPSProxy": host, "HTTPSPort": p]
            }
        }
        return c
    }

    func save(mode m: String, host h: String, port p: String, user u: String, pass pw: String) {
        mode = m; host = h.trimmingCharacters(in: .whitespaces); port = p.trimmingCharacters(in: .whitespaces); user = u; pass = pw
        let d = UserDefaults.standard
        d.set(mode, forKey: "px.mode"); d.set(host, forKey: "px.host"); d.set(port, forKey: "px.port"); d.set(user, forKey: "px.user"); d.set(pass, forKey: "px.pass")
        state = active ? "connecting" : "idle"; pingMs = -1
        API.session.invalidateAndCancel()
        API.session = URLSession(configuration: configuration())
    }

    func test() async -> Bool {
        await MainActor.run { state = "connecting"; pingMs = -1 }
        let t = Date()
        var r = URLRequest(url: API.base.appendingPathComponent("api/health"))
        r.timeoutInterval = 12
        var ok = false
        if let (_, resp) = try? await API.session.data(for: r), (resp as? HTTPURLResponse)?.statusCode == 200 { ok = true }
        let ms = Int(Date().timeIntervalSince(t) * 1000)
        await MainActor.run { if ok { pingMs = ms; state = "ok" } else { state = active ? "fail" : "idle" } }
        return ok
    }

    /// t.me/socks?server=..&port=..&user=..&pass=.. or tg://socks?...
    static func parse(_ s: String) -> (String, String, String, String)? {
        guard s.contains("socks"), let q = s.split(separator: "?", maxSplits: 1).dropFirst().first else { return nil }
        var m: [String: String] = [:]
        for kv in q.split(separator: "&") { let p = kv.split(separator: "=", maxSplits: 1); if p.count == 2 { m[String(p[0])] = String(p[1]).removingPercentEncoding ?? String(p[1]) } }
        guard let srv = m["server"] else { return nil }
        return (srv, m["port"] ?? "1080", m["user"] ?? "", m["pass"] ?? "")
    }
}

struct ProxyPage: View {
    @ObservedObject private var px = ProxyCfg.shared
    @State private var mode = "off"
    @State private var host = ""
    @State private var port = ""
    @State private var user = ""
    @State private var pass = ""
    @State private var link = ""
    @State private var busy = false

    private var statusText: String {
        switch px.state {
        case "connecting": return "Подключение прокси…"
        case "ok": return "Прокси работает" + (px.pingMs >= 0 ? " · \(px.pingMs) мс" : "")
        case "fail": return "Прокси не отвечает"
        default: return ""
        }
    }

    var body: some View {
        SubPage(title: "Прокси") {
            SectionCard {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("", selection: $mode) {
                        Text("Выкл").tag("off"); Text("SOCKS5").tag("socks5"); Text("HTTP").tag("http")
                    }.pickerStyle(.segmented)
                    Text(mode == "off" ? "Соединение идёт напрямую." : "Укажите данные своего прокси-сервера. Все запросы приложения пойдут через него.")
                        .font(.system(size: 14)).foregroundColor(Pal.onVariant)
                    if mode != "off" {
                        TextField("Ссылка t.me/socks (необязательно)", text: $link).textFieldStyle(.roundedBorder).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .onChange(of: link) { v in if let p = ProxyCfg.parse(v) { host = p.0; port = p.1; user = p.2; pass = p.3; mode = "socks5" } }
                        TextField("Сервер", text: $host).textFieldStyle(.roundedBorder).textInputAutocapitalization(.never).autocorrectionDisabled()
                        TextField("Порт", text: $port).textFieldStyle(.roundedBorder).keyboardType(.numberPad)
                        TextField("Логин (необязательно)", text: $user).textFieldStyle(.roundedBorder).textInputAutocapitalization(.never).autocorrectionDisabled()
                        SecureField("Пароль (необязательно)", text: $pass).textFieldStyle(.roundedBorder)
                        if mode == "http" { Text("Для HTTP-прокси логин и пароль не поддерживаются.").font(.system(size: 13)).foregroundColor(Pal.onVariant) }
                    }
                    if !statusText.isEmpty { Text(statusText).font(.system(size: 15, weight: .semibold)).foregroundColor(px.state == "fail" ? Pal.error : Pal.primary) }
                    HStack(spacing: 10) {
                        Button { apply(test: true) } label: {
                            Text(mode == "off" ? "Сохранить" : "Подключить").font(.system(size: 16, weight: .bold)).foregroundColor(Pal.onPrimary)
                                .padding(.horizontal, 22).frame(height: 44).background(Pal.primary, in: Capsule())
                        }.buttonStyle(PressStyle()).disabled(busy)
                        if mode != "off" {
                            Button { apply(test: true) } label: {
                                Text("Проверить").font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.primary)
                                    .padding(.horizontal, 22).frame(height: 44).overlay(Capsule().stroke(Pal.primary, lineWidth: 1.5))
                            }.buttonStyle(PressStyle()).disabled(busy)
                        }
                    }
                }.padding(18)
            }
        }
        .onAppear { mode = px.mode; host = px.host; port = px.port; user = px.user; pass = px.pass }
    }

    private func apply(test: Bool) {
        px.save(mode: mode, host: host, port: port, user: user, pass: pass)
        guard test, px.active else { return }
        busy = true
        Task { _ = await px.test(); busy = false }
    }
}
