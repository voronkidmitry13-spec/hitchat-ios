import SwiftUI
import AVFoundation
import MediaPlayer

@MainActor
final class TrackPlayer: ObservableObject {
    @Published var current: J?
    @Published var playing = false
    @Published var progress: Double = 0
    @Published var position: Double = 0
    @Published var duration: Double = 0
    @Published var queue: [J] = []
    @Published var shuffle = false
    @Published var repeatMode = 0   // 0 off, 1 all, 2 one
    private var player: AVPlayer?
    private var timer: Timer?
    private var endObs: NSObjectProtocol?

    var currentId: String? { current?.s("id") }

    func play(_ t: J, in list: [J]? = nil) {
        if let l = list { queue = l }
        let id = t.s("id")
        if currentId == id, let p = player {
            if playing { p.pause(); playing = false } else { p.play(); playing = true }
            return
        }
        guard let u = API.url(t.s("url")) else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)
        let item = AVPlayerItem(url: u)
        player = AVPlayer(playerItem: item)
        current = t; progress = 0; position = 0; duration = 0; playing = true
        if let o = endObs { NotificationCenter.default.removeObserver(o) }
        endObs = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.ended() }
        }
        player?.play()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let s = self, let p = s.player else { return }
                s.position = p.currentTime().seconds
                if let d = p.currentItem?.duration.seconds, d.isFinite, d > 0 { s.duration = d; s.progress = s.position / d }
            }
        }
        let info: [String: Any] = [MPMediaItemPropertyTitle: t.s("title"), MPMediaItemPropertyArtist: t.s("artist")]
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    func toggle() {
        guard let p = player else { return }
        if playing { p.pause(); playing = false } else { p.play(); playing = true }
    }

    func seek(_ f: Double) {
        guard let p = player, duration > 0 else { return }
        p.seek(to: CMTime(seconds: duration * f, preferredTimescale: 600))
        progress = f
    }

    private func ended() {
        if repeatMode == 2, let c = current { let id = c.s("id"); current = nil; _ = id; play(c); return }
        step(1, auto: true)
    }

    func step(_ d: Int, auto: Bool = false) {
        guard !queue.isEmpty else { playing = false; return }
        let i = queue.firstIndex { $0.s("id") == currentId } ?? 0
        var n = i + d
        if shuffle && queue.count > 1 { n = Int.random(in: 0..<queue.count) }
        if n >= queue.count { if repeatMode == 1 || !auto { n = 0 } else { playing = false; return } }
        if n < 0 { n = queue.count - 1 }
        current = nil
        play(queue[n])
    }

    func stop() { player?.pause(); player = nil; current = nil; playing = false; timer?.invalidate() }
}

enum PL {
    static let style = "pl.style", bg = "pl.bg", queue = "pl.queue", title = "pl.title", slider = "pl.slider", play = "pl.play"
}

struct PlayerOpt: Identifiable {
    let key: String, title: String, def: String
    let values: [(String, String)]
    var id: String { key }
}

let playerOpts: [PlayerOpt] = [
    PlayerOpt(key: PL.style, title: "Стиль плеера", def: "standard", values: [("standard", "Стандартный"), ("vinyl", "Пластинка"), ("big", "Большой")]),
    PlayerOpt(key: PL.bg, title: "Фон плеера", def: "standard", values: [("standard", "Стандартный"), ("blob", "Пятно"), ("blur", "Размытие"), ("dim", "Затемнение"), ("anim", "Анимированный")]),
    PlayerOpt(key: PL.queue, title: "Очередь", def: "normal", values: [("normal", "Обычный"), ("ext", "Расширенный")]),
    PlayerOpt(key: PL.title, title: "Заголовок", def: "left", values: [("left", "Слева"), ("center", "По центру"), ("right", "Справа")]),
    PlayerOpt(key: PL.slider, title: "Ползунок", def: "classic", values: [("classic", "Классический"), ("thin", "Тонкий"), ("smooth", "Плавный"), ("wavy", "Волнистый"), ("flow", "Переливы"), ("wave", "Волновой"), ("live", "Живая волна")]),
    PlayerOpt(key: PL.play, title: "Кнопка воспроизведения", def: "square", values: [("circle", "Круг"), ("square", "Квадрат"), ("clean", "Чистая")])
]

/// The seek bar in seven looks.
struct SeekBar: View {
    let p: Double
    let kind: String
    var playing = false
    var interactive = true
    var onSeek: (Double) -> Void = { _ in }
    var fg: Color = Pal.primary
    var bg: Color = Pal.onSurface.opacity(0.22)
    private var bars: [CGFloat] {
        var r: [CGFloat] = []
        for i in 0..<52 {
            let m: Int = (i * 7919) % 100
            let v: CGFloat = 0.25 + CGFloat(m) / 100.0 * 0.75
            r.append(v)
        }
        return r
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !(playing && (kind == "live" || kind == "flow")))) { tl in
            Canvas { g, size in draw(&g, size, tl.date.timeIntervalSinceReferenceDate) }
        }
        .frame(height: 40)
        .overlay(GeometryReader { geo in
            Color.clear.contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { v in onSeek(min(1, max(0, v.location.x / max(1, geo.size.width)))) })
                .allowsHitTesting(interactive)
        })
    }

    private func draw(_ g: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        let W = size.width, cy = size.height / 2, x = CGFloat(min(1, max(0, p))) * W
        let ph = playing ? t * 3.5 : 0
        func line(_ a: CGFloat, _ b: CGFloat, _ c: Color, _ w: CGFloat) {
            guard b > a else { return }
            var pa = Path(); pa.move(to: CGPoint(x: a, y: cy)); pa.addLine(to: CGPoint(x: b, y: cy))
            g.stroke(pa, with: .color(c), style: StrokeStyle(lineWidth: w, lineCap: .round))
        }
        func wave(_ a: CGFloat, _ b: CGFloat, _ c: Color, _ w: CGFloat, _ amp: CGFloat, _ len: CGFloat, _ phase: Double) {
            var pa = Path(); var xx = a
            pa.move(to: CGPoint(x: a, y: cy + amp * CGFloat(sin(Double(a / len) * 2 * .pi + phase))))
            while xx < b { xx = min(xx + 3, b); pa.addLine(to: CGPoint(x: xx, y: cy + amp * CGFloat(sin(Double(xx / len) * 2 * .pi + phase)))) }
            g.stroke(pa, with: .color(c), style: StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round))
        }
        func bar(_ h: CGFloat, _ w: CGFloat) { line2(x, cy - h / 2, cy + h / 2, w) }
        func line2(_ xx: CGFloat, _ y0: CGFloat, _ y1: CGFloat, _ w: CGFloat) {
            var pa = Path(); pa.move(to: CGPoint(x: xx, y: y0)); pa.addLine(to: CGPoint(x: xx, y: y1))
            g.stroke(pa, with: .color(fg), style: StrokeStyle(lineWidth: w, lineCap: .round))
        }
        func dot(_ r: CGFloat) { g.fill(Path(ellipseIn: CGRect(x: x - r, y: cy - r, width: r * 2, height: r * 2)), with: .color(fg)) }
        switch kind {
        case "thin": line(0, W, bg, 3); line(0, x, fg, 4); dot(8)
        case "smooth": line(0, W, bg, 4); line(0, x, fg, 4); bar(26, 6)
        case "wavy": line(x, W, bg, 3); wave(0, x, fg, 4, 5, 48, 0)
        case "live": line(x, W, bg, 3); wave(0, x, fg, 4, 5, 52, -ph); bar(24, 5)
        case "flow":
            line(0, W, bg, 3); line(0, x, fg, 4)
            for k in 0..<3 {
                var pa = Path(); pa.move(to: CGPoint(x: 0, y: cy)); var xx: CGFloat = 0
                while xx < x { xx = min(xx + 3, x); let a = (9 + 5 * CGFloat(k)) * CGFloat(abs(sin(Double(xx / (60 + 34 * CGFloat(k))) * 2 * .pi + (playing ? ph * Double(k + 1) * 0.6 : Double(k))))); pa.addLine(to: CGPoint(x: xx, y: cy - a)) }
                pa.addLine(to: CGPoint(x: x, y: cy)); pa.closeSubpath()
                g.fill(pa, with: .color(fg.opacity(0.2)))
            }
            dot(8)
        case "wave":
            let n = bars.count, gp = W / CGFloat(n)
            for i in 0..<n {
                let hh = bars[i] * size.height * 0.9, bx = gp * CGFloat(i) + gp / 2
                var pa = Path(); pa.move(to: CGPoint(x: bx, y: cy - hh / 2)); pa.addLine(to: CGPoint(x: bx, y: cy + hh / 2))
                g.stroke(pa, with: .color(bx <= x ? fg : bg), style: StrokeStyle(lineWidth: gp * 0.55, lineCap: .round))
            }
        default: line(0, W, bg, 9); line(0, x, fg, 9)
        }
    }
}

struct MiniPlayer: View {
    @EnvironmentObject var p: TrackPlayer
    var open: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            Button(action: open) {
                HStack(spacing: 12) {
                    CoverThumb(url: p.current?.s("cover") ?? "", size: 44, radius: 12)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(p.current?.s("title") ?? "").font(.system(size: 15, weight: .bold)).foregroundColor(Pal.onSurface).lineLimit(1)
                        Text((p.current?.s("artist") ?? "").isEmpty ? "Без исполнителя" : (p.current?.s("artist") ?? "")).font(.system(size: 13)).foregroundColor(Pal.onVariant).lineLimit(1)
                    }
                    Spacer()
                }
            }.buttonStyle(.plain)
            Button { p.toggle() } label: { Image(systemName: p.playing ? "pause.fill" : "play.fill").font(.system(size: 20)).foregroundColor(Pal.onPrimary).frame(width: 44, height: 44).background(Pal.primary).clipShape(Circle()) }
            Button { p.stop() } label: { Image(systemName: "xmark").font(.system(size: 15, weight: .bold)).foregroundColor(Pal.onVariant).frame(width: 34, height: 44) }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Pal.containerHigh).clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 8, y: 3).padding(.horizontal, 12)
    }
}

struct CoverThumb: View {
    let url: String
    var size: CGFloat = 54
    var radius: CGFloat = 14
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Pal.primary.opacity(0.28))
            if !url.isEmpty, let u = API.url(url) { AsyncImage(url: u) { i in i.resizable().scaledToFill() } placeholder: { Color.clear } }
            else { Image(systemName: "music.note").foregroundColor(Pal.primary).font(.system(size: size * 0.4)) }
        }.frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

struct FullPlayerView: View {
    @EnvironmentObject var p: TrackPlayer
    @Environment(\.dismiss) private var dismiss
    @AppStorage(PL.style) private var style = "standard"
    @AppStorage(PL.bg) private var bg = "standard"
    @AppStorage(PL.queue) private var queueKind = "normal"
    @AppStorage(PL.title) private var titleAlign = "left"
    @AppStorage(PL.slider) private var slider = "classic"
    @AppStorage(PL.play) private var playKind = "square"
    @State private var spin = false

    private var cover: String { p.current?.s("cover") ?? "" }
    private var hue: Double { Double(abs((p.current?.s("id") ?? "x").hashValue % 360)) / 360 }
    private var align: HorizontalAlignment { titleAlign == "center" ? .center : titleAlign == "right" ? .trailing : .leading }
    private var talign: TextAlignment { titleAlign == "center" ? .center : titleAlign == "right" ? .trailing : .leading }
    private var salign: Alignment { titleAlign == "center" ? .center : titleAlign == "right" ? .trailing : .leading }

    var body: some View {
        ZStack {
            backdrop.ignoresSafeArea()
            VStack(spacing: 14) {
                HStack {
                    Button { dismiss() } label: { Image(systemName: "chevron.down").font(.system(size: 22, weight: .semibold)).foregroundColor(Pal.onSurface).frame(width: 44, height: 44) }
                    Spacer()
                    Text("Сейчас играет").font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.onVariant)
                    Spacer()
                    Color.clear.frame(width: 44, height: 44)
                }
                coverView.padding(.top, 4)
                HStack {
                    VStack(alignment: align, spacing: 2) {
                        Text(p.current?.s("title") ?? "").font(.system(size: 24, weight: .bold)).foregroundColor(Pal.onSurface).lineLimit(2).multilineTextAlignment(talign).frame(maxWidth: .infinity, alignment: salign)
                        Text((p.current?.s("artist") ?? "").isEmpty ? "Без исполнителя" : (p.current?.s("artist") ?? "")).font(.system(size: 16)).foregroundColor(Pal.onVariant).lineLimit(1).frame(maxWidth: .infinity, alignment: salign)
                    }
                }.padding(.horizontal, 24)
                VStack(spacing: 2) {
                    SeekBar(p: p.progress, kind: slider, playing: p.playing, onSeek: { p.seek($0) })
                    HStack { Text(fmt(p.position)); Spacer(); Text(fmt(p.duration)) }.font(.system(size: 13)).foregroundColor(Pal.onVariant).padding(.horizontal, 4)
                }.padding(.horizontal, 24)
                controls
                queueView
                Spacer(minLength: 0)
            }.padding(.top, 8)
        }
    }

    private func fmt(_ s: Double) -> String { let v = Int(max(0, s)); return "\(v / 60):" + String(format: "%02d", v % 60) }

    @ViewBuilder private var backdrop: some View {
        switch bg {
        case "blob":
            ZStack { Pal.surface; RadialGradient(colors: [Pal.primary.opacity(0.55), .clear], center: .init(x: 0.5, y: 0.25), startRadius: 0, endRadius: 420) }
        case "blur":
            ZStack {
                Pal.surface
                if let u = API.url(cover), !cover.isEmpty { AsyncImage(url: u) { i in i.resizable().scaledToFill() } placeholder: { Color.clear }.blur(radius: 60).scaleEffect(1.4) }
                else { LinearGradient(colors: [Color(hue: hue, saturation: 0.5, brightness: 0.9), Pal.primary], startPoint: .top, endPoint: .bottom) }
                Pal.surface.opacity(0.5)
            }
        case "dim":
            ZStack {
                Pal.surface
                if let u = API.url(cover), !cover.isEmpty { AsyncImage(url: u) { i in i.resizable().scaledToFill() } placeholder: { Color.clear } }
                else { Color(hue: hue, saturation: 0.4, brightness: 0.8) }
                LinearGradient(colors: [Pal.surface.opacity(0.55), Pal.surface.opacity(0.92)], startPoint: .top, endPoint: .bottom)
            }
        case "anim":
            TimelineView(.animation(minimumInterval: 1.0 / 20)) { tl in
                let t = tl.date.timeIntervalSinceReferenceDate / 9
                let a = 0.5 + 0.35 * sin(t), b = 0.5 + 0.35 * cos(t * 1.3)
                ZStack {
                    Pal.surface
                    RadialGradient(colors: [Pal.primary.opacity(0.5), .clear], center: .init(x: a, y: b * 0.7), startRadius: 0, endRadius: 380)
                    RadialGradient(colors: [Pal.secondaryContainer, .clear], center: .init(x: 1 - a, y: 1 - b * 0.6), startRadius: 0, endRadius: 420)
                }
            }
        default:
            LinearGradient(colors: [Pal.primaryContainer, Pal.surface, Pal.surface], startPoint: .top, endPoint: .bottom)
        }
    }

    @ViewBuilder private var coverView: some View {
        let side: CGFloat = style == "big" ? 330 : 240
        if style == "vinyl" {
            ZStack {
                Circle().fill(Color(hex: "0E0E10"))
                ForEach(0..<14, id: \.self) { i in Circle().stroke(Color(hex: "26262B"), lineWidth: 1).padding(CGFloat(14 + i * 8)) }
                CoverThumb(url: cover, size: side * 0.38, radius: side).overlay(Circle().fill(Color(hex: "0A0A0B")).frame(width: side * 0.07))
            }
            .frame(width: side, height: side).shadow(color: .black.opacity(0.3), radius: 14, y: 8)
            .rotationEffect(.degrees(spin ? 360 : 0))
            .animation(p.playing ? .linear(duration: 6).repeatForever(autoreverses: false) : .default, value: spin)
            .onAppear { spin = true }
        } else {
            CoverThumb(url: cover, size: side, radius: style == "big" ? 36 : 44)
                .shadow(color: Pal.primary.opacity(0.4), radius: 18, y: 10)
                .scaleEffect(p.playing ? 1 : 0.92).animation(.spring(response: 0.4, dampingFraction: 0.6), value: p.playing)
        }
    }

    private var controls: some View {
        HStack(spacing: 16) {
            Button { p.shuffle.toggle() } label: { Image(systemName: "shuffle").foregroundColor(p.shuffle ? Pal.primary : Pal.onVariant) }.frame(width: 40)
            Button { p.step(-1) } label: { Image(systemName: "backward.fill").font(.system(size: 24)).foregroundColor(Pal.onSurface).frame(width: 68, height: 56).background(Pal.secondaryContainer).clipShape(Capsule()) }
            playButton
            Button { p.step(1) } label: { Image(systemName: "forward.fill").font(.system(size: 24)).foregroundColor(Pal.onSurface).frame(width: 68, height: 56).background(Pal.secondaryContainer).clipShape(Capsule()) }
            Button { p.repeatMode = (p.repeatMode + 1) % 3 } label: { Image(systemName: p.repeatMode == 2 ? "repeat.1" : "repeat").foregroundColor(p.repeatMode > 0 ? Pal.primary : Pal.onVariant) }.frame(width: 40)
        }.font(.system(size: 20)).padding(.horizontal, 12)
    }

    @ViewBuilder private var playButton: some View {
        let icon = Image(systemName: p.playing ? "pause.fill" : "play.fill")
        Button { p.toggle() } label: {
            switch playKind {
            case "circle": icon.font(.system(size: 32)).foregroundColor(Pal.onPrimary).frame(width: 76, height: 76).background(Pal.primary).clipShape(Circle())
            case "clean": icon.font(.system(size: 54)).foregroundColor(Pal.primary).frame(width: 76, height: 76)
            default: icon.font(.system(size: 32)).foregroundColor(Pal.onPrimary).frame(width: 96, height: 68).background(Pal.primary).clipShape(RoundedRectangle(cornerRadius: p.playing ? 22 : 34, style: .continuous))
            }
        }.buttonStyle(BounceStyle())
    }

    @ViewBuilder private var queueView: some View {
        if p.queue.count > 1 {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(p.queue.enumerated()), id: \.offset) { i, t in
                        let cur = t.s("id") == p.currentId
                        Button { p.play(t) } label: {
                            HStack(spacing: 12) {
                                if cur { Image(systemName: p.playing ? "waveform" : "pause").foregroundColor(Pal.primary).frame(width: 24) }
                                else { Text("\(i + 1)").font(.system(size: 13)).foregroundColor(Pal.onVariant).frame(width: 24) }
                                if queueKind == "ext" { CoverThumb(url: t.s("cover"), size: 46, radius: 12) }
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(t.s("title")).font(.system(size: 16, weight: cur ? .bold : .regular)).foregroundColor(Pal.onSurface).lineLimit(1)
                                    if !t.s("artist").isEmpty { Text(t.s("artist")).font(.system(size: 12)).foregroundColor(Pal.onVariant).lineLimit(1) }
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 16).padding(.vertical, queueKind == "ext" ? 10 : 7)
                            .background(cur ? Pal.secondaryContainer : Color.clear)
                        }.buttonStyle(.plain)
                    }
                }
            }
            .background(Pal.container).clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous)).padding(.horizontal, 16)
        }
    }
}
