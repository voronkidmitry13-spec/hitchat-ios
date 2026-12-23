import SwiftUI
import PhotosUI
import Photos
import AVFoundation
import AVKit
import CoreLocation
import UniformTypeIdentifiers

let quickReactions = ["👍", "❤️", "😂", "😮", "😢", "🔥", "🎉", "👎"]

/// Detects links in a message and makes them tappable.
func linkified(_ text: String) -> AttributedString {
    var a = AttributedString(text)
    if let det = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
        let ns = text as NSString
        for m in det.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            if let r = Range(m.range, in: text), let u = m.url, let ar = a.range(of: String(text[r])) { a[ar].link = u }
        }
    }
    return a
}

final class OneShotLocation: NSObject, CLLocationManagerDelegate {
    private let mgr = CLLocationManager()
    private var cb: ((CLLocationCoordinate2D?) -> Void)?
    func get(_ done: @escaping (CLLocationCoordinate2D?) -> Void) {
        cb = done; mgr.delegate = self
        mgr.requestWhenInUseAuthorization(); mgr.requestLocation()
    }
    func locationManager(_ m: CLLocationManager, didUpdateLocations l: [CLLocation]) { cb?(l.first?.coordinate); cb = nil }
    func locationManager(_ m: CLLocationManager, didFailWithError e: Error) { cb?(nil); cb = nil }
}

@MainActor
final class Recorder: NSObject, ObservableObject {
    @Published var recording = false
    var seconds = 0          // not @Published: the recording bar redraws itself with a TimelineView, not the whole chat
    var levels: [Float] = []
    private var rec: AVAudioRecorder?
    private var timer: Timer?
    private var started = Date()
    private(set) var url: URL?
    private(set) var peaks: [Int] = []

    /// Starts at once when the microphone is allowed; otherwise asks and returns false (the user holds the button again).
    func begin() -> Bool {
        let s = AVAudioSession.sharedInstance()
        switch s.recordPermission {
        case .undetermined: s.requestRecordPermission { _ in }; return false
        case .denied: return false
        default: break
        }
        try? s.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetooth])
        try? s.setActive(true)
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("voice-\(UUID().uuidString).m4a")
        let set: [String: Any] = [AVFormatIDKey: Int(kAudioFormatMPEG4AAC), AVSampleRateKey: 24000, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 48000]
        guard let r = try? AVAudioRecorder(url: u, settings: set) else { return false }
        r.isMeteringEnabled = true
        guard r.record() else { return false }
        rec = r; url = u; recording = true; seconds = 0; levels = []; peaks = []; started = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 0.07, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self = self, let r = self.rec else { return }
                r.updateMeters()
                let db = r.averagePower(forChannel: 0)
                let lv = Swift.max(0, Swift.min(1, (db + 50) / 50))
                self.levels.append(lv); if self.levels.count > 40 { self.levels.removeFirst() }
                self.peaks.append(Int(lv * 31))
                self.seconds = Int(Date().timeIntervalSince(self.started))
            }
        }
        return true
    }

    var elapsed: Double { Date().timeIntervalSince(started) }

    /// 0..31 bars for the message, about 40 of them
    var waveform: [Int] {
        guard !peaks.isEmpty else { return [] }
        let n = Swift.min(48, peaks.count)
        return (0..<n).map { i in
            let lo = i * peaks.count / n, hi = Swift.max(lo + 1, (i + 1) * peaks.count / n)
            return peaks[lo..<hi].max() ?? 0
        }
    }

    func stop() -> Data? {
        timer?.invalidate(); rec?.stop(); recording = false
        guard let u = url else { return nil }
        let d = try? Data(contentsOf: u)
        try? FileManager.default.removeItem(at: u)
        return d
    }

    func cancel() { timer?.invalidate(); rec?.stop(); recording = false; if let u = url { try? FileManager.default.removeItem(at: u) } }
}

struct ChatView: View {
    @EnvironmentObject var st: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.barInset) private var barInset
    let chat: J
    @State private var text = ""
    @State private var sending = false
    @State private var reply: J? = nil
    @State private var editing: J? = nil
    @State private var panel: ChatPanel? = nil
    @State private var importer = false
    @State private var importAudio = false
    @Environment(\.scenePhase) private var scenePhase
    @State private var info = false
    @State private var forwardMsg: J? = nil
    @State private var tapMenu: J? = nil
    @State private var typing = false
    @State private var searching = false
    @State private var find = ""
    @State private var mediaStart: MediaStart? = nil
    @State private var fileOpen: J? = nil
    @State private var giftSel: GiftSel? = nil
    @State private var note = ""
    @State private var locator = OneShotLocation()
    @StateObject private var rec = Recorder()
    @StateObject private var cam = CircleCamera()
    @AppStorage("vmode") private var vmode = "audio"
    @State private var holdCancel = false
    @State private var lockProg: CGFloat = 0
    @State private var lockedRec = false
    @State private var focus = false
    @State private var window = 100          // how many latest messages are drawn
    @State private var jumpTick = 0
    @State private var jumpTop = false
    @State private var bgIndex = 0
    @State private var profileOpen = false
    @State private var askStreak = false

    private var id: String { chat.s("id") }
    private var cur: J { st.chats.first { $0.s("id") == id } ?? st.peeked[id] ?? chat }
    private var isMember: Bool { st.chats.contains { $0.s("id") == id } || st.peeked[id] == nil }
    private var all: [J] { st.messages[id] ?? st.peekMsgs[id] ?? [] }
    @State private var joining = false
    private var shown: [J] { let l = find.isEmpty ? all : all.filter { $0.s("text").localizedCaseInsensitiveContains(find) }; return l.count > window ? Array(l.suffix(window)) : l }
    private var meId: String { st.me.s("id") }
    private var streakCount: Int { cur.o("streak")?.i("count") ?? 0 }
    private func streak(_ op: String) {
        Task { do { _ = try await API.patch("/api/chats/\(id)", ["action": "streak", "op": op]); await st.refresh() } catch { note = error.localizedDescription } }
    }
    private var canSend: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var admins: [String] { (cur["admins"] as? [String]) ?? [] }
    private var isChannelReadOnly: Bool { cur.s("type") == "channel" && !admins.isEmpty && !admins.contains(meId) }
    private var subtitle: String {
        if typing { return "печатает…" }
        switch cur.s("type") {
        case "saved": return "Заметки и сохранённые сообщения"
        case "group": return "\(cur.i("memberCount")) участников"
        case "channel": return "\(cur.i("memberCount")) подписчиков"
        default: return peer?.b("online") == true ? "в сети" : "был(а) недавно"
        }
    }
    private var peer: J? { cur.a("participants").first { $0.s("id") != meId } }

    var body: some View {
        messagesView
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(spacing: 0) { header; if searching { searchBar } }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 0) {
                if !note.isEmpty { Text(note).font(.footnote).foregroundColor(Pal.error).padding(.bottom, 4) }
                if !isMember {
                    Button {
                        joining = true
                        Task { do { try await st.joinChannel(id) } catch { note = error.localizedDescription }; joining = false }
                    } label: {
                        Text(joining ? "Присоединяемся…" : "Присоединиться").font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onPrimary)
                            .frame(maxWidth: .infinity).frame(height: 54).background(Pal.primary, in: Capsule())
                    }.disabled(joining).padding(.horizontal, 14).padding(.vertical, 8)
                } else if isChannelReadOnly {
                    Text("Писать в канал могут только администраторы").font(.footnote).foregroundColor(Pal.onVariant).padding(14).glass(Capsule()).padding(8)
                } else { composer }
            }.padding(.bottom, barInset)
        }
        .background(chatBackground)
        .overlay {
            if cam.active {
                ZStack {
                    Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
                    CameraPreview(session: cam.session).frame(width: 280, height: 280).clipShape(Circle())
                        .overlay(Circle().stroke(holdCancel ? Pal.error : Pal.primary, lineWidth: 4)).shadow(radius: 12)
                }.allowsHitTesting(false).transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.2), value: cam.active)
        .toolbar(.hidden, for: .navigationBar)
        .fileImporter(isPresented: $importer, allowedContentTypes: [importAudio ? .audio : .item], allowsMultipleSelection: true) { r in
            if case .success(let urls) = r { for u in urls { sendFile(u) } }
        }
        .fullScreenCover(isPresented: $info) { NavigationStack { ChatInfoView(chat: cur) }.environmentObject(st) }
        .sheet(item: Binding(get: { tapMenu.map { Box(j: $0) } }, set: { if $0 == nil { tapMenu = nil } })) { b in tapSheet(b.j) }
        .fullScreenCover(item: Binding(get: { forwardMsg.map { Box(j: $0) } }, set: { if $0 == nil { forwardMsg = nil } })) { b in ForwardSheet(msg: b.j, fromChat: cur) }
        .fullScreenCover(item: $mediaStart) { s in MediaViewer(items: s.items, index: s.index) }
        .fullScreenCover(item: Binding(get: { fileOpen.map { Box(j: $0) } }, set: { if $0 == nil { fileOpen = nil } })) { b in
            if b.j.s("name").lowercased().hasSuffix(".hitp") || b.j.s("url").lowercased().hasSuffix(".hitp") { PluginInstallPage(req: .url(b.j.s("url"))) }
            else { FileViewer(url: b.j.s("url"), name: b.j.s("name")) }
        }
        .alert("Начать огонёк с \(String((peer?.s("name") ?? "").split(separator: " ").first ?? ""))?", isPresented: $askStreak) {
            Button("Да") { streak("request"); note = "" }
            Button("Нет", role: .cancel) {}
        } message: { Text("Пишите друг другу каждый день и получайте награду") }
        .onChange(of: focus) { f in if f { panel = nil } }
        .onChange(of: text) { _ in typingPing() }
        .task { await watch() }
        .onAppear { st.depth += 1; bgIndex = UserDefaults.standard.integer(forKey: "chatbg-" + id) }
        .sheet(item: $giftSel) { s in GiftDetail(g: s.g, own: s.own, ownerName: s.owner).environmentObject(st) }
        .fullScreenCover(isPresented: $profileOpen) { if let p = peer { NavigationStack { ProfileScreen(user: p) }.environmentObject(st) } }
        .onDisappear { st.depth = max(0, st.depth - 1) }
    }

    // MARK: chat background (per chat, like on Android)
    private static let backgrounds: [(String, [String])] = [
        ("По умолчанию", []), ("Закат", ["FFB88C", "DE6262"]), ("Океан", ["56CCF2", "2F80ED"]), ("Лес", ["A8E063", "56AB2F"]),
        ("Ночь", ["434343", "000000"]), ("Сирень", ["C9B6F2", "8E6BE8"]), ("Мята", ["B8F2E6", "5FC9B5"])
    ]
    @ViewBuilder private var chatBackground: some View {
        let cols = Self.backgrounds[min(bgIndex, Self.backgrounds.count - 1)].1
        if cols.isEmpty { PageBackground() }
        else { LinearGradient(colors: cols.map { Color(hex: $0) }, startPoint: .topLeading, endPoint: .bottomTrailing).opacity(0.55).background(Pal.pageBg).ignoresSafeArea() }
    }

    // MARK: header / search
    private var header: some View {
        HStack(spacing: 8) {
            RoundIconButton(icon: "arrow.left", size: 42) { dismiss() }
            Button { if cur.s("type") == "private" && peer != nil { profileOpen = true } else { info = true } } label: {
                HStack(spacing: 10) {
                    ChatAvatar(c: cur, size: 38)
                    VStack(alignment: .leading, spacing: 1) {
                        (peerUser(cur, me: meId).map { MarkedName(u: $0, size: 17, name: cur.s("title")) } ?? MarkedName(cur.s("title"), size: 17)).font(.system(size: 17, weight: .bold)).foregroundColor(Pal.onSurface).lineLimit(1)
                        HStack(spacing: 6) {
                            Text(subtitle).font(.system(size: 13)).foregroundColor(typing ? Pal.primary : Pal.onVariant).lineLimit(1)
                            if streakCount > 0 { HStack(spacing: 1) { Image(systemName: "flame.fill"); Text("\(streakCount)") }.font(.system(size: 12, weight: .bold)).foregroundColor(Color(hex: "F97316")) }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 8).padding(.vertical, 5).glass(Capsule())
            }.buttonStyle(.plain)
            if cur.s("type") == "private" && peer?.b("bot") != true {
                RoundIconButton(icon: "phone.fill", size: 40) { CallManager.shared.start(chatId: id, video: false) }.accessibilityIdentifier("call-audio")
                RoundIconButton(icon: "video.fill", size: 40) { CallManager.shared.start(chatId: id, video: true) }.accessibilityIdentifier("call-video")
            }
            Menu {
                Button { info = true } label: { Label("Информация", systemImage: "info.circle") }
                Button { withAnimation { searching.toggle(); if !searching { find = "" } } } label: { Label("Поиск по чату", systemImage: "magnifyingglass") }
                Button { jumpTop = true; jumpTick += 1 } label: { Label("К началу", systemImage: "arrow.up.to.line") }
                Button { jumpTop = false; jumpTick += 1 } label: { Label("К последнему", systemImage: "arrow.down.to.line") }
                if cur.s("type") == "private" && peer != nil && peer?.b("bot") != true && streakCount == 0 && !cur.b("streakOn") {
                    let from = cur.o("streakReq")?.s("from") ?? ""
                    Button {
                        if from.isEmpty { askStreak = true } else { streak(from == meId ? "cancel" : "accept") }
                    } label: { Label(from == meId ? "Отменить запрос огонька" : (from.isEmpty ? "Начать огонёк" : "Принять огонёк"), systemImage: "flame") }
                }
                Menu {
                    ForEach(Array(Self.backgrounds.enumerated()), id: \.offset) { i, b in Button(b.0) { bgIndex = i; UserDefaults.standard.set(i, forKey: "chatbg-" + id) } }
                } label: { Label("Фон чата", systemImage: "paintbrush") }
                Button { chatAct("pin") } label: { Label(cur.b("pinned") ? "Открепить" : "Закрепить", systemImage: "pin") }
                Button { chatAct("mute") } label: { Label(cur.b("muted") ? "Включить звук" : "Без звука", systemImage: "bell.slash") }
                Button { chatAct("archive") } label: { Label(cur.b("archived") ? "Из архива" : "В архив", systemImage: "archivebox") }
                Button(role: .destructive) { chatAct("clear") } label: { Label("Очистить историю", systemImage: "eraser") }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 19, weight: .semibold)).foregroundColor(Pal.onSurface)
                    .frame(width: 40, height: 40).glass(Circle())
            }
        }.padding(.horizontal, 10).padding(.vertical, 6)
    }

    private var searchBar: some View {
        HStack {
            Image(systemName: "magnifyingglass").foregroundColor(Pal.onVariant)
            TextField("Поиск по сообщениям", text: $find)
            if !find.isEmpty { Text("\(shown.count)").font(.footnote).foregroundColor(Pal.onVariant) }
        }.padding(12).glass(Capsule()).padding(.horizontal, 12).padding(.bottom, 4)
    }

    // MARK: messages
    private var rows: [MsgRow] {
        var out: [MsgRow] = []
        var last = ""
        for m in shown {
            let d = dayLabel(m.s("createdAt"))
            if d != last { out.append(MsgRow(id: "d-" + d, day: d, msg: nil)); last = d }
            out.append(MsgRow(id: m.s("id"), day: nil, msg: m))
        }
        return out
    }

    private var messagesView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 4) {
                    if all.count > window && find.isEmpty {
                        Button { window += 100 } label: { Text("Показать ранние сообщения").font(.system(size: 14, weight: .semibold)).foregroundColor(Pal.primary).padding(.horizontal, 14).padding(.vertical, 8).glass(Capsule()) }.padding(.vertical, 6)
                    }
                    ForEach(rows) { r in
                        if let d = r.day {
                            Text(d).font(.system(size: 13, weight: .semibold)).foregroundColor(Pal.onVariant)
                                .padding(.horizontal, 12).padding(.vertical, 4).glass(Capsule()).padding(.vertical, 6).id(r.id)
                        } else if let m = r.msg {
                            bubble(m).id(r.id)
                        }
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }.padding(.horizontal, 10).padding(.vertical, 8)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: all.last?.s("id") ?? "") { _ in
                proxy.scrollTo("bottom", anchor: .bottom); markRead()
            }
            .onAppear { DispatchQueue.main.async { proxy.scrollTo("bottom", anchor: .bottom) }; DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { proxy.scrollTo("bottom", anchor: .bottom) } }
            .onChange(of: panel) { _ in DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { proxy.scrollTo("bottom", anchor: .bottom) } }
            .onChange(of: focus) { f in if f { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { proxy.scrollTo("bottom", anchor: .bottom) } } }
            .onChange(of: jumpTick) { _ in
                if jumpTop, let f = rows.first { proxy.scrollTo(f.id, anchor: .top) } else { proxy.scrollTo("bottom", anchor: .bottom) }
            }
        }
    }

    private func openGift(_ g: J) {
        Task {
            var sel = GiftSel(g: g, own: false, owner: "")
            if let x = try? await API.get("/api/market") {
                if let mine = x.a("myGifts").first(where: { $0.s("id") == g.s("id") }) { sel = GiftSel(g: mine, own: true, owner: "") }
                else if let it = x.a("giftMarket").first(where: { $0.s("id") == g.s("id") }) { sel = GiftSel(g: it, own: false, owner: it.o("seller")?.s("username") ?? "") }
            }
            giftSel = sel
        }
    }

    private func openMedia(_ u: String) {
        var items: [MediaItem] = []
        for m in all { if let a = m["attachment"] as? J { let x = a.s("url"); if isVideoURL(x) || a.s("type").hasPrefix("video") { items.append(MediaItem(url: x, video: true)) } else if isImageURL(x) || a.s("type").hasPrefix("image") { items.append(MediaItem(url: x, video: false)) } } }
        mediaStart = MediaStart(items: items.isEmpty ? [MediaItem(url: u, video: false)] : items, index: items.firstIndex { $0.url == u } ?? 0)
    }

    private func botButton(_ label: String, _ data: String) {
        if data == "__app__" { if let b = cur.a("participants").first(where: { $0.b("bot") }) { MiniAppManager.shared.open(botId: b.s("id")) } }
        else if data.hasPrefix("__url__") { if let u = URL(string: String(data.dropFirst(7))) { InAppBrowser.open(u) } }
        else { send(["text": data]) }
    }

    private func bubble(_ m: J) -> some View {
        let mine = m.s("from") == meId
        return Bubble(m: m, mine: mine, all: all, meId: meId,
                      react: { e in react(m, e) }, vote: { i in vote(m, i) }, check: { i in check(m, i) }, open: { u in openMedia(u) }, openFile: { a in fileOpen = a }, onGift: { g in openGift(g) },
                      onButton: { label, data in botButton(label, data) })
            .swipeToReply { reply = m; editing = nil; focus = true }
            .contextMenu { menu(m, mine) }
            .onTapGesture { UIImpactFeedbackGenerator(style: .light).impactOccurred(); tapMenu = m }
    }

    /// A tap on a message opens the same actions as in Telegram: reactions on top, then reply / copy / forward / favourite / edit / delete.
    private func tapSheet(_ m: J) -> some View {
        let mine = m.s("from") == meId
        return VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(quickReactions, id: \.self) { e in
                        Button { react(m, e); tapMenu = nil } label: { Text(e).font(.system(size: 30)).frame(width: 48, height: 48).background(Pal.container, in: Circle()) }.buttonStyle(.plain)
                    }
                }.padding(.horizontal, 16).padding(.vertical, 14)
            }
            List { menu(m, mine, reactions: false) }.listStyle(.insetGrouped).scrollDisabled(true)
                .simultaneousGesture(TapGesture().onEnded { DispatchQueue.main.async { tapMenu = nil } })
        }
        .presentationDetents([.height(mine ? 470 : 420), .large]).presentationDragIndicator(.visible)
    }

    @ViewBuilder private func menu(_ m: J, _ mine: Bool, reactions: Bool = true) -> some View {
        if reactions { Menu {
            ForEach(quickReactions, id: \.self) { e in Button(e) { react(m, e) } }
        } label: { Label("Реакция", systemImage: "face.smiling") } }
        Button { reply = m; editing = nil; focus = true } label: { Label("Ответить", systemImage: "arrowshape.turn.up.left") }
        if !m.s("text").isEmpty { Button { UIPasteboard.general.string = m.s("text") } label: { Label("Копировать", systemImage: "doc.on.doc") } }
        Button { forwardMsg = m } label: { Label("Переслать", systemImage: "arrowshape.turn.up.right") }
        Button { Task { _ = try? await API.post("/api/chats/\(id)/messages/\(m.s("id"))/save"); await st.refresh() } } label: { Label("В избранное", systemImage: "bookmark") }
        if mine && !m.s("text").isEmpty { Button { editing = m; reply = nil; if let ce = m.o("ce") { for (k, v) in ce { if let o = v as? J { CECache.shared.urls[k] = o.s("url"); CECache.shared.fallback[k] = o.s("emoji") } } }; text = m.s("text"); focus = true } label: { Label("Изменить", systemImage: "pencil") } }
        if mine { Button(role: .destructive) { delete(m) } label: { Label("Удалить", systemImage: "trash") } }
    }

    // MARK: composer
    private func togglePanel(_ p: ChatPanel) {
        if panel == p { panel = nil; focus = true } else { focus = false; withAnimation(.easeOut(duration: 0.2)) { panel = p } }
    }

    @ViewBuilder private var panelView: some View {
        if let p = panel {
            Group {
                if p == .attach {
                    AttachPanel(canMoney: cur.s("type") == "private",
                                onAssets: { sendAssets($0) },
                                onPickFile: { importAudio = false; importer = true },
                                onPickAudio: { importAudio = true; importer = true },
                                onGeo: { lat, lon, label in panel = nil; send(["geo": ["lat": lat, "lon": lon, "label": label] as J]) },
                                onPoll: { j in panel = nil; send(["poll": j]) },
                                onList: { j in panel = nil; send(["list": j]) },
                                onMoney: { amt, coin in panel = nil; sendMoney(amt, coin) })
                } else {
                    StickerPanel(onEmoji: { e in text += e }, onSticker: { pack, sid in send(["sticker": ["pack": pack, "id": sid] as J]) }, onBackspace: { if text.hasSuffix(":"), let r = text.range(of: ":ce-[a-f0-9]{8}:$", options: .regularExpression) { text.removeSubrange(r) } else if !text.isEmpty { text.removeLast() } })
                }
            }.padding(.horizontal, 8).padding(.bottom, 6).transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private var isRec: Bool { rec.recording || cam.active }

    /// The input row. The text field always stays in the hierarchy, so the keyboard does not drop while recording.
    private var composerRow: some View {
        HStack(alignment: .bottom, spacing: 8) {
            Button { togglePanel(.attach) } label: {
                Image(systemName: "paperclip").font(.system(size: 21, weight: .semibold)).foregroundColor(Pal.onPrimaryContainer)
                    .frame(width: 52, height: 52).glass(Circle())
            }.accessibilityIdentifier("attach").opacity(isRec ? 0 : 1).allowsHitTesting(!isRec)
            HStack(alignment: .bottom, spacing: 6) {
                Button { togglePanel(.emoji) } label: { Image(systemName: panel == .emoji ? "keyboard" : "face.smiling.inverse").font(.system(size: 24)).foregroundColor(Pal.onSurface).frame(width: 34, height: 52) }
                    .accessibilityIdentifier("emoji-btn").opacity(isRec ? 0 : 1).allowsHitTesting(!isRec)
                CEField(text: $text, focused: $focus, placeholder: "Сообщение")
                    .font(.system(size: 18)).padding(.vertical, 7).opacity(isRec ? 0 : 1).allowsHitTesting(!isRec)
                ZStack {
                    if canSend {
                        Button { submit() } label: { Image(systemName: editing == nil ? "arrow.up.circle.fill" : "checkmark.circle.fill").font(.system(size: 38)).foregroundColor(Pal.primary) }
                            .disabled(sending).transition(.scale.combined(with: .opacity))
                    } else {
                        HoldRecordButton(video: vmode == "video", cancelling: $holdCancel, lockProgress: $lockProg,
                            onToggle: { vmode = vmode == "video" ? "audio" : "video"; UIImpactFeedbackGenerator(style: .light).impactOccurred(); note = vmode == "video" ? "Кружок: удерживайте кнопку, чтобы записать" : "Голосовое: удерживайте кнопку, чтобы записать" },
                            onBegin: { beginHold() }, onEnd: { endHold($0) }, onLock: { lockedRec = true })
                            .transition(.scale.combined(with: .opacity))
                    }
                }.frame(width: 46, height: 52).animation(.easeOut(duration: 0.15), value: canSend)
            }
            .padding(.horizontal, 6)
            .overlay(alignment: .leading) {
                if isRec { recIndicator.frame(height: 52).padding(.leading, 10).padding(.trailing, 58).allowsHitTesting(false) }
            }
            .glass(RoundedRectangle(cornerRadius: 26, style: .continuous))
        }.padding(.horizontal, 10).padding(.vertical, 8)
    }

    private var composer: some View {
        VStack(spacing: 0) {
            if let r = reply { banner("Ответ", (r.s("text").isEmpty ? "Вложение" : plainCE(r.s("text"))), "arrowshape.turn.up.left") { reply = nil } }
            if let e = editing { banner("Редактирование", plainCE(e.s("text")), "pencil") { editing = nil; text = "" } }
            if cur.s("type") == "private", let from = cur.o("streakReq")?.s("from"), !from.isEmpty, streakCount == 0, !cur.b("streakOn") {
                StreakRequestBar(mine: from == meId, name: String((peer?.s("name") ?? "").split(separator: " ").first ?? "собеседником"),
                                 onAccept: { streak("accept") }, onDecline: { streak(from == meId ? "cancel" : "decline") })
            }
            ZStack {
                composerRow
                    .opacity(lockedRec ? 0 : 1).allowsHitTesting(!lockedRec)
                if lockedRec && (rec.recording || cam.active) {
                    HStack(spacing: 10) {
                        Button { endHold(false) } label: { Image(systemName: "trash").font(.system(size: 20)).foregroundColor(Pal.error).frame(width: 44, height: 44) }
                        recIndicator
                        Button { endHold(true) } label: { Image(systemName: "arrow.up.circle.fill").font(.system(size: 40)).foregroundColor(Pal.primary) }
                    }
                    .padding(.horizontal, 12).frame(height: 52).glass(RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.18), value: lockedRec)
            panelView
        }
    }

    private func banner(_ t: String, _ s: String, _ icon: String, _ close: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).foregroundColor(Pal.primary)
            VStack(alignment: .leading, spacing: 0) {
                Text(t).font(.system(size: 13, weight: .bold)).foregroundColor(Pal.primary)
                Text(s).font(.system(size: 14)).foregroundColor(Pal.onVariant).lineLimit(1)
            }
            Spacer()
            Button(action: close) { Image(systemName: "xmark").foregroundColor(Pal.onVariant) }
        }.padding(.horizontal, 16).padding(.vertical, 8).glass(RoundedRectangle(cornerRadius: 18, style: .continuous)).padding(.horizontal, 10)
    }

    // MARK: actions
    private func submit() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        if let e = editing {
            text = ""; editing = nil
            Task { do { _ = try await API.patch("/api/chats/\(id)/messages/\(e.s("id"))", ["text": t]); await st.refresh() } catch { note = error.localizedDescription } }
            return
        }
        var body: J = ["text": Plugins.shared.transform(t, me: st.me.s("name"))]
        if let r = reply { body["replyTo"] = r.s("id") }
        text = ""; reply = nil
        send(body, restore: t)
    }

    private func send(_ extra: J, restore: String? = nil) {
        var body = extra
        if body["text"] == nil { body["text"] = "" }
        if let r = reply, body["replyTo"] == nil { body["replyTo"] = r.s("id"); reply = nil }
        sending = true; note = ""
        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        Task {
            do { _ = try await API.post("/api/chats/\(id)/messages", body); await st.refresh() }
            catch { note = error.localizedDescription; if let r = restore { text = r } }
            sending = false
        }
    }

    private func sendAssets(_ list: [PHAsset]) {
        panel = nil; sending = true; note = ""
        Task {
            for a in list {
                do { let (n, d) = try await exportAsset(a); let att = try await API.uploadAtt(name: n, data: d); send(["attachment": att]) }
                catch { note = error.localizedDescription }
            }
            sending = false
        }
    }

    private func sendMoney(_ amount: Double, _ coinId: String? = nil) {
        var b: J = ["chatId": id, "amount": amount, "kind": coinId == nil ? "isk" : "coin"]
        if let c = coinId { b["coinId"] = c }
        Task { do { _ = try await API.post("/api/wallet/send", b); await st.refresh() } catch { note = error.localizedDescription } }
    }

    private func sendFile(_ u: URL) {
        Task {
            let ok = u.startAccessingSecurityScopedResource(); defer { if ok { u.stopAccessingSecurityScopedResource() } }
            guard let d = try? Data(contentsOf: u) else { return }
            do { let att = try await API.uploadAtt(name: u.lastPathComponent, data: d); send(["attachment": att]) } catch { note = error.localizedDescription }
        }
    }

    private var recIndicator: some View {
        TimelineView(.periodic(from: .now, by: 0.07)) { _ in
            HStack(spacing: 10) {
                PulseDot()
                let secs = cam.active ? Int(cam.seconds) : rec.seconds
                Text(String(format: "%d:%02d", secs / 60, secs % 60)).font(.system(size: 17, weight: .semibold)).monospacedDigit().foregroundColor(Pal.onSurface)
                if cam.active { Spacer(minLength: 0) }
                else {
                    HStack(spacing: 2) {
                        ForEach(Array(rec.levels.enumerated()), id: \.offset) { _, l in
                            Capsule().fill(Pal.primary).frame(width: 3, height: 4 + CGFloat(l) * 22)
                        }
                    }.frame(maxWidth: .infinity, alignment: .trailing).frame(height: 28).clipped()
                }
                if !lockedRec {
                    Text(holdCancel ? "Отпустите — отмена" : "‹ Влево — отмена").font(.system(size: 13, weight: .semibold)).foregroundColor(holdCancel ? Pal.error : Pal.onVariant).lineLimit(1)
                }
            }.padding(.leading, 6)
        }
    }

    private func beginHold() -> Bool {
        let ok = vmode == "video" ? cam.begin { u, sec in finishCircle(u, sec) } : rec.begin()
        if !ok { note = vmode == "video" ? "Разрешите камеру и микрофон, затем снова удерживайте кнопку" : "Разрешите микрофон, затем снова удерживайте кнопку" }
        else { note = ""; Task { _ = try? await API.post("/api/chats/\(id)/typing", ["kind": vmode == "video" ? "video" : "voice"]) } }
        return ok
    }

    private func endHold(_ sendIt: Bool) {
        if cam.active { cam.stop(send: sendIt) }
        else if rec.recording { if sendIt { finishVoice() } else { rec.cancel() } }
        holdCancel = false; lockProg = 0; lockedRec = false
    }

    private func finishCircle(_ u: URL?, _ sec: Double) {
        guard let u = u else { return }
        defer { try? FileManager.default.removeItem(at: u) }
        if sec < 1 { note = "Слишком короткое видео"; return }
        guard let d = try? Data(contentsOf: u) else { return }
        Task {
            do { var att = try await API.uploadAtt(name: "circle.mp4", data: d, extra: ["round": true]); att["round"] = true; att["duration"] = (sec * 10).rounded() / 10; send(["attachment": att]) }
            catch { note = error.localizedDescription }
        }
    }

    private func finishVoice() {
        let secs = rec.elapsed, wf = rec.waveform
        guard let d = rec.stop() else { return }
        if secs < 0.8 { note = "Слишком короткое сообщение"; return }
        Task {
            do { var att = try await API.uploadAtt(name: "voice.m4a", data: d, extra: ["voice": true]); att["voice"] = true; att["duration"] = (secs * 10).rounded() / 10; if !wf.isEmpty { att["waveform"] = wf }; send(["attachment": att]) }
            catch { note = error.localizedDescription }
        }
    }

    private func sendGeo() {
        locator.get { c in
            guard let c = c else { note = "Не удалось определить место"; return }
            send(["geo": ["lat": c.latitude, "lon": c.longitude, "label": "Моё местоположение"] as J])
        }
    }

    private func react(_ m: J, _ e: String) {
        Task { _ = try? await API.post("/api/chats/\(id)/messages/\(m.s("id"))/reactions", ["reaction": e]); await st.refresh() }
    }
    private func vote(_ m: J, _ i: Int) {
        Task { _ = try? await API.post("/api/chats/\(id)/messages/\(m.s("id"))/vote", ["option": i]); await st.refresh() }
    }
    private func check(_ m: J, _ i: Int) {
        Task { _ = try? await API.post("/api/chats/\(id)/messages/\(m.s("id"))/check", ["item": i]); await st.refresh() }
    }
    private func delete(_ m: J) {
        Task { _ = try? await API.delete("/api/chats/\(id)/messages/\(m.s("id"))"); await st.refresh() }
    }
    private func chatAct(_ a: String) {
        Task { _ = try? await API.patch("/api/chats/\(id)", ["action": a]); await st.refresh(); if a == "clear" { await st.refresh() } }
    }
    private func markRead() { if !Store.demo { Task { _ = try? await API.post("/api/chats/\(id)/read") } } }

    @State private var lastPing = Date.distantPast
    private func typingPing() {
        guard !Store.demo, canSend, Date().timeIntervalSince(lastPing) > 3 else { return }
        lastPing = Date()
        Task { _ = try? await API.post("/api/chats/\(id)/typing") }
    }

    private func watch() async {
        markRead()
        guard !Store.demo else { return }
        while !Task.isCancelled {
            if let d = try? await API.get("/api/typing") {
                let t = d.o("chats")?.o(id)
                typing = t?.b("typing") ?? false
            }
            try? await Task.sleep(nanoseconds: 2_000_000_000)
        }
    }
}

enum ChatPanel { case attach, emoji }

struct MsgRow: Identifiable { let id: String; let day: String?; let msg: J? }
struct StrBox: Identifiable { let id: String }
struct GiftSel: Identifiable { let g: J; let own: Bool; let owner: String; var id: String { g.s("id") } }

func dayLabel(_ iso: String) -> String {
    let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    guard let d = f.date(from: iso) ?? ISO8601DateFormatter().date(from: iso) else { return "" }
    let c = Calendar.current
    if c.isDateInToday(d) { return "Сегодня" }
    if c.isDateInYesterday(d) { return "Вчера" }
    let o = DateFormatter(); o.locale = Locale(identifier: "ru_RU"); o.dateFormat = "d MMMM"
    return o.string(from: d)
}

// MARK: - message bubble

/// The bubble hugs its content: width = the widest child (text wraps at the offered width), the time row sits at the trailing edge
/// and never stretches the cloud (no empty gaps next to short messages).
struct BubbleLayout: Layout {
    var spacing: CGFloat = 5
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let free = ProposedViewSize(width: proposal.width, height: nil)
        var w: CGFloat = 0, h: CGFloat = 0
        for (i, s) in subviews.enumerated() {
            let z = i == subviews.count - 1 ? s.sizeThatFits(.unspecified) : s.sizeThatFits(free)
            w = max(w, z.width); h += z.height + (i > 0 ? spacing : 0)
        }
        if let pw = proposal.width { w = min(w, pw) }
        return CGSize(width: w, height: h)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for (i, s) in subviews.enumerated() {
            let last = i == subviews.count - 1
            let z = last ? s.sizeThatFits(.unspecified) : s.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            let x = last ? bounds.maxX - z.width : bounds.minX
            s.place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: ProposedViewSize(width: z.width, height: z.height))
            y += z.height + spacing
        }
    }
}

struct Bubble: View {
    let m: J
    let mine: Bool
    let all: [J]
    let meId: String
    var react: (String) -> Void = { _ in }
    var vote: (Int) -> Void = { _ in }
    var check: (Int) -> Void = { _ in }
    var open: (String) -> Void = { _ in }
    var openFile: (J) -> Void = { _ in }
    var onGift: (J) -> Void = { _ in }
    var onButton: (String, String) -> Void = { _, _ in }
    @State private var packOpen: String? = nil

    private var fg: Color { mine ? Pal.onPrimary : Pal.onSurface }
    private var sub: Color { mine ? Pal.onPrimary.opacity(0.75) : Pal.onVariant }

    var body: some View {
        if let s = m["sticker"] as? J { stickerBody(s) }
        else if m["attachment"] == nil && m["poll"] == nil && m["list"] == nil && m["geo"] == nil && m["call"] == nil && m["replyTo"] == nil && m["buttons"] == nil && (1...3).contains(emojiOnlyCount(m.s("text"), ce: m.o("ce"))) { bigEmojiBody }
        else if m["gift"] is J && m["call"] == nil { GiftMessageCard(m: m, mine: mine, onTap: onGift) }
        else if isRoundOnly { roundBody }
        else { regularBody }
    }

    private var isRoundOnly: Bool {
        guard let a = m["attachment"] as? J, a.b("round"), m.s("text").isEmpty else { return false }
        func has(_ k: String) -> Bool { guard let v = m[k] else { return false }; return !(v is NSNull) }
        return !has("poll") && !has("list") && !has("geo") && !has("call") && !has("replyTo") && !has("fwd") && !has("gift") && !has("wallet")
    }

    private var roundBody: some View {
        let a = (m["attachment"] as? J) ?? [:]
        return HStack {
            if mine { Spacer(minLength: 40) }
            RoundVideoView(url: a.s("url"), duration: a.d("duration"), time: clock(m.s("createdAt")), read: mine, mine: mine)
            if !mine { Spacer(minLength: 40) }
        }
    }

    private func stickerBody(_ s: J) -> some View {
        HStack {
            if mine { Spacer(minLength: 56) }
            VStack(alignment: mine ? .trailing : .leading, spacing: 2) {
                Button { if !s.s("pack").isEmpty { packOpen = s.s("pack") } } label: {
                    Group {
                        if !s.s("url").isEmpty && s.s("url") != "null", let u = API.url(s.s("url")) {
                            AnimatedImage(url: u).frame(width: 160, height: 160)
                        } else { Text(s.s("e").isEmpty ? s.s("emoji") : s.s("e")).font(.system(size: 96)) }
                    }
                }.buttonStyle(.plain)
                Text(clock(m.s("createdAt"))).font(.system(size: 11)).foregroundColor(Pal.onVariant).padding(.horizontal, 8).padding(.vertical, 2).glass(Capsule())
            }
            if !mine { Spacer(minLength: 56) }
        }
        .onAppear {
            let snd = s.s("sound")
            if !snd.isEmpty, snd != "null", isoAge(m.s("createdAt")) < 8, StickerSound.shared.markPlayed(m.s("id")) { StickerSound.shared.play(snd) }
        }
        .fullScreenCover(item: Binding(get: { packOpen.map { StrBox(id: $0) } }, set: { if $0 == nil { packOpen = nil } })) { b in PackSheet(packId: b.id) }
    }

    private var bigEmojiBody: some View {
        let n = emojiOnlyCount(m.s("text"), ce: m.o("ce"))
        return HStack {
            if mine { Spacer(minLength: 56) }
            VStack(alignment: mine ? .trailing : .leading, spacing: 2) {
                MessageText(text: m.s("text").trimmingCharacters(in: .whitespacesAndNewlines), ce: m.o("ce"), size: n == 1 ? 76 : n == 2 ? 58 : 46)
                Text(clock(m.s("createdAt"))).font(.system(size: 11)).foregroundColor(Pal.onVariant).padding(.horizontal, 8).padding(.vertical, 2).glass(Capsule())
            }
            if !mine { Spacer(minLength: 56) }
        }
    }

    private var regularBody: some View {
        HStack(alignment: .bottom) {
            if mine { Spacer(minLength: 56) }
            BubbleLayout {
                if let f = m["fwd"] as? J { Label("Переслано от " + (f.s("name").isEmpty ? "пользователя" : f.s("name")), systemImage: "arrowshape.turn.up.right").font(.system(size: 13, weight: .semibold)).foregroundColor(sub) }
                if let rid = m["replyTo"] as? String, let r = all.first(where: { $0.s("id") == rid }) { quote(r) }
                if let c = m["call"] as? J { callCard(c) }
                attachment
                if let p = m["poll"] as? J { pollView(p) }
                if let l = m["list"] as? J { listView(l) }
                if let g = m["geo"] as? J { geoView(g) }
                if !m.s("text").isEmpty && m["call"] == nil { MessageText(text: m.s("text"), ce: m.o("ce"), size: 18, tint: mine ? .white : Pal.primary) }
                botButtons
                reactions
                HStack(spacing: 4) {
                    if m.b("edited") { Text("изменено").font(.system(size: 11)) }
                    Text(clock(m.s("createdAt"))).font(.system(size: 12))
                    if mine { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)) }
                }.foregroundColor(sub)
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(background)
            .foregroundColor(fg)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            if !mine { Spacer(minLength: 56) }
        }
    }

    private var background: some View {
        Group {
            if mine { LinearGradient(colors: [Pal.primary, Pal.primaryDeep], startPoint: .topLeading, endPoint: .bottomTrailing) }
            else { Pal.surface.opacity(0.94) }
        }
    }

    private func quote(_ r: J) -> some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2).fill(mine ? Pal.onPrimary : Pal.primary).frame(width: 3)
            Text(r.s("text").isEmpty ? "Вложение" : plainCE(r.s("text"))).font(.system(size: 14)).lineLimit(2).foregroundColor(sub)
        }.frame(height: 38).padding(.trailing, 4)
    }

    @ViewBuilder private var attachment: some View {
        if let a = m["attachment"] as? J {
            let u = a.s("url"), t = a.s("type"), n = a.s("name")
            if t.hasPrefix("image") || u.range(of: "\\.(png|jpe?g|webp|gif|heic)$", options: [.regularExpression, .caseInsensitive]) != nil {
                Button { open(u) } label: {
                    CImage(url: API.url(u)) { i in i.resizable().scaledToFill() } placeholder: { ZStack { Pal.containerHigh; ProgressView() } }
                        .frame(width: 250, height: 220).clipped().clipShape(RoundedRectangle(cornerRadius: 14))
                }.buttonStyle(.plain)
            } else if a.b("round") && (t.hasPrefix("video") || isVideoURL(u)) {
                RoundVideoView(url: u, duration: a.d("duration"), time: clock(m.s("createdAt")), read: mine)
            } else if t.hasPrefix("video") || isVideoURL(u) {
                Button { open(u) } label: {
                    ZStack {
                        VideoThumb(url: u).frame(width: 250, height: 180).clipShape(RoundedRectangle(cornerRadius: 14))
                        Image(systemName: "play.circle.fill").font(.system(size: 46)).foregroundColor(.white.opacity(0.92)).shadow(radius: 4)
                    }
                }.buttonStyle(.plain)
            } else if t.hasPrefix("audio") || u.range(of: "\\.(m4a|mp3|ogg|wav|aac|flac|opus)$", options: [.regularExpression, .caseInsensitive]) != nil {
                if a.b("voice") { VoiceBubble(url: u, duration: a.d("duration"), mine: mine) } else { AudioBubble(url: u, title: a.b("voice") ? "Голосовое сообщение" : (a.s("title").isEmpty ? n : a.s("title")), mine: mine) }
            } else if API.url(u) != nil {
                Button { openFile(a) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: fileIcon(n.isEmpty ? u : n)).font(.system(size: 22)).foregroundColor(mine ? Pal.primary : Pal.onPrimary)
                            .frame(width: 46, height: 46).background(mine ? Pal.onPrimary : Pal.primary).clipShape(Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(n.isEmpty ? "Файл" : n).font(.system(size: 16, weight: .semibold)).foregroundColor(fg).lineLimit(2)
                            Text(sizeString(a.i("size")) + (u.split(separator: ".").last.map { " · " + $0.uppercased() } ?? "")).font(.system(size: 13)).foregroundColor(sub)
                        }
                    }.frame(minWidth: 200, alignment: .leading)
                }
            }
        }
    }

    @ViewBuilder private var reactions: some View {
        if let r = m["reactions"] as? [String: Any], !r.isEmpty {
            let keys = r.keys.sorted()
            HStack(spacing: 6) {
                ForEach(keys, id: \.self) { k in
                    let users = (r[k] as? [String]) ?? []
                    if !users.isEmpty {
                        Button { react(k) } label: {
                            Text("\(k) \(users.count)").font(.system(size: 14, weight: .semibold))
                                .padding(.horizontal, 9).padding(.vertical, 3)
                                .background(users.contains(meId) ? (mine ? Color.white.opacity(0.3) : Pal.primaryContainer) : (mine ? Color.white.opacity(0.15) : Pal.containerHigh))
                                .clipShape(Capsule())
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
    }

    @ViewBuilder private var botButtons: some View {
        let bs = m.a("buttons")
        if !bs.isEmpty {
            VStack(spacing: 6) {
                ForEach(Array(bs.enumerated()), id: \.offset) { _, b in
                    Button { onButton(b.s("text"), b.s("data")) } label: {
                        Text(b.s("text")).font(.system(size: 15, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 38)
                            .background(mine ? Color.white.opacity(0.22) : Pal.primaryContainer).foregroundColor(mine ? .white : Pal.onPrimaryContainer).clipShape(RoundedRectangle(cornerRadius: 12))
                    }.buttonStyle(.plain)
                }
            }.frame(minWidth: 220)
        }
    }

    private func callCard(_ c: J) -> some View {
        let missed = ["rejected", "cancelled", "missed"].contains(c.s("status")) || c.i("duration") == 0
        let video = c.s("mode") == "video"
        return HStack(spacing: 12) {
            Image(systemName: video ? "video.fill" : (mine ? "phone.arrow.up.right.fill" : "phone.arrow.down.left.fill"))
                .font(.system(size: 20)).foregroundColor(.white).frame(width: 44, height: 44).background(missed ? Color(hex: "E5457A") : Color(hex: "22B573")).clipShape(Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(m.s("text").isEmpty ? (video ? "Видеозвонок" : "Аудиозвонок") : m.s("text")).font(.system(size: 17, weight: .semibold)).foregroundColor(fg)
                Text(mine ? "Исходящий" : "Входящий").font(.system(size: 13)).foregroundColor(sub)
            }
        }.frame(minWidth: 190, alignment: .leading)
    }

    private func pollView(_ p: J) -> some View {
        let opts = p.a("options"), total = max(1, opts.reduce(0) { $0 + (($1["v"] as? [Any])?.count ?? 0) })
        return VStack(alignment: .leading, spacing: 8) {
            Text(p.s("q")).font(.system(size: 17, weight: .bold))
            ForEach(Array(opts.enumerated()), id: \.offset) { i, o in
                let n = (o["v"] as? [Any])?.count ?? 0
                let on = ((o["v"] as? [String]) ?? []).contains(meId)
                Button { vote(i) } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack { Image(systemName: on ? "checkmark.circle.fill" : "circle"); Text(o.s("t")); Spacer(); Text("\(n * 100 / total)%").font(.system(size: 13)) }
                        ProgressView(value: Double(n), total: Double(total)).tint(mine ? .white : Pal.primary)
                    }
                }.buttonStyle(.plain)
            }
            Text(p.b("anonymous") ? "Анонимный опрос" : "Открытый опрос").font(.system(size: 12)).foregroundColor(sub)
        }.frame(minWidth: 220, alignment: .leading)
    }

    private func listView(_ l: J) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(l.s("title")).font(.system(size: 17, weight: .bold))
            ForEach(Array(l.a("items").enumerated()), id: \.offset) { i, it in
                Button { check(i) } label: {
                    HStack { Image(systemName: it.b("done") ? "checkmark.square.fill" : "square"); Text(it.s("t")).strikethrough(it.b("done")); Spacer() }
                }.buttonStyle(.plain)
            }
        }.frame(minWidth: 200, alignment: .leading)
    }

    private func geoView(_ g: J) -> some View {
        let url = URL(string: "https://maps.apple.com/?ll=\(g.d("lat")),\(g.d("lon"))&q=\(API.enc(g.s("label").isEmpty ? "Место" : g.s("label")))")
        return Link(destination: url ?? API.base) {
            HStack(spacing: 10) {
                Image(systemName: "mappin.circle.fill").font(.system(size: 34)).foregroundColor(mine ? .white : Pal.primary)
                VStack(alignment: .leading) { Text(g.s("label").isEmpty ? "Геопозиция" : g.s("label")).font(.system(size: 16, weight: .semibold)); Text(String(format: "%.4f, %.4f", g.d("lat"), g.d("lon"))).font(.system(size: 12)).foregroundColor(sub) }
            }.foregroundColor(fg)
        }
    }
}

func fileIcon(_ name: String) -> String {
    let e = name.split(separator: ".").last.map { $0.lowercased() } ?? ""
    switch e {
    case "pdf": return "doc.richtext.fill"
    case "zip", "rar", "7z", "gz": return "doc.zipper"
    case "mp3", "m4a", "wav", "flac", "ogg": return "music.note"
    case "xls", "xlsx", "csv": return "tablecells.fill"
    case "doc", "docx", "txt", "rtf": return "doc.text.fill"
    case "apk", "ipa": return "shippingbox.fill"
    default: return "doc.fill"
    }
}

func sizeString(_ b: Int) -> String { b <= 0 ? "" : b > 1_048_576 ? String(format: "%.1f МБ", Double(b) / 1_048_576) : "\(max(1, b / 1024)) КБ" }

struct AudioBubble: View {
    let url: String
    let title: String
    let mine: Bool
    @State private var player: AVPlayer? = nil
    @State private var playing = false
    var body: some View {
        HStack(spacing: 10) {
            Button { toggle() } label: {
                Image(systemName: playing ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 38)).foregroundColor(mine ? .white : Pal.primary)
            }.buttonStyle(.plain)
            Text(title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
        }.frame(minWidth: 180, alignment: .leading)
    }
    private func toggle() {
        if player == nil, let u = API.url(url) {
            try? AVAudioSession.sharedInstance().setCategory(.playback)
            player = AVPlayer(url: u)
            NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: player?.currentItem, queue: .main) { _ in playing = false; player?.seek(to: .zero) }
        }
        if playing { player?.pause() } else { player?.play() }
        playing.toggle()
    }
}

struct ImageViewer: View {
    let url: String
    var close: () -> Void
    @State private var scale: CGFloat = 1
    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            CImage(url: API.url(url)) { i in i.resizable().scaledToFit() } placeholder: { ProgressView().tint(.white) }
                .scaleEffect(scale).gesture(MagnificationGesture().onChanged { scale = max(1, $0) }.onEnded { _ in withAnimation { scale = 1 } })
            Button(action: close) { Image(systemName: "xmark.circle.fill").font(.system(size: 34)).foregroundColor(.white.opacity(0.9)).padding(20) }
        }
    }
}

// MARK: - sheets

struct PollSheet: View {
    @Environment(\.dismiss) private var dismiss
    var done: (J) -> Void
    @State private var q = ""
    @State private var opts = ["", ""]
    @State private var multi = false
    @State private var anon = false
    var body: some View {
        NavigationStack {
            Form {
                Section("Вопрос") { TextField("Что спросим?", text: $q) }
                Section("Варианты") {
                    ForEach(opts.indices, id: \.self) { i in TextField("Вариант \(i + 1)", text: $opts[i]) }
                    if opts.count < 10 { Button("Добавить вариант") { opts.append("") } }
                }
                Section { Toggle("Несколько ответов", isOn: $multi); Toggle("Анонимный", isOn: $anon) }
            }
            .navigationTitle("Новый опрос").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Отправить") {
                        done(["q": q, "options": opts.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }, "multi": multi, "anonymous": anon]); dismiss()
                    }.disabled(q.trimmingCharacters(in: .whitespaces).isEmpty || opts.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count < 2)
                }
            }
        }
    }
}

struct ListSheet: View {
    @Environment(\.dismiss) private var dismiss
    var done: (J) -> Void
    @State private var title = ""
    @State private var items = ["", ""]
    var body: some View {
        NavigationStack {
            Form {
                Section("Название") { TextField("Список дел", text: $title) }
                Section("Пункты") {
                    ForEach(items.indices, id: \.self) { i in TextField("Пункт \(i + 1)", text: $items[i]) }
                    if items.count < 30 { Button("Добавить пункт") { items.append("") } }
                }
            }
            .navigationTitle("Новый список").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Отправить") { done(["title": title, "items": items.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }]); dismiss() }
                        .disabled(items.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.isEmpty)
                }
            }
        }
    }
}

struct ForwardSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var st: Store
    let msg: J
    let fromChat: J
    @State private var done = false
    var body: some View {
        AppPage(title: "Переслать") {
            SectionCard {
                ForEach(st.chats.map(Box.init)) { c in
                    Button { forward(to: c.id) } label: {
                        HStack(spacing: 12) {
                            AvatarView(url: c.j.s("avatar"), initials: c.j.s("initials"), color: c.j.s("color"), size: 42)
                            Text(c.j.s("title")).foregroundColor(Pal.onSurface)
                            Spacer()
                        }.padding(.horizontal, 16).padding(.vertical, 8).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }
    }
    private func forward(to id: String) {
        var body: J = ["text": msg.s("text"), "forward": ["userId": msg.s("from")] as J]
        if let a = msg["attachment"] as? J { body["attachment"] = a }
        if let p = msg["poll"] as? J { body["poll"] = ["q": p.s("q"), "options": p.a("options").map { $0.s("t") }] as J }
        Task { _ = try? await API.post("/api/chats/\(id)/messages", body); await st.refresh(); dismiss() }
    }
}

struct SendMoneySheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var st: Store
    let chatId: String
    @State private var amount = ""
    @State private var err = ""
    private var value: Double { Double(amount.replacingOccurrences(of: ",", with: ".")) ?? 0 }
    var body: some View {
        AppPage(title: "Перевод", action: "Отправить", actionDisabled: value <= 0, onAction: {
            Task {
                do { _ = try await API.post("/api/wallet/send", ["chatId": chatId, "amount": value]); await st.refresh(); dismiss() }
                catch { err = error.localizedDescription }
            }
        }) {
            FSection(title: "Сумма в ISK") { TextField("0", text: $amount).keyboardType(.decimalPad).font(.system(size: 28, weight: .bold)).padding(16) }
            if !err.isEmpty { Text(err).foregroundColor(Pal.error).padding(.horizontal, 24) }
        }
    }
}

struct EmojiPanel: View {
    var pick: (String) -> Void
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(emojiSets, id: \.0) { set in
                    Text(set.0).font(.system(size: 14, weight: .bold)).foregroundColor(Pal.onVariant).padding(.horizontal, 16).padding(.top, 8)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 8), spacing: 6) {
                        ForEach(set.1, id: \.self) { e in Button { pick(e) } label: { Text(e).font(.system(size: 30)) }.buttonStyle(.plain) }
                    }.padding(.horizontal, 12)
                }
            }.padding(.bottom, 20)
        }.background(Pal.surface)
    }
}
