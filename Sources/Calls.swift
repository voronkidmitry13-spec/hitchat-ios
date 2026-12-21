import SwiftUI
import AVFoundation
import AudioToolbox
import WebRTC

/// Receives WebRTC callbacks (any thread) and forwards them to the manager on the main actor.
final class PCDelegate: NSObject, RTCPeerConnectionDelegate {
    var onCandidate: (RTCIceCandidate) -> Void = { _ in }
    var onTrack: (RTCVideoTrack) -> Void = { _ in }
    var onState: (RTCPeerConnectionState) -> Void = { _ in }

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
    func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) { onCandidate(candidate) }
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCPeerConnectionState) { onState(newState) }
    func peerConnection(_ peerConnection: RTCPeerConnection, didStartReceivingOn transceiver: RTCRtpTransceiver) {
        if let t = transceiver.receiver.track as? RTCVideoTrack { onTrack(t) }
    }
}

/// Voice / video calls. Same signalling as the website and the Android app (polling /api/calls/events,
/// offer / answer / candidates relayed through /api/calls/:id/signal), so calls work between all of them.
@MainActor
final class CallManager: ObservableObject {
    static let shared = CallManager()
    enum Phase { case idle, incoming, calling, connecting, active }

    @Published var phase: Phase = .idle
    @Published var peer: J = [:]
    @Published var video = false
    @Published var micOn = true
    @Published var camOn = true
    @Published var speakerOn = false
    @Published var status = ""
    @Published var connectedAt: Date? = nil
    @Published var remoteTrack: RTCVideoTrack? = nil
    @Published var localTrack: RTCVideoTrack? = nil
    @Published var notice = ""

    private(set) var chatId: String? = nil
    private var callId: String? = nil
    private var incoming = false
    private var factory: RTCPeerConnectionFactory? = nil
    private var pc: RTCPeerConnection? = nil
    private let delegate = PCDelegate()
    private var audioTrack: RTCAudioTrack? = nil
    private var videoTrack: RTCVideoTrack? = nil
    private var videoSource: RTCVideoSource? = nil
    private var capturer: RTCCameraVideoCapturer? = nil
    private var front = true
    private var iceServers: [RTCIceServer] = []
    private var pendingSignals: [J] = []
    private var pendingCands: [RTCIceCandidate] = []
    private var remoteSet = false
    private var restarts = 0
    private var pollTask: Task<Void, Never>? = nil
    private var timeoutTask: Task<Void, Never>? = nil
    private var ringTimer: Timer? = nil

    var active: Bool { phase != .idle }

    // MARK: polling
    func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.poll()
                try? await Task.sleep(nanoseconds: 1_200_000_000)
            }
        }
    }
    func stopPolling() { pollTask?.cancel() }

    private func poll() async {
        guard let d = try? await API.get("/api/calls/events") else { return }
        for e in d.a("events") { await handle(e) }
    }

    private func handle(_ e: J) async {
        switch e.s("type") {
        case "incoming":
            guard let call = e.o("call") else { return }
            if call.s("id") == callId { return }
            if active { _ = try? await API.post("/api/calls/\(call.s("id"))/action", ["action": "reject"]); return }
            showIncoming(call)
        case "signal": await handleSignal(e)
        case "accepted":
            if e.s("callId") == callId { stopRing(); status = "Соединение…"; if phase == .calling { phase = .connecting }; armConnectTimeout() }
        case "rejected", "ended":
            if e.s("callId") == callId {
                let r: String
                switch e.s("reason") { case "missed": r = "Нет ответа"; case "rejected": r = "Вызов отклонён"; case "cancelled": r = "Вызов отменён"; default: r = "Звонок завершён" }
                finish(r)
            }
        default: break
        }
    }

    private func showIncoming(_ call: J) {
        callId = call.s("id"); incoming = true
        chatId = call.s("chatId").isEmpty ? nil : call.s("chatId")
        video = call.s("mode") == "video"
        peer = call.o("peer") ?? [:]
        micOn = true; camOn = true; phase = .incoming
        status = video ? "Входящий видеозвонок" : "Входящий аудиозвонок"
        startRing()
        let id = callId
        Task { try? await Task.sleep(nanoseconds: 60_000_000_000); if phase == .incoming && callId == id { finish("Пропущенный звонок") } }
    }

    // MARK: user actions
    func start(chatId: String, video wantVideo: Bool) {
        if active { notice = "Звонок уже идёт"; return }
        Task {
            do {
                let x = try await API.post("/api/calls", ["chatId": chatId, "mode": wantVideo ? "video" : "audio"])
                guard let call = x.o("call") else { notice = "Не удалось позвонить"; return }
                callId = call.s("id"); incoming = false; video = wantVideo; self.chatId = chatId
                peer = call.o("peer") ?? [:]
                iceServers = parseIce(x["iceServers"] as? [J])
                phase = .calling; status = "Вызов…"; connectedAt = nil
                try await createMedia(wantVideo)
                makePeer()
                guard let p = pc else { throw API.Err(msg: "Нет соединения") }
                let offer = try await createOffer(p, iceRestart: false)
                try await setLocal(p, offer)
                await signal(["description": ["type": "offer", "sdp": offer.sdp] as J])
                startRing()
                let id = callId
                timeoutTask?.cancel()
                timeoutTask = Task { try? await Task.sleep(nanoseconds: 45_000_000_000); if !Task.isCancelled, phase == .calling, callId == id { notice = "Нет ответа"; end("end") } }
            } catch {
                notice = error.localizedDescription
                end("end")
            }
        }
    }

    func accept() {
        guard phase == .incoming else { return }
        stopRing()
        phase = .connecting; status = "Соединение…"
        Task {
            do {
                try await createMedia(video)
                if let c = try? await API.get("/api/calls/config") { iceServers = parseIce(c["iceServers"] as? [J]) }
                makePeer()
                _ = try await API.post("/api/calls/\(callId ?? "")/action", ["action": "accept"])
                armConnectTimeout()
                let q = pendingSignals; pendingSignals = []
                for e in q where e.s("callId") == callId { await handleSignal(e) }
            } catch {
                notice = error.localizedDescription
                end("reject")
            }
        }
    }

    func reject() { if phase == .incoming { end("reject") } }

    func end(_ action: String = "end") {
        let id = callId
        let act = (phase == .calling && !incoming) ? "end" : action
        if let id = id { Task { _ = try? await API.post("/api/calls/\(id)/action", ["action": act]) } }
        finish(nil)
    }

    func toggleMic() { micOn.toggle(); audioTrack?.isEnabled = micOn }
    func toggleCam() { guard videoTrack != nil else { return }; camOn.toggle(); videoTrack?.isEnabled = camOn }
    func toggleSpeaker() {
        speakerOn.toggle()
        let s = RTCAudioSession.sharedInstance()
        s.lockForConfiguration()
        try? s.overrideOutputAudioPort(speakerOn ? .speaker : .none)
        s.unlockForConfiguration()
    }
    func switchCamera() {
        guard let cap = capturer else { return }
        front.toggle()
        startCapture(cap)
    }

    // MARK: media + peer
    private func parseIce(_ arr: [J]?) -> [RTCIceServer] {
        (arr ?? []).map { o in
            var urls: [String] = []
            if let u = o["urls"] as? [String] { urls = u } else if let u = o["urls"] as? String { urls = [u] }
            let user = o["username"] as? String, pass = o["credential"] as? String
            return RTCIceServer(urlStrings: urls, username: user, credential: pass)
        }
    }

    private func makeFactory() -> RTCPeerConnectionFactory {
        if let f = factory { return f }
        let f = RTCPeerConnectionFactory(encoderFactory: RTCDefaultVideoEncoderFactory(), decoderFactory: RTCDefaultVideoDecoderFactory())
        factory = f
        return f
    }

    private func createMedia(_ wantVideo: Bool) async throws {
        let f = makeFactory()
        // microphone (and camera) permission
        let micOK: Bool = await withCheckedContinuation { c in AVAudioSession.sharedInstance().requestRecordPermission { c.resume(returning: $0) } }
        if !micOK { throw API.Err(msg: "Разрешите микрофон в настройках iPhone, чтобы звонить") }
        try? AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: wantVideo ? .videoChat : .voiceChat, options: [.allowBluetooth])
        try? AVAudioSession.sharedInstance().setActive(true)
        let src = f.audioSource(with: RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil))
        let at = f.audioTrack(with: src, trackId: "a0"); at.isEnabled = true
        audioTrack = at
        if wantVideo {
            let camOK: Bool = await AVCaptureDevice.requestAccess(for: .video)
            if camOK {
                let vs = f.videoSource()
                let cap = RTCCameraVideoCapturer(delegate: vs)
                videoSource = vs; capturer = cap; front = true
                startCapture(cap)
                let vt = f.videoTrack(with: vs, trackId: "v0")
                videoTrack = vt; localTrack = vt
            } else { video = false; notice = "Камера недоступна: звонок будет только с голосом" }
        }
        camOn = videoTrack != nil
        speakerOn = video
        let s = RTCAudioSession.sharedInstance()
        s.lockForConfiguration()
        try? s.overrideOutputAudioPort(speakerOn ? .speaker : .none)
        s.unlockForConfiguration()
    }

    private func startCapture(_ cap: RTCCameraVideoCapturer) {
        let devices = RTCCameraVideoCapturer.captureDevices()
        guard let dev = devices.first(where: { $0.position == (front ? .front : .back) }) ?? devices.first else { return }
        let formats = RTCCameraVideoCapturer.supportedFormats(for: dev)
        let fmt = formats.first(where: { CMVideoFormatDescriptionGetDimensions($0.formatDescription).width >= 960 }) ?? formats.last
        guard let format = fmt else { return }
        let fps = Int(min(30, format.videoSupportedFrameRateRanges.map { $0.maxFrameRate }.max() ?? 30))
        cap.stopCapture()
        cap.startCapture(with: dev, format: format, fps: fps)
    }

    private func makePeer() {
        let f = makeFactory()
        let cfg = RTCConfiguration()
        cfg.iceServers = iceServers
        cfg.sdpSemantics = .unifiedPlan
        cfg.continualGatheringPolicy = .gatherContinually
        pendingCands = []; remoteSet = false; restarts = 0
        delegate.onCandidate = { [weak self] c in
            let cand: J = ["candidate": c.sdp, "sdpMid": c.sdpMid ?? "", "sdpMLineIndex": Int(c.sdpMLineIndex)]
            Task { @MainActor in await self?.signal(["candidate": cand]) }
        }
        delegate.onTrack = { [weak self] t in Task { @MainActor in self?.remoteTrack = t } }
        delegate.onState = { [weak self] s in Task { @MainActor in self?.connectionChanged(s) } }
        let c = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: ["DtlsSrtpKeyAgreement": "true"])
        pc = f.peerConnection(with: cfg, constraints: c, delegate: delegate)
        if let a = audioTrack { pc?.add(a, streamIds: ["s0"]) }
        if let v = videoTrack { pc?.add(v, streamIds: ["s0"]) }
    }

    private func connectionChanged(_ s: RTCPeerConnectionState) {
        guard active else { return }
        switch s {
        case .connected: markConnected()
        case .disconnected:
            status = "Связь пропала…"
            let id = callId
            Task {
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                if callId == id, pc?.connectionState != .connected { if !(await restartIce()) { notice = "Связь потеряна"; end("end") } }
            }
        case .failed:
            Task { if !(await restartIce()) { notice = "Не удалось установить соединение. Проверьте интернет"; end("end") } }
        default: break
        }
    }

    private func restartIce() async -> Bool {
        guard let p = pc, restarts < 2 else { return false }
        restarts += 1; status = "Переподключение…"
        if incoming { await signal(["restart": true]); return true }
        do {
            p.restartIce()
            let offer = try await createOffer(p, iceRestart: true)
            try await setLocal(p, offer)
            await signal(["description": ["type": "offer", "sdp": offer.sdp] as J])
            return true
        } catch { return false }
    }

    private func markConnected() {
        if connectedAt != nil { return }
        connectedAt = Date(); phase = .active; status = ""
        stopRing()
    }

    private func armConnectTimeout() {
        let id = callId
        timeoutTask?.cancel()
        timeoutTask = Task { try? await Task.sleep(nanoseconds: 30_000_000_000); if !Task.isCancelled, active, connectedAt == nil, callId == id { notice = "Не удалось соединиться. Проверьте интернет"; end("end") } }
    }

    // MARK: signalling
    private func signal(_ data: J) async {
        guard let id = callId else { return }
        _ = try? await API.post("/api/calls/\(id)/signal", ["data": data])
    }

    private func handleSignal(_ e: J) async {
        guard let id = callId, e.s("callId") == id, let p = pc else {
            if !e.s("callId").isEmpty { pendingSignals.append(e) }
            return
        }
        guard let d = e.o("data") else { return }
        do {
            if d.b("restart") && !incoming { _ = await restartIce(); return }
            if let desc = d.o("description") {
                let type: RTCSdpType = desc.s("type") == "offer" ? .offer : desc.s("type") == "answer" ? .answer : .prAnswer
                try await setRemote(p, RTCSessionDescription(type: type, sdp: desc.s("sdp")))
                remoteSet = true
                for c in pendingCands { try? await addCandidate(p, c) }
                pendingCands = []
                if type == .offer {
                    let ans = try await createAnswer(p)
                    try await setLocal(p, ans)
                    await signal(["description": ["type": "answer", "sdp": ans.sdp] as J])
                }
            } else if let c = d.o("candidate") {
                let ic = RTCIceCandidate(sdp: c.s("candidate"), sdpMLineIndex: Int32(c.i("sdpMLineIndex")), sdpMid: c.s("sdpMid").isEmpty ? nil : c.s("sdpMid"))
                if remoteSet { try? await addCandidate(p, ic) } else { pendingCands.append(ic) }
            }
        } catch { }
    }

    // MARK: WebRTC async wrappers
    private struct RTCFail: Error {}
    private func createOffer(_ p: RTCPeerConnection, iceRestart: Bool) async throws -> RTCSessionDescription {
        let cons = RTCMediaConstraints(mandatoryConstraints: [kRTCMediaConstraintsOfferToReceiveAudio: "true", kRTCMediaConstraintsOfferToReceiveVideo: video ? "true" : "false", kRTCMediaConstraintsIceRestart: iceRestart ? "true" : "false"], optionalConstraints: nil)
        return try await withCheckedThrowingContinuation { c in
            p.offer(for: cons) { sdp, err in if let sdp = sdp { c.resume(returning: sdp) } else { c.resume(throwing: err ?? RTCFail()) } }
        }
    }
    private func createAnswer(_ p: RTCPeerConnection) async throws -> RTCSessionDescription {
        let cons = RTCMediaConstraints(mandatoryConstraints: [kRTCMediaConstraintsOfferToReceiveAudio: "true", kRTCMediaConstraintsOfferToReceiveVideo: video ? "true" : "false"], optionalConstraints: nil)
        return try await withCheckedThrowingContinuation { c in
            p.answer(for: cons) { sdp, err in if let sdp = sdp { c.resume(returning: sdp) } else { c.resume(throwing: err ?? RTCFail()) } }
        }
    }
    private func setLocal(_ p: RTCPeerConnection, _ d: RTCSessionDescription) async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            p.setLocalDescription(d) { err in if let err = err { c.resume(throwing: err) } else { c.resume(returning: ()) } }
        }
    }
    private func setRemote(_ p: RTCPeerConnection, _ d: RTCSessionDescription) async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            p.setRemoteDescription(d) { err in if let err = err { c.resume(throwing: err) } else { c.resume(returning: ()) } }
        }
    }
    private func addCandidate(_ p: RTCPeerConnection, _ cand: RTCIceCandidate) async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            p.add(cand) { err in if let err = err { c.resume(throwing: err) } else { c.resume(returning: ()) } }
        }
    }

    // MARK: ring + cleanup
    private func startRing() {
        stopRing()
        let ring: () -> Void = { AudioServicesPlaySystemSound(1005); if self.phase == .incoming { AudioServicesPlaySystemSound(kSystemSoundID_Vibrate) } }
        ring()
        ringTimer = Timer.scheduledTimer(withTimeInterval: 2.4, repeats: true) { _ in Task { @MainActor in ring() } }
    }
    private func stopRing() { ringTimer?.invalidate(); ringTimer = nil }

    private func finish(_ message: String?) {
        timeoutTask?.cancel(); stopRing()
        capturer?.stopCapture()
        pc?.close()
        pc = nil; capturer = nil; videoSource = nil; audioTrack = nil; videoTrack = nil
        localTrack = nil; remoteTrack = nil
        callId = nil; pendingSignals = []; pendingCands = []; remoteSet = false
        connectedAt = nil; status = ""; phase = .idle; peer = [:]; chatId = nil
        if let m = message { notice = m }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

// MARK: - UI

struct RTCVideoView: UIViewRepresentable {
    let track: RTCVideoTrack?
    var mirror = false
    func makeCoordinator() -> Coord { Coord() }
    final class Coord { var current: RTCVideoTrack? }
    func makeUIView(context: Context) -> RTCMTLVideoView {
        let v = RTCMTLVideoView(frame: .zero)
        v.videoContentMode = .scaleAspectFill
        return v
    }
    func updateUIView(_ v: RTCMTLVideoView, context: Context) {
        v.transform = mirror ? CGAffineTransform(scaleX: -1, y: 1) : .identity
        if context.coordinator.current !== track {
            context.coordinator.current?.remove(v)
            track?.add(v)
            context.coordinator.current = track
        }
    }
    static func dismantleUIView(_ v: RTCMTLVideoView, coordinator: Coord) { coordinator.current?.remove(v); coordinator.current = nil }
}

struct CallView: View {
    @ObservedObject var call: CallManager

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: "1B1233"), Color(hex: "0B0714")], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            if call.video, let r = call.remoteTrack { RTCVideoView(track: r).ignoresSafeArea() }
            VStack(spacing: 0) {
                if !(call.video && call.remoteTrack != nil) {
                    Spacer()
                    AvatarView(url: call.peer.s("avatar"), initials: initialsOf(call.peer.s("name")), color: call.peer.s("color"), size: 130)
                        .shadow(color: Pal.primary.opacity(0.5), radius: 30)
                }
                MarkedName(u: call.peer, size: 30).font(.system(size: 30, weight: .bold)).foregroundColor(.white).padding(.top, 18).shadow(radius: 6)
                statusLine.padding(.top, 4)
                Spacer()
                controls.padding(.bottom, 36)
            }
            if call.video, call.localTrack != nil, call.phase != .incoming {
                VStack { HStack { Spacer(); RTCVideoView(track: call.localTrack, mirror: true).frame(width: 110, height: 160).clipShape(RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.3), lineWidth: 1)).padding(.trailing, 16).padding(.top, 60) }; Spacer() }
            }
        }
    }

    @ViewBuilder private var statusLine: some View {
        if let t = call.connectedAt {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                let s = Int(ctx.date.timeIntervalSince(t))
                Text(String(format: "%d:%02d", s / 60, s % 60)).font(.system(size: 18, weight: .medium)).foregroundColor(.white.opacity(0.85)).monospacedDigit()
            }
        } else {
            Text(call.status).font(.system(size: 18)).foregroundColor(.white.opacity(0.75))
        }
    }

    @ViewBuilder private var controls: some View {
        if call.phase == .incoming {
            HStack(spacing: 70) {
                roundButton("phone.down.fill", .red, label: "Отклонить") { call.reject() }
                roundButton(call.video ? "video.fill" : "phone.fill", Color(hex: "22B573"), label: "Ответить") { call.accept() }
            }
        } else {
            VStack(spacing: 26) {
                HStack(spacing: 22) {
                    smallButton(call.micOn ? "mic.fill" : "mic.slash.fill", on: !call.micOn) { call.toggleMic() }
                    if call.video { smallButton(call.camOn ? "video.fill" : "video.slash.fill", on: !call.camOn) { call.toggleCam() }
                        smallButton("arrow.triangle.2.circlepath.camera", on: false) { call.switchCamera() } }
                    smallButton(call.speakerOn ? "speaker.wave.3.fill" : "speaker.fill", on: call.speakerOn) { call.toggleSpeaker() }
                }
                roundButton("phone.down.fill", .red, label: "Завершить") { call.end() }
            }
        }
    }

    private func roundButton(_ icon: String, _ color: Color, label: String, _ action: @escaping () -> Void) -> some View {
        VStack(spacing: 8) {
            Button(action: action) { Image(systemName: icon).font(.system(size: 28)).foregroundColor(.white).frame(width: 74, height: 74).background(color).clipShape(Circle()) }.buttonStyle(BounceStyle())
            Text(label).font(.system(size: 13)).foregroundColor(.white.opacity(0.8))
        }
    }

    private func smallButton(_ icon: String, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 22)).foregroundColor(on ? .black : .white).frame(width: 60, height: 60)
                .background(on ? Color.white : Color.white.opacity(0.18)).clipShape(Circle())
        }.buttonStyle(BounceStyle())
    }
}
