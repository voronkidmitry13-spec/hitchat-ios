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
            Text(name).lineLimit(1).minimumScaleFactor(0.7)
            if !emojiUrl.isEmpty, let u = API.url(emojiUrl) {
                AsyncImage(url: u) { i in i.resizable().scaledToFit() } placeholder: { Color.clear }.frame(width: m, height: m)
            } else if !emoji.isEmpty && !emoji.hasPrefix(":ce-") { Text(emoji) }
            if verified { mark("hitchat-verified.png", round: false) }
        }
    }

    private func mark(_ file: String, round: Bool) -> some View {
        AsyncImage(url: API.url("/assets/" + file)) { i in i.resizable().scaledToFit() } placeholder: { Color.clear }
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

    var body: some View {
        GeometryReader { geo in
            ZStack {
                LinearGradient(colors: [accent, accent.opacity(0.55), Pal.primary.opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing)
                if !banner.isEmpty, let url = API.url(banner) {
                    media(url, w: geo.size.width)
                    media(url, w: geo.size.width).blur(radius: 18).mask(LinearGradient(stops: [.init(color: .clear, location: 0.22), .init(color: .black, location: 0.55), .init(color: .clear, location: 0.97)], startPoint: .top, endPoint: .bottom))
                }
                LinearGradient(stops: [.init(color: .black.opacity(0.28), location: 0), .init(color: .clear, location: 0.38)], startPoint: .top, endPoint: .bottom)
            }
            .frame(width: geo.size.width, height: height).clipped()
            .overlay(LinearGradient(stops: [.init(color: .clear, location: 0.34), .init(color: Pal.pageBg.opacity(0.35), location: 0.62), .init(color: Pal.pageBg, location: 0.98)], startPoint: .top, endPoint: .bottom))
        }.frame(height: height)
    }

    @ViewBuilder private func media(_ url: URL, w: CGFloat) -> some View {
        if isVideoURL(banner) { BannerLoop(url: url).frame(width: w, height: height).clipped() }
        else { AsyncImage(url: url) { i in i.resizable().scaledToFill() } placeholder: { Color.clear }.frame(width: w, height: height).clipped() }
    }
}

import AVFoundation
struct BannerLoop: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> LoopView { LoopView(url: url) }
    func updateUIView(_ v: LoopView, context: Context) {}
    final class LoopView: UIView {
        private let player = AVQueuePlayer(); private var looper: AVPlayerLooper?
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        init(url: URL) {
            super.init(frame: .zero)
            let item = AVPlayerItem(url: url); player.isMuted = true
            looper = AVPlayerLooper(player: player, templateItem: item)
            let l = layer as! AVPlayerLayer; l.player = player; l.videoGravity = .resizeAspectFill
            player.play()
        }
        required init?(coder: NSCoder) { fatalError() }
        deinit { player.pause() }
    }
}
