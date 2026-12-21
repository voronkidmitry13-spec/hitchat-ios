import SwiftUI
import WebKit

func hexOf(_ c: Color) -> String {
    let u = UIColor(c).resolvedColor(with: UITraitCollection.current)
    var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
    u.getRed(&r, green: &g, blue: &b, alpha: &a)
    return String(format: "#%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
}

/// Bot mini-apps: the bot's HTML runs in a WebView and talks to the bot through the same bridge as on Android and the website.
@MainActor
final class MiniAppManager: ObservableObject {
    static let shared = MiniAppManager()
    struct Opened { let botId: String; let title: String; let html: String; let name: String; let url: String; let avatar: String; let color: String }

    @Published var current: Opened? = nil
    @Published var minimized = false
    @Published var titleOverride: String? = nil
    @Published var mainShown = false
    @Published var mainText = ""
    @Published var mainLoading = false
    @Published var reload = 0
    @Published var alertText: String? = nil
    @Published var notice = ""
    weak var web: WKWebView?
    private var confirmReply: ((Bool) -> Void)?
    var confirmIsAlert = true

    func open(botId: String) {
        Task {
            do {
                let x = try await API.get("/api/bot-app/\(botId)")
                guard let app = x.o("app"), !(app.s("html").isEmpty && app.s("url").isEmpty) else { notice = "У бота нет мини-приложения"; return }
                mainShown = false; mainText = ""; mainLoading = false; titleOverride = nil; minimized = false
                current = Opened(botId: botId, title: app.s("title").isEmpty ? "Приложение" : app.s("title"), html: app.s("html"), name: x.s("name"), url: app.s("url"), avatar: x.s("avatar"), color: x.s("color"))
            } catch { notice = error.localizedDescription }
        }
    }

    func close() { current = nil; minimized = false; alertText = nil; web = nil }

    func document(_ o: Opened, me: J) -> String {
        let css = "--hc-bg:\(hexOf(Pal.surface));--hc-text:\(hexOf(Pal.onSurface));--hc-muted:\(hexOf(Pal.onVariant));--hc-card:\(hexOf(Pal.container));--hc-line:\(hexOf(Pal.outline));--hc-accent:\(hexOf(Pal.primary));--hc-on-accent:\(hexOf(Pal.onPrimary));--hc-accent-container:\(hexOf(Pal.primaryContainer));--hc-on-accent-container:\(hexOf(Pal.onPrimaryContainer))"
        let dark = UITraitCollection.current.userInterfaceStyle == .dark
        let initObj: [String: Any] = ["user": ["id": me.s("id"), "name": me.s("name"), "username": me.s("username"), "avatar": me.s("avatar")], "bot": ["id": o.botId, "name": o.name], "theme": dark ? "dark" : "light"]
        let ini = (try? String(data: JSONSerialization.data(withJSONObject: initObj), encoding: .utf8))?.replacingOccurrences(of: "<", with: "\\u003c") ?? "{}"
        return "<!doctype html><html><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\"><meta http-equiv=\"Content-Security-Policy\" content=\"\(MiniAppSDK.csp)\"><style>:root{\(css);color-scheme:\(dark ? "dark" : "light")}\(MiniAppSDK.baseCSS)</style><script>window.__HC_INIT=\(ini);</script><script>\(MiniAppSDK.sdk)</script></head><body>\(o.html)</body></html>"
    }

    /// One JS -> native call.
    func handle(_ msg: String, o: Opened, st: Store) {
        guard let d = msg.data(using: .utf8), let j = try? JSONSerialization.jsonObject(with: d) as? J else { return }
        let id = j.i("i"), m = j.s("m"), data = j["d"]
        func js(_ v: Any?) -> String {
            guard let v = v, !(v is NSNull), let d = try? JSONSerialization.data(withJSONObject: v, options: .fragmentsAllowed), let t = String(data: d, encoding: .utf8) else { return "null" }
            return t
        }
        func reply(_ v: Any?, _ err: String? = nil) {
            web?.evaluateJavaScript("window.__hcReply(\(id),\(js(v)),\(js(err)))", completionHandler: nil)
        }
        Task {
            do {
                switch m {
                case "send":
                    let dd = data as? J ?? [:]
                    var chat = st.chats.first { $0.s("type") == "private" && $0.a("participants").contains { $0.s("id") == o.botId } }?.s("id") ?? ""
                    if chat.isEmpty { chat = try await API.post("/api/bots/start", ["userId": o.botId]).s("chatId") }
                    let r = try await API.post("/api/chats/\(chat)/messages", ["text": "", "appData": dd.s("data")])
                    await st.refresh()
                    if dd.b("close") { try? await Task.sleep(nanoseconds: 150_000_000); close() }
                    reply(["ok": true, "appReply": r["appReply"] ?? NSNull()] as J)
                case "storeGet": reply(try await API.get("/api/bot-app/\(o.botId)/store").o("store") ?? [:])
                case "storeSet": _ = try await API.post("/api/bot-app/\(o.botId)/store", ["store": data ?? [:]]); reply(true)
                case "close": close()
                case "title": titleOverride = String("\(data ?? "")".prefix(40)); reply(true)
                case "alert": alertText = "\(data ?? "")"; confirmIsAlert = true; confirmReply = { _ in reply(true) }
                case "confirm": alertText = "\(data ?? "")"; confirmIsAlert = false; confirmReply = { ok in reply(ok) }
                case "link": if let u = URL(string: "\(data ?? "")"), u.scheme == "https" { UIApplication.shared.open(u, options: [:], completionHandler: nil) }
                case "haptic": UIImpactFeedbackGenerator(style: .light).impactOccurred()
                case "main":
                    let dd = data as? J ?? [:]
                    if dd["text"] != nil { mainText = dd.s("text") }
                    if dd["show"] != nil { mainShown = dd.b("show") }
                    if dd["loading"] != nil { mainLoading = dd.b("loading") }
                    reply(true)
                default: reply(nil, "Неизвестный метод")
                }
            } catch { reply(nil, error.localizedDescription) }
        }
    }

    func answerDialog(_ ok: Bool) { let c = confirmReply; confirmReply = nil; alertText = nil; c?(ok) }
}

struct HCWebView: UIViewRepresentable {
    let o: MiniAppManager.Opened
    let me: J
    let st: Store
    @ObservedObject var mini: MiniAppManager

    func makeCoordinator() -> Coord { Coord(self) }

    final class Coord: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var parent: HCWebView
        init(_ p: HCWebView) { parent = p }
        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
            guard let s = m.body as? String else { return }
            let p = parent
            Task { @MainActor in p.mini.handle(s, o: p.o, st: p.st) }
        }
        func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            // inline mini-apps never navigate away; apps with a url may
            if parent.o.url.isEmpty, a.navigationType == .linkActivated { decisionHandler(.cancel) } else { decisionHandler(.allow) }
        }
    }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        let ucc = WKUserContentController()
        ucc.add(context.coordinator, name: "hc")
        ucc.addUserScript(WKUserScript(source: "window.HCBridge={post:function(m){window.webkit.messageHandlers.hc.postMessage(m)}};", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        cfg.userContentController = ucc
        let w = WKWebView(frame: .zero, configuration: cfg)
        w.isOpaque = false; w.backgroundColor = .clear; w.scrollView.backgroundColor = .clear
        w.navigationDelegate = context.coordinator
        mini.web = w
        if !o.url.isEmpty, let u = URL(string: o.url) { w.load(URLRequest(url: u)) }
        else { w.loadHTMLString(mini.document(o, me: me), baseURL: URL(string: "https://miniapp.invalid/")) }
        return w
    }
    func updateUIView(_ w: WKWebView, context: Context) {}
}

/// The window around a mini-app: logo, title, bot name, three dots, minimise, close. The top is transparent, only the buttons are round.
struct MiniAppHost: View {
    @EnvironmentObject var st: Store
    @ObservedObject var mini = MiniAppManager.shared

    var body: some View {
        if let o = mini.current {
            ZStack {
                if !mini.minimized { PageBackground() }
                VStack(spacing: 0) {
                    header(o)
                    HCWebView(o: o, me: st.me, st: st, mini: mini).id(mini.reload)
                    if mini.mainShown {
                        Button { mini.web?.evaluateJavaScript("window.__hcEvent('main')", completionHandler: nil) } label: {
                            Text(mini.mainText.isEmpty ? "Продолжить" : mini.mainText).font(.system(size: 17, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 50)
                                .background(Pal.primary.opacity(mini.mainLoading ? 0.5 : 1)).foregroundColor(Pal.onPrimary).clipShape(Capsule())
                        }.disabled(mini.mainLoading).padding(14)
                    }
                }
                .frame(maxWidth: mini.minimized ? 1 : .infinity, maxHeight: mini.minimized ? 1 : .infinity).opacity(mini.minimized ? 0 : 1).allowsHitTesting(!mini.minimized)

                if mini.minimized {
                    VStack { Spacer(); HStack { Spacer()
                        HStack(spacing: 0) {
                            Button { mini.minimized = false } label: { Text(mini.titleOverride ?? o.title).font(.system(size: 16, weight: .bold)).foregroundColor(Pal.onPrimaryContainer).lineLimit(1).frame(maxWidth: 170).padding(.leading, 16).padding(.vertical, 12) }
                            Button { mini.close() } label: { Image(systemName: "xmark").foregroundColor(Pal.onPrimaryContainer).frame(width: 44, height: 44) }
                        }.background(Pal.primaryContainer).clipShape(Capsule()).shadow(radius: 8, y: 3).padding(.trailing, 14).padding(.bottom, 100)
                    } }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .alert(mini.alertText ?? "", isPresented: Binding(get: { mini.alertText != nil }, set: { if !$0 { mini.answerDialog(false) } })) {
                Button("OK") { mini.answerDialog(true) }
                if !mini.confirmIsAlert { Button("Отмена", role: .cancel) { mini.answerDialog(false) } }
            }
        }
    }

    private func header(_ o: MiniAppManager.Opened) -> some View {
        HStack(spacing: 10) {
            AvatarView(url: o.avatar, initials: initialsOf(o.name.isEmpty ? o.title : o.name), color: o.color.isEmpty ? "6D4FE0" : o.color, size: 40)
            VStack(alignment: .leading, spacing: 0) {
                Text(mini.titleOverride ?? o.title).font(.system(size: 17, weight: .bold)).foregroundColor(Pal.onSurface).lineLimit(1)
                Text(o.name.isEmpty ? "мини-приложение" : o.name).font(.system(size: 12)).foregroundColor(Pal.onVariant).lineLimit(1)
            }
            Spacer(minLength: 4)
            Menu {
                Button { mini.mainShown = false; mini.reload += 1 } label: { Label("Перезагрузить", systemImage: "arrow.clockwise") }
                Button { mini.minimized = true } label: { Label("Свернуть", systemImage: "chevron.down") }
                Button(role: .destructive) { mini.close() } label: { Label("Закрыть", systemImage: "xmark") }
            } label: { circle("ellipsis") }
            Button { mini.minimized = true } label: { circle("chevron.down") }
            Button { mini.close() } label: { circle("xmark") }
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        // transparent: no bar background, no blur under the buttons
    }

    private func circle(_ icon: String) -> some View {
        Image(systemName: icon).font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.onSurface).frame(width: 40, height: 40).background(Pal.surface.opacity(0.55), in: Circle())
            .overlay(Circle().stroke(Pal.onSurface.opacity(0.08), lineWidth: 0.8))
    }
}
