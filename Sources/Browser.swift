import SwiftUI
import WebKit

/// Links open inside the app (own browser window) instead of Safari.
enum InAppBrowser {
    static func open(_ url: URL) {
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { UIApplication.shared.open(url, options: [:], completionHandler: nil); return }
        guard var top = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first?.rootViewController else { return }
        while let p = top.presentedViewController { top = p }
        let vc = UIHostingController(rootView: BrowserView(url: url, close: { [weak top] in top?.presentedViewController?.dismiss(animated: true) }))
        vc.modalPresentationStyle = .fullScreen
        top.present(vc, animated: true)
    }
}

/// The openURL environment of the whole app: web links go to the in-app browser, tel:/mailto: stay with the system.
let inAppOpenURL = OpenURLAction { url in
    if ["http", "https"].contains(url.scheme?.lowercased() ?? "") { InAppBrowser.open(url); return .handled }
    return .systemAction
}

final class WebState: ObservableObject {
    @Published var title = ""
    @Published var progress = 0.0
    @Published var canBack = false
    @Published var canForward = false
    @Published var current: URL? = nil
    weak var web: WKWebView?
}

struct BrowserView: View {
    let url: URL
    var close: () -> Void
    @StateObject private var s = WebState()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button { close() } label: { Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onSurface).frame(width: 40, height: 40).glass(Circle()) }
                VStack(alignment: .leading, spacing: 1) {
                    Text(s.title.isEmpty ? (url.host ?? "") : s.title).font(.system(size: 15, weight: .semibold)).foregroundColor(Pal.onSurface).lineLimit(1)
                    Text(s.current?.host ?? url.host ?? "").font(.system(size: 12)).foregroundColor(Pal.onVariant).lineLimit(1)
                }
                Spacer()
                Button { s.web?.goBack() } label: { Image(systemName: "chevron.left").frame(width: 36, height: 40) }.disabled(!s.canBack)
                Button { s.web?.goForward() } label: { Image(systemName: "chevron.right").frame(width: 36, height: 40) }.disabled(!s.canForward)
                Button { s.web?.reload() } label: { Image(systemName: "arrow.clockwise").frame(width: 36, height: 40) }
                ShareLink(item: s.current ?? url) { Image(systemName: "square.and.arrow.up").frame(width: 36, height: 40) }
            }.foregroundColor(Pal.primary).padding(.horizontal, 12).padding(.vertical, 6).background(.ultraThinMaterial)
            if s.progress < 1 { ProgressView(value: s.progress).tint(Pal.primary) }
            WebContainer(url: url, state: s)
        }.background(Pal.pageBg.ignoresSafeArea())
    }
}

struct WebContainer: UIViewRepresentable {
    let url: URL
    let state: WebState

    func makeCoordinator() -> Coord { Coord(state) }
    func makeUIView(context: Context) -> WKWebView {
        let c = WKWebViewConfiguration(); c.allowsInlineMediaPlayback = true
        let w = WKWebView(frame: .zero, configuration: c)
        w.allowsBackForwardNavigationGestures = true
        w.navigationDelegate = context.coordinator
        state.web = w
        context.coordinator.obs = [
            w.observe(\.estimatedProgress) { w, _ in DispatchQueue.main.async { state.progress = w.estimatedProgress } },
            w.observe(\.title) { w, _ in DispatchQueue.main.async { state.title = w.title ?? "" } },
            w.observe(\.canGoBack) { w, _ in DispatchQueue.main.async { state.canBack = w.canGoBack } },
            w.observe(\.canGoForward) { w, _ in DispatchQueue.main.async { state.canForward = w.canGoForward } },
            w.observe(\.url) { w, _ in DispatchQueue.main.async { state.current = w.url } }
        ]
        w.load(URLRequest(url: url))
        return w
    }
    func updateUIView(_ w: WKWebView, context: Context) {}

    final class Coord: NSObject, WKNavigationDelegate {
        let state: WebState
        var obs: [NSKeyValueObservation] = []
        init(_ s: WebState) { state = s }
        func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            // tel:, mailto: and app links leave to the system, everything else stays here
            if let u = a.request.url, let sc = u.scheme?.lowercased(), !["http", "https", "about", "blob", "data"].contains(sc) {
                UIApplication.shared.open(u, options: [:], completionHandler: nil); decisionHandler(.cancel); return
            }
            decisionHandler(.allow)
        }
    }
}
