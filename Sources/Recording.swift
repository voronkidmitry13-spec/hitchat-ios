import SwiftUI
import AVFoundation

// MARK: - voice messages and round videos, recorded the way Telegram does it:
// tap the button to switch microphone <-> camera, hold to record, slide left to cancel, slide up to lock, release to send.

/// Round video recorder: front camera + microphone, saved as a square mp4 that is shown as a circle.
final class CircleCamera: NSObject, ObservableObject, AVCaptureFileOutputRecordingDelegate {
    let session = AVCaptureSession()
    @Published var active = false
    var seconds: Double = 0
    private let output = AVCaptureMovieFileOutput()
    private let queue = DispatchQueue(label: "hc.circle.camera")
    private var configured = false
    private var timer: Timer?
    private var started = Date()
    private var sendOnFinish = true
    private var handler: ((URL?, Double) -> Void)?
    private var url: URL?
    static let maxSeconds = 60.0

    /// false when the camera or the microphone is not allowed yet (the system asks, the user holds the button again).
    func begin(_ result: @escaping (URL?, Double) -> Void) -> Bool {
        let cam = AVCaptureDevice.authorizationStatus(for: .video), mic = AVCaptureDevice.authorizationStatus(for: .audio)
        if cam == .notDetermined || mic == .notDetermined {
            AVCaptureDevice.requestAccess(for: .video) { _ in AVCaptureDevice.requestAccess(for: .audio) { _ in } }
            return false
        }
        guard cam == .authorized, mic == .authorized else { return false }
        handler = result; sendOnFinish = true
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("circle-\(UUID().uuidString).mp4")
        url = u
        active = true; seconds = 0; started = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.seconds = Date().timeIntervalSince(self.started)
        }
        queue.async { [self] in
            if !configured { configure() }
            session.startRunning()
            output.startRecording(to: u, recordingDelegate: self)
        }
        return true
    }

    func stop(send: Bool) {
        sendOnFinish = send
        queue.async { [self] in
            if output.isRecording { output.stopRecording() }
            else { DispatchQueue.main.async { self.finish(nil, send: false) } }
        }
    }

    private func configure() {
        session.beginConfiguration()
        session.sessionPreset = .vga640x480
        if let cam = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front), let inp = try? AVCaptureDeviceInput(device: cam), session.canAddInput(inp) { session.addInput(inp) }
        if let mic = AVCaptureDevice.default(for: .audio), let inp = try? AVCaptureDeviceInput(device: mic), session.canAddInput(inp) { session.addInput(inp) }
        if session.canAddOutput(output) { session.addOutput(output) }
        output.maxRecordedDuration = CMTime(seconds: Self.maxSeconds, preferredTimescale: 600)
        session.commitConfiguration()
        if let c = output.connection(with: .video) {
            if c.isVideoOrientationSupported { c.videoOrientation = .portrait }
            if output.availableVideoCodecTypes.contains(.h264) { output.setOutputSettings([AVVideoCodecKey: AVVideoCodecType.h264], for: c) }
        }
        configured = true
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL, from connections: [AVCaptureConnection], error: Error?) {
        DispatchQueue.main.async { self.finish(outputFileURL, send: self.sendOnFinish) }
    }

    private func finish(_ file: URL?, send: Bool) {
        timer?.invalidate(); timer = nil
        let sec = Swift.min(seconds, Self.maxSeconds)
        active = false
        queue.async { [self] in session.stopRunning() }
        let h = handler; handler = nil
        if let f = file, send { h?(f, sec) }
        else { if let f = file { try? FileManager.default.removeItem(at: f) }; h?(nil, 0) }
    }
}

final class CameraPreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    func makeUIView(context: Context) -> CameraPreviewView {
        let v = CameraPreviewView()
        v.previewLayer.session = session
        v.previewLayer.videoGravity = .resizeAspectFill
        return v
    }
    func updateUIView(_ v: CameraPreviewView, context: Context) {}
}

/// The record button: tap switches the mode, hold records, slide left cancels, slide up locks, release sends.
struct HoldRecordButton: View {
    var video: Bool
    @Binding var cancelling: Bool
    @Binding var lockProgress: CGFloat
    var onToggle: () -> Void
    var onBegin: () -> Bool
    var onEnd: (Bool) -> Void
    var onLock: () -> Void

    @State private var pressed = false
    @State private var began = false
    @State private var locked = false
    @State private var work: DispatchWorkItem? = nil

    var body: some View {
        ZStack {
            if began { Circle().fill(cancelling ? Pal.error : Pal.primary) }
            else { Circle().fill(Color.clear) }
            Image(systemName: video ? "video.fill" : "mic.fill").font(.system(size: 22)).foregroundColor(began ? .white : Pal.onSurface)
        }
        .frame(width: 46, height: 46)
        .scaleEffect(began ? 1.45 : 1)
        .animation(.easeOut(duration: 0.15), value: began)
        .overlay(alignment: .top) {
            if began && !locked {
                VStack(spacing: 6) {
                    Image(systemName: "lock.fill").font(.system(size: 17, weight: .semibold))
                    Image(systemName: "chevron.up").font(.system(size: 14, weight: .bold)).opacity(1 - lockProgress)
                }
                .foregroundColor(lockProgress > 0.7 ? Pal.onPrimary : Pal.onSurface)
                .frame(width: 44, height: 86 - lockProgress * 18)
                .background(Capsule().fill(lockProgress > 0.7 ? Pal.primary : Pal.containerHigh))
                .offset(y: -(118 + lockProgress * 24))
                .allowsHitTesting(false)
            }
        }
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { v in
                    if !pressed {
                        pressed = true; began = false; locked = false
                        let w = DispatchWorkItem { if pressed && onBegin() { began = true; UIImpactFeedbackGenerator(style: .medium).impactOccurred() } }
                        work = w
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: w)
                    }
                    if began && !locked {
                        cancelling = v.translation.width < -90
                        lockProgress = Swift.min(1, Swift.max(0, -v.translation.height / 80))
                        if lockProgress >= 1 { locked = true; cancelling = false; UIImpactFeedbackGenerator(style: .light).impactOccurred(); onLock() }
                    }
                }
                .onEnded { v in
                    work?.cancel()
                    let was = began, wasLocked = locked
                    pressed = false; began = false; locked = false
                    if !was { onToggle() }
                    else if wasLocked { /* hands-free: the recording bar has its own buttons */ }
                    else { let send = !(v.translation.width < -90); cancelling = false; lockProgress = 0; onEnd(send) }
                }
        )
    }
}

// MARK: - round video in a message

final class RoundBox: ObservableObject {
    let player = AVQueuePlayer()
    @Published var muted = true
    private var looper: AVPlayerLooper?
    func load(_ s: String) {
        guard looper == nil, let u = API.url(s) else { player.play(); return }
        player.isMuted = true
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: u))
        player.play()
    }
    func pause() { player.pause() }
    func toggleSound() {
        muted.toggle()
        player.isMuted = muted
        if !muted { try? AVAudioSession.sharedInstance().setCategory(.playback); player.seek(to: .zero) }
        player.play()
    }
}

final class PlayerLayerView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

struct RoundPlayerLayer: UIViewRepresentable {
    let player: AVPlayer
    func makeUIView(context: Context) -> PlayerLayerView {
        let v = PlayerLayerView()
        v.playerLayer.player = player
        v.playerLayer.videoGravity = .resizeAspectFill
        return v
    }
    func updateUIView(_ v: PlayerLayerView, context: Context) {}
}

struct RoundVideoView: View {
    let url: String
    var duration: Double = 0
    var time = ""
    var read = false
    @StateObject private var box = RoundBox()
    @State private var big = false
    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            RoundPlayerLayer(player: box.player).frame(width: 230, height: 230).clipShape(Circle())
            HStack(spacing: 4) {
                if duration > 0 { Text(String(format: "%d:%02d", Int(duration) / 60, Int(duration) % 60)).monospacedDigit() }
                if !time.isEmpty { Text(time) }
                if read { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)) }
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(.white).padding(.horizontal, 8).padding(.vertical, 4).background(Color.black.opacity(0.45)).clipShape(Capsule()).padding(.trailing, 14).padding(.bottom, 12)
        }
        .frame(width: 230, height: 230)
        .contentShape(Circle())
        .onTapGesture { big = true; box.pause() }
        .onAppear { box.load(url) }
        .onDisappear { box.pause() }
        .fullScreenCover(isPresented: $big, onDismiss: { box.load(url) }) { RoundFullView(url: url, duration: duration) }
    }
}

/// Tap on a round video: it grows to most of the screen over a blurred chat, plays with sound; tap closes.
struct RoundFullView: View {
    @Environment(\.dismiss) private var dismiss
    let url: String
    var duration: Double = 0
    @State private var player = AVPlayer()
    @State private var playing = true
    @State private var progress = 0.0
    @State private var obs: Any? = nil
    var body: some View {
        GeometryReader { g in
            let side = min(g.size.width - 24, 420)
            ZStack {
                Color.black.opacity(0.78).ignoresSafeArea()
                RoundPlayerLayer(player: player).frame(width: side, height: side).clipShape(Circle())
                    .overlay(Circle().trim(from: 0, to: progress).stroke(Color.white, style: StrokeStyle(lineWidth: 4, lineCap: .round)).rotationEffect(.degrees(-90)))
                    .overlay { if !playing { Image(systemName: "play.fill").font(.system(size: 44)).foregroundColor(.white.opacity(0.9)).shadow(radius: 6) } }
                    .onTapGesture { if playing { player.pause() } else { player.play() }; playing.toggle() }
                VStack { HStack { Spacer(); Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 17, weight: .bold)).foregroundColor(.white).frame(width: 42, height: 42).background(Color.white.opacity(0.18)).clipShape(Circle()) }.padding(16) }; Spacer() }
            }
            .gesture(DragGesture().onEnded { v in if abs(v.translation.height) > 120 { dismiss() } })
        }
        .background(ClearBackground())
        .onAppear {
            guard let u = API.url(url) else { return }
            try? AVAudioSession.sharedInstance().setCategory(.playback)
            let it = AVPlayerItem(url: u)
            player.replaceCurrentItem(with: it); player.isMuted = false; player.play()
            obs = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.05, preferredTimescale: 600), queue: .main) { t in
                let d = it.duration.seconds
                if d.isFinite && d > 0 { progress = min(1, t.seconds / d) }
            }
            NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: it, queue: .main) { _ in dismiss() }
        }
        .onDisappear { player.pause(); if let o = obs { player.removeTimeObserver(o) } }
    }
}

struct ClearBackground: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView { let v = UIView(); DispatchQueue.main.async { v.superview?.superview?.backgroundColor = .clear }; return v }
    func updateUIView(_ uiView: UIView, context: Context) {}
}

// MARK: - voice message in a chat

final class VoiceBox: ObservableObject {
    @Published var playing = false
    @Published var progress = 0.0
    @Published var current = 0.0
    @Published var total = 0.0
    @Published var rate: Float = 1
    var fallback = 0.0
    private var player: AVPlayer?
    private var obs: Any?
    private static weak var active: VoiceBox?

    private func make(_ url: String) {
        guard player == nil, let u = API.url(url) else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        let p = AVPlayer(url: u)
        player = p
        obs = p.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.1, preferredTimescale: 600), queue: .main) { [weak self] t in
            guard let self = self, let it = self.player?.currentItem else { return }
            let d = it.duration.seconds
            if d.isFinite && d > 0 { self.total = d; self.current = t.seconds; self.progress = Swift.min(1, t.seconds / d) }
        }
        NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: p.currentItem, queue: .main) { [weak self] _ in
            self?.playing = false; self?.progress = 0; self?.current = 0
            self?.player?.seek(to: .zero)
        }
    }

    func toggle(_ url: String) {
        make(url)
        guard let p = player else { return }
        if playing { p.pause(); playing = false }
        else {
            if let a = VoiceBox.active, a !== self { a.pause() }
            VoiceBox.active = self
            p.playImmediately(atRate: rate); playing = true
        }
    }
    func pause() { player?.pause(); playing = false }
    func seek(_ url: String, _ f: Double) {
        make(url)
        let d = total > 0 ? total : fallback
        guard d > 0 else { return }
        let x = Swift.min(1, Swift.max(0, f))
        player?.seek(to: CMTime(seconds: x * d, preferredTimescale: 600))
        progress = x; current = x * d
    }
    func cycleSpeed() {
        rate = rate == 1 ? 1.5 : (rate == 1.5 ? 2 : 1)
        if playing { player?.rate = rate }
    }
}

struct VoiceBubble: View {
    let url: String
    var duration: Double
    let mine: Bool
    @StateObject private var vp = VoiceBox()
    private let bars = 32

    private var heights: [CGFloat] {
        var h: UInt64 = 1469598103934665603
        for b in url.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        let seed = Double(h % 997)
        return (0..<bars).map { i in 4 + CGFloat(abs(sin(seed + Double(i) * 0.9) * cos(Double(i) * 0.37 + seed * 0.3))) * 18 }
    }
    private var shown: Double { vp.playing || vp.current > 0 ? vp.current : (vp.total > 0 ? vp.total : duration) }

    var body: some View {
        let fg = mine ? Pal.onPrimary : Pal.primary
        let hs = heights
        HStack(spacing: 10) {
            Button { vp.toggle(url) } label: {
                Image(systemName: vp.playing ? "pause.fill" : "play.fill").font(.system(size: 17, weight: .bold)).foregroundColor(mine ? Pal.primary : Pal.onPrimary)
                    .frame(width: 42, height: 42).background(mine ? Pal.onPrimary : Pal.primary).clipShape(Circle())
            }.buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 3) {
                GeometryReader { g in
                    HStack(spacing: 2) {
                        ForEach(0..<bars, id: \.self) { i in
                            Capsule().fill(Double(i) / Double(bars) < vp.progress ? fg : fg.opacity(0.35)).frame(width: 3, height: hs[i])
                        }
                    }
                    .frame(width: g.size.width, height: g.size.height, alignment: .leading)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { v in vp.seek(url, Double(v.location.x / Swift.max(1, g.size.width))) })
                }.frame(height: 26)
                Text(String(format: "%d:%02d", Int(shown) / 60, Int(shown) % 60)).font(.system(size: 12)).monospacedDigit().foregroundColor(mine ? Pal.onPrimary.opacity(0.75) : Pal.onVariant)
            }
            Button { vp.cycleSpeed() } label: {
                Text(vp.rate == 1 ? "1x" : (vp.rate == 1.5 ? "1.5x" : "2x")).font(.system(size: 12, weight: .bold)).foregroundColor(fg)
                    .padding(.horizontal, 7).padding(.vertical, 4).background(fg.opacity(0.15)).clipShape(Capsule())
            }.buttonStyle(.plain)
        }
        .frame(maxWidth: 240)
        .onAppear { vp.fallback = duration }
    }
}

struct PulseDot: View {
    @State private var on = false
    var body: some View {
        Circle().fill(Color.red).frame(width: 11, height: 11).opacity(on ? 1 : 0.3)
            .onAppear { withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) { on = true } }
    }
}
