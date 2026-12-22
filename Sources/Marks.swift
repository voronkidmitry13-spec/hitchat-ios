import SwiftUI

/// A user's name with the same identity marks as the apps and the site: the "main" badge before the name,
/// the name emoji (picture or character) after it, the verified tick last.
struct MarkedName: View {
    let name: String
    var badge = false
    var verified = false
    var emoji = ""
    var emojiUrl = ""
    var size: CGFloat = 17

    init(u: J, size: CGFloat = 17, name: String? = nil) {
        self.name = name ?? u.s("name"); badge = u.b("badge"); verified = u.b("verified")
        emoji = u.s("nameEmoji"); emojiUrl = u.s("nameEmojiUrl"); self.size = size
    }
    init(_ title: String, size: CGFloat = 17) { name = title; self.size = size }

    private var m: CGFloat { size * 1.05 }

    var body: some View {
        HStack(spacing: 4) {
            if badge { mark("hitchat-badge.png", round: true) }
            Text(plainCE(name).trimmingCharacters(in: .whitespacesAndNewlines)).lineLimit(1).minimumScaleFactor(0.7).layoutPriority(1)
            if !emojiUrl.isEmpty, let u = API.url(emojiUrl) {
                CImage(url: u) { i in i.resizable().scaledToFit() } placeholder: { Color.clear }.frame(width: m, height: m)
            } else if !emoji.isEmpty && !emoji.hasPrefix(":ce-") { Text(emoji) }
            if verified { mark("hitchat-verified.png", round: false) }
        }
    }

    private func mark(_ file: String, round: Bool) -> some View {
        CImage(url: API.url("/assets/" + file)) { i in i.resizable().scaledToFit() } placeholder: { Color.clear }
            .frame(width: m, height: m).clipShape(Circle())
    }
}

/// The other person of a private chat (carries the marks of the title), or nil for groups and channels.
func peerUser(_ chat: J, me: String) -> J? {
    guard chat.s("type") == "private" else { return nil }
    return chat.a("participants").first { $0.s("id") != me }
}

/// Profile banner: a picture, a GIF or a looping silent video that melts into the page; a blurred copy takes over in the lower part.
struct BannerView: View {
    let banner: String
    let accent: Color
    var height: CGFloat = 200
    /// the page background behind the banner: a video cannot be masked, so it is covered by a slice of this instead
    var pageBg: AnyView? = nil

    /// Opaque down to a, fully transparent from b, smoothstep in between: no visible band or step.
    private func fade(_ a: CGFloat, _ b: CGFloat) -> LinearGradient {
        var st: [Gradient.Stop] = [.init(color: .black, location: 0)]
        for i in 0...12 {
            let t = CGFloat(i) / 12, sm = t * t * (3 - 2 * t)
            st.append(.init(color: Color.black.opacity(Double(1 - sm)), location: a + (b - a) * t))
        }
        st.append(.init(color: .clear, location: 1))
        return LinearGradient(stops: st, startPoint: .top, endPoint: .bottom)
    }

    /// Transparent down to a, fully opaque from b, smoothstep in between.
    private func rise(_ a: CGFloat, _ b: CGFloat) -> LinearGradient {
        var st: [Gradient.Stop] = [.init(color: .clear, location: 0)]
        for i in 0...12 {
            let t = CGFloat(i) / 12, sm = t * t * (3 - 2 * t)
            st.append(.init(color: Color.black.opacity(Double(sm)), location: a + (b - a) * t))
        }
        st.append(.init(color: .black, location: 1))
        return LinearGradient(stops: st, startPoint: .top, endPoint: .bottom)
    }

    /// Invisible at the top, strongest around p, gone again at e.
    private func band(_ a: CGFloat, _ p: CGFloat, _ e: CGFloat) -> LinearGradient {
        var st: [Gradient.Stop] = [.init(color: .clear, location: 0)]
        for i in 0...8 {
            let t = CGFloat(i) / 8, sm = t * t * (3 - 2 * t)
            st.append(.init(color: Color.black.opacity(Double(sm)), location: a + (p - a) * t))
        }
        for i in 1...10 {
            let t = CGFloat(i) / 10, sm = t * t * (3 - 2 * t)
            st.append(.init(color: Color.black.opacity(Double(1 - sm)), location: p + (e - p) * t))
        }
        st.append(.init(color: .clear, location: 1))
        return LinearGradient(stops: st, startPoint: .top, endPoint: .bottom)
    }

    var body: some View {
        GeometryReader { geo in
            let video = isVideoURL(banner)
            ZStack {
                ZStack {
                    LinearGradient(colors: [accent, accent.opacity(0.55), Pal.primary.opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    if !banner.isEmpty, let url = API.url(banner) { media(url, w: geo.size.width) }
                    LinearGradient(stops: [.init(color: .black.opacity(0.28), location: 0), .init(color: .clear, location: 0.38), .init(color: video ? .clear : .black.opacity(0.1), location: 1)], startPoint: .top, endPoint: .bottom)
                }
                .frame(width: geo.size.width, height: height).clipped()
                .mask { if video { Color.black } else { fade(0.34, 0.96) } }
                if !banner.isEmpty, !video, let url = API.url(banner) {
                    media(url, w: geo.size.width).scaleEffect(1.12).blur(radius: 14)
                        .frame(width: geo.size.width, height: height).clipped()
                        .mask(band(0.3, 0.62, 1.0))
                }
                if video, let bg = pageBg {
                    GeometryReader { g in
                        let top = g.frame(in: .global).minY
                        bg.frame(width: UIScreen.main.bounds.width, height: UIScreen.main.bounds.height).offset(y: -top)
                            .frame(width: g.size.width, height: g.size.height, alignment: .top).clipped()
                    }
                    .mask(rise(0.34, 0.97))
                    .allowsHitTesting(false)
                }
            }.frame(width: geo.size.width, height: height)
        }.frame(height: height)
    }

    @ViewBuilder private func media(_ url: URL, w: CGFloat) -> some View {
        if isVideoURL(banner) { BannerLoop(url: url, fade: pageBg == nil).frame(width: w, height: height).clipped() }
        else { CImage(url: url) { i in i.resizable().scaledToFill() } placeholder: { Color.clear }.frame(width: w, height: height).clipped() }
    }
}

import AVFoundation
struct BannerLoop: UIViewRepresentable {
    let url: URL
    var fade = true
    func makeUIView(context: Context) -> LoopView { LoopView(url: url, fade: fade) }
    func updateUIView(_ v: LoopView, context: Context) { v.play() }
    final class LoopView: UIView {
        private let player = AVQueuePlayer(); private var looper: AVPlayerLooper?
        private let fade = CAGradientLayer()
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        init(url: URL, fade useFade: Bool) {
            super.init(frame: .zero)
            let item = AVPlayerItem(url: url); player.isMuted = true
            player.preventsDisplaySleepDuringVideoPlayback = false
            looper = AVPlayerLooper(player: player, templateItem: item)
            let l = layer as! AVPlayerLayer; l.player = player; l.videoGravity = .resizeAspectFill
            // the bottom of the picture melts into the page with the same eased curve as the still banners
            var cols: [CGColor] = [UIColor.black.cgColor], locs: [NSNumber] = [0]
            for i in 0...12 {
                let t = CGFloat(i) / 12, sm = t * t * (3 - 2 * t)
                cols.append(UIColor.black.withAlphaComponent(1 - sm).cgColor); locs.append(NSNumber(value: Double(0.34 + 0.62 * t)))
            }
            cols.append(UIColor.clear.cgColor); locs.append(1)
            fade.colors = cols; fade.locations = locs
            fade.startPoint = CGPoint(x: 0.5, y: 0); fade.endPoint = CGPoint(x: 0.5, y: 1)
            if useFade { l.mask = fade }
            NotificationCenter.default.addObserver(self, selector: #selector(wake), name: UIApplication.didBecomeActiveNotification, object: nil)
            play()
        }
        required init?(coder: NSCoder) { fatalError() }
        override func layoutSubviews() { super.layoutSubviews(); fade.frame = bounds }
        override func didMoveToWindow() { super.didMoveToWindow(); if window != nil { play() } }
        @objc private func wake() { play() }
        func play() { player.isMuted = true; player.play() }
        deinit { player.pause(); NotificationCenter.default.removeObserver(self) }
    }
}
