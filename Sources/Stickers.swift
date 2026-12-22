import SwiftUI
import PhotosUI
import AVFoundation
import UniformTypeIdentifiers

/// Stickers can carry a short sound: it plays when a fresh one is sent or arrives in the open chat, and on a tap in a set.
final class StickerSound {
    static let shared = StickerSound()
    private var player: AVPlayer?
    private var played = Set<String>()
    func markPlayed(_ id: String) -> Bool { played.insert(id).inserted }
    func stop() { player?.pause(); player = nil }
    func play(_ url: String) {
        guard !url.isEmpty, url != "null", let u = API.url(url) else { return }
        let p = AVPlayer(url: u)
        player = p
        p.play()
    }
}

/// Seconds since an ISO date string (large when it cannot be read).
func isoAge(_ iso: String) -> TimeInterval {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    guard let d = f.date(from: iso) ?? ISO8601DateFormatter().date(from: iso) else { return 9999 }
    return Date().timeIntervalSince(d)
}

/// Shrinks a picked picture to a sticker (512) or an emoji (128) and rounds the corners like the Android app.
func prepareSticker(_ d: Data, limit: CGFloat, round: Bool) -> Data? {
    guard let img = UIImage(data: d) else { return nil }
    let w = img.size.width, h = img.size.height
    guard w > 0, h > 0 else { return nil }
    let k = Swift.min(1, limit / Swift.max(w, h))
    let size = CGSize(width: (w * k).rounded(), height: (h * k).rounded())
    let f = UIGraphicsImageRendererFormat()
    f.scale = 1; f.opaque = false
    let out = UIGraphicsImageRenderer(size: size, format: f).image { _ in
        if round { UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: Swift.min(size.width, size.height) * 0.12).addClip() }
        img.draw(in: CGRect(origin: .zero, size: size))
    }
    return out.pngData()
}

/// A picked file ready to become a sticker: still pictures are shrunk to PNG, short videos and GIFs go as they are
/// (the server turns video into an animated WebP).
struct StickerFile { var name: String; var data: Data; var video: Bool; var thumb: Data }

func stickerFile(from it: PhotosPickerItem, limit: CGFloat, round: Bool) async -> StickerFile? {
    guard let d = try? await it.loadTransferable(type: Data.self) else { return nil }
    let t = it.supportedContentTypes
    if t.contains(where: { $0.conforms(to: .movie) }) {
        if d.count > 3 * 1024 * 1024 { return nil }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        try? d.write(to: tmp)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let g = AVAssetImageGenerator(asset: AVAsset(url: tmp)); g.appliesPreferredTrackTransform = true
        g.maximumSize = CGSize(width: 256, height: 256)
        let thumb = (try? g.copyCGImage(at: .zero, actualTime: nil)).flatMap { UIImage(cgImage: $0).pngData() } ?? Data()
        return StickerFile(name: "sticker.mp4", data: d, video: true, thumb: thumb)
    }
    if t.contains(where: { $0.conforms(to: .gif) }) {
        if d.count > 1024 * 1024 { return nil }
        return StickerFile(name: "sticker.gif", data: d, video: false, thumb: d)
    }
    guard let p = prepareSticker(d, limit: limit, round: round) else { return nil }
    return StickerFile(name: "sticker.png", data: p, video: false, thumb: p)
}

func uploadStickerFile(_ f: StickerFile, emoji: Bool) async throws -> String {
    if f.video { return try await API.uploadAtt(name: f.name, data: f.data, extra: ["sticker": "webp", "emoji": emoji]).s("url") }
    return try await API.upload(name: f.name, data: f.data)
}

struct PackThumb: View {
    let item: J
    var size: CGFloat = 46
    var body: some View {
        let url = item.s("url")
        let e = item.s("e").isEmpty ? item.s("emoji") : item.s("e")
        Group {
            if !url.isEmpty && url != "null", let u = API.url(url) {
                CImage(url: u) { i in i.resizable().scaledToFit() } placeholder: { Color.clear }
            } else {
                Text(e.isEmpty ? "🙂" : e).font(.system(size: size * 0.6))
            }
        }.frame(width: size, height: size)
    }
}

// MARK: pack page (opens by a tap on a sticker)

struct PackSheet: View {
    @EnvironmentObject var st: Store
    let packId: String
    @State private var pack: J? = nil
    @State private var owner = ""
    @State private var busy = false
    @State private var note = ""

    var body: some View {
        AppPage(title: pack?.s("title") ?? "Набор") {
            if let p = pack {
                let emoji = p.s("kind") == "emoji"
                let items = p.a("items")
                Text((emoji ? "Набор эмодзи" : "Набор стикеров") + " · \(items.count)" + (owner.isEmpty ? "" : " · " + owner))
                    .font(.system(size: 14)).foregroundColor(Pal.onVariant)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: emoji ? 56 : 84), spacing: 6)], spacing: 6) {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                        Button { StickerSound.shared.play(it.s("sound")) } label: { PackThumb(item: it, size: emoji ? 50 : 78) }.buttonStyle(.plain)
                    }
                }.padding(.horizontal, 16)
                if p.b("builtin") {
                    Text("Встроенный набор — он уже у вас").foregroundColor(Pal.onVariant).padding(.top, 8)
                } else {
                    Button { toggle(p) } label: {
                        Text(busy ? "…" : (p.b("installed") ? "Удалить набор" : "Добавить набор")).font(.system(size: 17, weight: .semibold))
                            .foregroundColor(p.b("installed") ? Pal.error : Pal.onPrimary).frame(maxWidth: .infinity).frame(height: 52)
                            .background(p.b("installed") ? Pal.container : Pal.primary).clipShape(Capsule())
                    }.disabled(busy).padding(.horizontal, 20).padding(.top, 8)
                }
                if !note.isEmpty { Text(note).font(.system(size: 14, weight: .semibold)).foregroundColor(Pal.onVariant) }
            } else {
                ProgressView().padding(40)
            }
        }
        .task { await load() }
    }

    private func load() async {
        guard let r = try? await API.get("/api/stickers/pack/" + API.enc(packId)), let p = r.o("pack") else { note = "Не удалось открыть набор"; return }
        pack = p
        owner = r.o("owner")?.s("name") ?? ""
        if p.s("kind") == "emoji" { CECache.shared.remember(p.a("items")) }
    }

    private func toggle(_ p: J) {
        busy = true
        Task {
            let on = !p.b("installed")
            do {
                _ = try await API.post("/api/stickers/install", ["pack": p.s("id"), "on": on])
                var x = p; x["installed"] = on; pack = x
                note = on ? "Набор добавлен" : "Набор удалён"
            } catch { note = error.localizedDescription }
            busy = false
        }
    }
}

// MARK: settings: stickers and emoji

struct StickersPage: View {
    @EnvironmentObject var st: Store
    @State private var packs: [J] = []
    @State private var loaded = false
    @State private var q = ""
    @State private var found: [J] = []
    @State private var creating = false
    @State private var tgImport = false
    @State private var openId: String? = nil
    @State private var editId: String? = nil

    var body: some View {
        SubPage(title: "Стикеры и эмодзи") {
            FSection(title: "Найти набор", footer: "Введите название набора или стикера, например «коты». Код набора тоже подойдёт.") {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundColor(Pal.onVariant)
                    TextField("Поиск", text: $q).textInputAutocapitalization(.never).autocorrectionDisabled()
                }.padding(.horizontal, 16).frame(height: 50)
                if !q.trimmingCharacters(in: .whitespaces).isEmpty && found.isEmpty {
                    Text("Ничего не найдено").font(.system(size: 14)).foregroundColor(Pal.onVariant).padding(.horizontal, 16).padding(.bottom, 12)
                }
                ForEach(Array(found.enumerated()), id: \.offset) { _, p in packRow(p) }
            }
            Button { tgImport = true } label: {
                Label("Перенести набор из Telegram", systemImage: "arrow.down.doc.fill").font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onPrimaryContainer)
                    .frame(maxWidth: .infinity).frame(height: 52).background(Pal.container).clipShape(Capsule())
            }.padding(.horizontal, 16)
            Button { creating = true } label: {
                Label("Создать свой набор", systemImage: "plus").font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onPrimaryContainer)
                    .frame(maxWidth: .infinity).frame(height: 52).background(Pal.primaryContainer).clipShape(Capsule())
            }.padding(.horizontal, 16)
            SectionLabel("Мои наборы · \(packs.count)")
            SectionCard {
                ForEach(Array(packs.enumerated()), id: \.offset) { _, p in packRow(p) }
                if loaded && packs.isEmpty { Text("Наборов пока нет").foregroundColor(Pal.onVariant).padding(20) }
            }
        }
        .task { await load() }
        .onChange(of: q) { v in search(v) }
        .fullScreenCover(isPresented: $creating, onDismiss: { Task { await load() } }) { PackCreatePage() }
        .fullScreenCover(isPresented: $tgImport, onDismiss: { Task { await load() } }) { TgImportPage() }
        .fullScreenCover(item: Binding(get: { editId.map { StrBox(id: $0) } }, set: { if $0 == nil { editId = nil } }), onDismiss: { Task { await load() } }) { b in PackEditPage(packId: b.id) }
        .fullScreenCover(item: Binding(get: { openId.map { StrBox(id: $0) } }, set: { if $0 == nil { openId = nil } }), onDismiss: { Task { await load() } }) { b in PackSheet(packId: b.id) }
    }

    private func packRow(_ p: J) -> some View {
        let items = p.a("items")
        let mine = p.s("ownerId") == st.me.s("id") && !st.me.s("id").isEmpty
        return Button { if mine { editId = p.s("id") } else { openId = p.s("id") } } label: {
            HStack(spacing: 12) {
                if let f = items.first { PackThumb(item: f, size: 46) } else { Color.clear.frame(width: 46, height: 46) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.s("title").isEmpty ? "Набор" : p.s("title")).font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onSurface).lineLimit(1)
                    Text((p.s("kind") == "emoji" ? "эмодзи" : "стикеры") + " · \(items.count)" + (p.b("builtin") ? " · встроенный" : "") + (mine ? " · ваш, можно менять" : ""))
                        .font(.system(size: 13)).foregroundColor(Pal.onVariant).lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundColor(Pal.onVariant)
            }.padding(.horizontal, 16).padding(.vertical, 8).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private func load() async {
        if let d = try? await API.get("/api/stickers") {
            packs = d.a("packs")
            for p in packs where p.s("kind") == "emoji" { CECache.shared.remember(p.a("items")) }
        }
        loaded = true
    }

    private func search(_ v: String) {
        let s = v.trimmingCharacters(in: .whitespaces)
        guard !s.isEmpty else { found = []; return }
        Task {
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard v == q else { return }
            if let d = try? await API.get("/api/stickers/search?q=" + API.enc(s)) { found = d.a("packs") }
        }
    }
}

// MARK: create a set

struct DraftSticker: Identifiable {
    let id = UUID()
    var data: Data
    var name2 = "sticker.png"
    var video = false
    var thumb = Data()
    var emoji = "🙂"
    var name = ""
    var sound: String? = nil
}

struct PackCreatePage: View {
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var emojiKind = false
    @State private var round = true
    @State private var picks: [PhotosPickerItem] = []
    @State private var drafts: [DraftSticker] = []
    @State private var busy = ""
    @State private var note = ""
    @State private var editId: String? = nil

    private var canCreate: Bool { busy.isEmpty && title.trimmingCharacters(in: .whitespaces).count >= 2 && !drafts.isEmpty }

    var body: some View {
        AppPage(title: "Новый набор", action: busy.isEmpty ? "Создать" : "…", actionDisabled: !canCreate, onAction: { create() }) {
            FSection(title: "Название набора") {
                TextField("Например, «Коты»", text: $title).font(.system(size: 18)).padding(18).onChange(of: title) { v in if v.count > 40 { title = String(v.prefix(40)) } }
            }
            Picker("", selection: $emojiKind) {
                Text("Стикеры").tag(false)
                Text("Эмодзи").tag(true)
            }.pickerStyle(.segmented).padding(.horizontal, 16)
            Toggle("Скруглить углы", isOn: $round).padding(.horizontal, 22).tint(Pal.primary)
            PhotosPicker(selection: $picks, maxSelectionCount: 120, matching: .any(of: [.images, .videos])) {
                Label("Добавить картинки, GIF и видео", systemImage: "photo.on.rectangle.angled").font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.primary)
                    .frame(maxWidth: .infinity).frame(height: 50).overlay(Capsule().stroke(Pal.primary.opacity(0.5), lineWidth: 1.5))
            }.padding(.horizontal, 16).disabled(!busy.isEmpty || drafts.count >= 120)
            Text((busy.isEmpty ? (emojiKind ? "Эмодзи" : "Стикеры") + " · \(drafts.count) из 120" : busy)).font(.system(size: 13)).foregroundColor(Pal.onVariant)
            if !note.isEmpty { Text(note).font(.system(size: 14, weight: .semibold)).foregroundColor(Pal.error).padding(.horizontal, 16) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 6)], spacing: 6) {
                ForEach(drafts) { d in
                    Button { editId = d.id.uuidString } label: {
                        VStack(spacing: 2) {
                            Group {
                                if let ui = UIImage(data: d.thumb.isEmpty ? d.data : d.thumb) { Image(uiImage: ui).resizable().scaledToFit() } else { Color.clear }
                            }.frame(width: 64, height: 64)
                            Text(d.sound == nil ? (d.emoji.isEmpty ? "🙂" : d.emoji) : (d.emoji.isEmpty ? "🙂" : d.emoji) + " ♪").font(.system(size: 12)).foregroundColor(Pal.onVariant)
                        }.padding(4).background(Pal.container).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }.buttonStyle(.plain)
                }
            }.padding(.horizontal, 14)
        }
        .onChange(of: picks) { items in addPicked(items) }
        .fullScreenCover(item: Binding(get: { editId.map { StrBox(id: $0) } }, set: { if $0 == nil { editId = nil } })) { b in
            DraftEditPage(draft: draftBinding(b.id), onRemove: { drafts.removeAll { $0.id.uuidString == b.id } })
        }
    }

    private func draftBinding(_ id: String) -> Binding<DraftSticker> {
        Binding(
            get: { drafts.first { $0.id.uuidString == id } ?? DraftSticker(data: Data()) },
            set: { n in if let i = drafts.firstIndex(where: { $0.id.uuidString == id }) { drafts[i] = n } }
        )
    }

    private func addPicked(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        let limit: CGFloat = emojiKind ? 128 : 512
        let r = round
        Task {
            for it in items {
                if drafts.count >= 120 { break }
                if let f = await stickerFile(from: it, limit: limit, round: r) { drafts.append(DraftSticker(data: f.data, name2: f.name, video: f.video, thumb: f.thumb)) } else { note = "Файл не подходит (видео до 3 МБ, GIF до 1 МБ)" }
            }
            picks = []
        }
    }

    private func create() {
        note = ""
        Task {
            do {
                var items: [J] = []
                for (i, d) in drafts.enumerated() {
                    busy = "Загрузка \(i + 1) из \(drafts.count)"
                    let url = try await uploadStickerFile(StickerFile(name: d.name2, data: d.data, video: d.video, thumb: d.thumb), emoji: emojiKind)
                    var it: J = ["url": url, "emoji": d.emoji.isEmpty ? "🙂" : d.emoji, "name": d.name]
                    if let s = d.sound { it["sound"] = s }
                    items.append(it)
                }
                _ = try await API.post("/api/stickers/create", ["title": title.trimmingCharacters(in: .whitespaces), "kind": emojiKind ? "emoji" : "sticker", "items": items])
                dismiss()
            } catch { busy = ""; note = error.localizedDescription }
        }
    }
}

/// Name, emoji and sound of one picture while a set is being created.
struct DraftEditPage: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var draft: DraftSticker
    var onRemove: () -> Void
    @State private var pickSound = false
    @State private var note = ""
    @State private var busy = false

    var body: some View {
        AppPage(title: "Картинка", action: "Готово", onAction: { dismiss() }) {
            if let ui = UIImage(data: draft.thumb.isEmpty ? draft.data : draft.thumb) { Image(uiImage: ui).resizable().scaledToFit().frame(height: 120) }
            FSection(title: "Название (для поиска)") { TextField("Название", text: $draft.name).padding(18) }
            FSection(title: "Эмодзи") { TextField("Эмодзи", text: $draft.emoji).padding(18) }
            soundBlock
            Button(role: .destructive) { onRemove(); dismiss() } label: {
                Text("Убрать из набора").font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.error).frame(maxWidth: .infinity).frame(height: 48)
            }
        }
        .fileImporter(isPresented: $pickSound, allowedContentTypes: [.audio]) { res in importSound(res) }
    }

    @ViewBuilder private var soundBlock: some View {
        FSection(title: "Звук", footer: "Короткий звук до 1,5 МБ: играет, когда стикер отправляют или получают.") {
            HStack(spacing: 10) {
                Button { pickSound = true } label: {
                    Label(busy ? "Загрузка…" : (draft.sound == nil ? "Добавить звук" : "Заменить звук"), systemImage: "speaker.wave.2.fill").font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.primary)
                }.disabled(busy)
                Spacer()
                if let s = draft.sound {
                    Button { StickerSound.shared.play(s) } label: { Image(systemName: "play.fill").foregroundColor(Pal.primary) }
                    Button { draft.sound = nil } label: { Text("Убрать").foregroundColor(Pal.error) }
                }
            }.padding(16)
            if !note.isEmpty { Text(note).font(.system(size: 13)).foregroundColor(Pal.error).padding(.horizontal, 16).padding(.bottom, 10) }
        }
    }

    private func importSound(_ res: Result<URL, Error>) {
        guard case .success(let url) = res else { return }
        busy = true; note = ""
        Task {
            let ok = url.startAccessingSecurityScopedResource()
            let d = try? Data(contentsOf: url)
            if ok { url.stopAccessingSecurityScopedResource() }
            guard let data = d else { note = "Не удалось прочитать файл"; busy = false; return }
            if data.count > 1_500_000 { note = "Звук должен быть не больше 1,5 МБ"; busy = false; return }
            let ext = url.pathExtension.isEmpty ? "mp3" : url.pathExtension.lowercased()
            do { draft.sound = try await API.upload(name: "snd.\(ext)", data: data) } catch { note = error.localizedDescription }
            busy = false
        }
    }
}

// MARK: edit own set

struct PackEditPage: View {
    @Environment(\.dismiss) private var dismiss
    let packId: String
    @State private var pack: J? = nil
    @State private var title = ""
    @State private var busy = false
    @State private var note = ""
    @State private var confirmDel = false
    @State private var picks: [PhotosPickerItem] = []
    @State private var item: J? = nil

    var body: some View {
        AppPage(title: "Мой набор") {
            if let p = pack {
                let its = p.a("items")
                FSection(title: "Название") {
                    HStack {
                        TextField("Название", text: $title).font(.system(size: 18))
                        Button("Сохранить") { rename() }.disabled(title.trimmingCharacters(in: .whitespaces).count < 2 || title.trimmingCharacters(in: .whitespaces) == p.s("title") || busy)
                            .font(.system(size: 15, weight: .semibold))
                    }.padding(18)
                }
                Text("Нажмите на картинку, чтобы изменить название, эмодзи, звук или заменить её. Изменения сразу увидят все, у кого есть набор.")
                    .font(.footnote).foregroundColor(Pal.onVariant).padding(.horizontal, 24)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 6)], spacing: 6) {
                    ForEach(Array(its.enumerated()), id: \.offset) { _, it in
                        Button { item = it } label: {
                            VStack(spacing: 2) {
                                PackThumb(item: it, size: 64)
                                Text(it.s("name").isEmpty ? "без названия" : it.s("name")).font(.system(size: 10)).foregroundColor(Pal.onVariant).lineLimit(1)
                            }.padding(4).frame(maxWidth: .infinity).background(Pal.container).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }.buttonStyle(.plain)
                    }
                }.padding(.horizontal, 14)
                PhotosPicker(selection: $picks, maxSelectionCount: 120, matching: .any(of: [.images, .videos])) {
                    Label(busy ? "Загрузка…" : "Добавить картинки, GIF и видео", systemImage: "plus").font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.primary)
                        .frame(maxWidth: .infinity).frame(height: 50).overlay(Capsule().stroke(Pal.primary.opacity(0.5), lineWidth: 1.5))
                }.padding(.horizontal, 16).disabled(busy || its.count >= 120)
                if !note.isEmpty { Text(note).font(.system(size: 14, weight: .semibold)).foregroundColor(Pal.error) }
                Button { confirmDel = true } label: {
                    Text("Удалить набор для всех").font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.error).frame(maxWidth: .infinity).frame(height: 48)
                }
            } else {
                ProgressView().padding(40)
            }
        }
        .task { await load() }
        .onChange(of: picks) { items in add(items) }
        .confirmationDialog("Удалить набор? Он исчезнет у всех пользователей.", isPresented: $confirmDel, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) { Task { _ = try? await API.post("/api/stickers/pack/\(packId)/delete"); dismiss() } }
            Button("Отмена", role: .cancel) {}
        }
        .fullScreenCover(item: Binding(get: { item.map { StrBox(id: $0.s("id")) } }, set: { if $0 == nil { item = nil } }), onDismiss: { Task { await load() } }) { _ in
            if let it = item { ItemEditPage(packId: packId, item: it, kindEmoji: pack?.s("kind") == "emoji") }
        }
    }

    private func load() async {
        guard let r = try? await API.get("/api/stickers/pack/" + API.enc(packId)), let p = r.o("pack") else { dismiss(); return }
        pack = p; title = p.s("title")
    }

    private func rename() {
        busy = true
        Task {
            do { _ = try await API.post("/api/stickers/pack/\(packId)/rename", ["title": title.trimmingCharacters(in: .whitespaces)]); await load() } catch { note = error.localizedDescription }
            busy = false
        }
    }

    private func add(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        let emoji = pack?.s("kind") == "emoji"
        busy = true; note = ""
        Task {
            do {
                var arr: [J] = []
                for it in items.prefix(120) {
                    if let f = await stickerFile(from: it, limit: emoji ? 128 : 512, round: true) {
                        let url = try await uploadStickerFile(f, emoji: emoji)
                        arr.append(["url": url, "emoji": "🙂", "name": ""])
                    }
                }
                if !arr.isEmpty { _ = try await API.post("/api/stickers/pack/\(packId)/add", ["items": arr]) }
                await load()
            } catch { note = error.localizedDescription }
            picks = []; busy = false
        }
    }
}

struct ItemEditPage: View {
    @Environment(\.dismiss) private var dismiss
    let packId: String
    let item: J
    let kindEmoji: Bool
    @State private var name = ""
    @State private var emo = ""
    @State private var newUrl: String? = nil
    @State private var snd: String? = nil
    @State private var sndChanged = false
    @State private var busy = false
    @State private var note = ""
    @State private var pick: PhotosPickerItem? = nil
    @State private var pickSound = false

    var body: some View {
        AppPage(title: "Изменить", action: "Сохранить", actionDisabled: busy, onAction: { save() }) {
            PackThumb(item: shown, size: 110)
            FSection(title: "Название (для поиска)") { TextField("Название", text: $name).padding(18) }
            FSection(title: "Эмодзи") { TextField("Эмодзи", text: $emo).padding(18) }
            PhotosPicker(selection: $pick, matching: .images) {
                Text(busy ? "Загрузка…" : (newUrl != nil ? "Картинка заменена ✓" : "Заменить картинку")).font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.primary)
                    .frame(maxWidth: .infinity).frame(height: 48).overlay(Capsule().stroke(Pal.primary.opacity(0.5), lineWidth: 1.5))
            }.padding(.horizontal, 16).disabled(busy)
            FSection(title: "Звук") {
                HStack(spacing: 10) {
                    Button { pickSound = true } label: {
                        Label(snd != nil ? "Заменить звук" : "Добавить звук", systemImage: "speaker.wave.2.fill").font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.primary)
                    }.disabled(busy)
                    Spacer()
                    if let s = snd {
                        Button { StickerSound.shared.play(s) } label: { Image(systemName: "play.fill").foregroundColor(Pal.primary) }
                        Button { snd = nil; sndChanged = true } label: { Text("Убрать").foregroundColor(Pal.error) }
                    }
                }.padding(16)
            }
            if !note.isEmpty { Text(note).font(.system(size: 14, weight: .semibold)).foregroundColor(Pal.error) }
            Button(role: .destructive) { remove() } label: {
                Text("Удалить из набора").font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.error).frame(maxWidth: .infinity).frame(height: 48)
            }
        }
        .onAppear {
            name = item.s("name")
            emo = item.s("emoji").isEmpty ? (item.s("e").isEmpty ? "🙂" : item.s("e")) : item.s("emoji")
            let s = item.s("sound"); snd = (s.isEmpty || s == "null") ? nil : s
        }
        .onChange(of: pick) { it in replace(it) }
        .fileImporter(isPresented: $pickSound, allowedContentTypes: [.audio]) { res in importSound(res) }
    }

    private var shown: J { var x = item; if let u = newUrl { x["url"] = u }; return x }

    private func replace(_ it: PhotosPickerItem?) {
        guard let it = it else { return }
        busy = true; note = ""
        Task {
            do {
                if let d = try await it.loadTransferable(type: Data.self), let p = prepareSticker(d, limit: kindEmoji ? 128 : 512, round: true) {
                    newUrl = try await API.upload(name: "sticker.png", data: p)
                } else { note = "Файл не подходит" }
            } catch { note = error.localizedDescription }
            pick = nil; busy = false
        }
    }

    private func importSound(_ res: Result<URL, Error>) {
        guard case .success(let url) = res else { return }
        busy = true; note = ""
        Task {
            let ok = url.startAccessingSecurityScopedResource()
            let d = try? Data(contentsOf: url)
            if ok { url.stopAccessingSecurityScopedResource() }
            guard let data = d else { note = "Не удалось прочитать файл"; busy = false; return }
            if data.count > 1_500_000 { note = "Звук должен быть не больше 1,5 МБ"; busy = false; return }
            let ext = url.pathExtension.isEmpty ? "mp3" : url.pathExtension.lowercased()
            do { snd = try await API.upload(name: "snd.\(ext)", data: data); sndChanged = true } catch { note = error.localizedDescription }
            busy = false
        }
    }

    private func save() {
        busy = true
        Task {
            do {
                var b: J = ["item": item.s("id"), "name": name, "emoji": emo]
                if let u = newUrl { b["url"] = u }
                if sndChanged { b["sound"] = snd ?? "" }
                _ = try await API.post("/api/stickers/pack/\(packId)/edit", b)
                dismiss()
            } catch { note = error.localizedDescription }
            busy = false
        }
    }

    private func remove() {
        Task { _ = try? await API.post("/api/stickers/pack/\(packId)/remove", ["item": item.s("id")]); dismiss() }
    }
}

// MARK: bots (Bot Studio)

struct BotsPage: View {
    @EnvironmentObject var st: Store
    @State private var bots: [J] = []
    @State private var loaded = false
    @State private var edit: J? = nil
    @State private var creating = false

    var body: some View {
        SubPage(title: "Боты") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Bot Studio").font(.system(size: 20, weight: .bold)).foregroundColor(Pal.onPrimaryContainer)
                Text("Бот получает API-ключ и адрес мини-приложения (http / https).").foregroundColor(Pal.onPrimaryContainer.opacity(0.8))
                Button { creating = true } label: {
                    Label("Создать бота", systemImage: "plus").font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.onPrimary)
                        .frame(maxWidth: .infinity).frame(height: 48).background(Pal.primary).clipShape(Capsule())
                }
            }.padding(18).frame(maxWidth: .infinity, alignment: .leading).background(Pal.primaryContainer).clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous)).padding(.horizontal, 16)
            if loaded && bots.isEmpty {
                Text("У вас ещё нет ботов").font(.system(size: 18, weight: .semibold)).foregroundColor(Pal.onSurface).padding(.top, 20)
                Text("Нажмите «Создать бота», чтобы получить API-ключ").foregroundColor(Pal.onVariant)
            }
            SectionCard {
                ForEach(Array(bots.enumerated()), id: \.offset) { _, b in
                    let u = b.o("user") ?? [:]
                    HStack(spacing: 12) {
                        Button { edit = b } label: {
                            HStack(spacing: 12) {
                                AvatarView(url: u.s("avatar"), initials: initialsOf(b.s("name")), color: u.s("color").isEmpty ? "6D4FE0" : u.s("color"), size: 44)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(b.s("name")).font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onSurface).lineLimit(1)
                                    Text("@" + b.s("username") + " · " + ((b["enabled"] as? Bool ?? true) ? "работает" : "выключен") + ((b.o("app")?.b("enabled") ?? false) ? " · мини-приложение" : ""))
                                        .font(.system(size: 13)).foregroundColor(Pal.onVariant).lineLimit(1)
                                }
                                Spacer()
                            }.contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        if !u.s("id").isEmpty {
                            Button("Открыть") { openChat(u.s("id")) }.font(.system(size: 15, weight: .semibold))
                        }
                    }.padding(.horizontal, 16).padding(.vertical, 8)
                }
            }
        }
        .task { await load() }
        .fullScreenCover(isPresented: $creating, onDismiss: { Task { await load() } }) { BotEditPage(bot: nil) }
        .fullScreenCover(item: Binding(get: { edit.map { StrBox(id: $0.s("id")) } }, set: { if $0 == nil { edit = nil } }), onDismiss: { Task { await load() } }) { _ in
            BotEditPage(bot: edit)
        }
    }

    private func load() async {
        if let d = try? await API.get("/api/bots") { bots = d.a("bots") }
        loaded = true
    }

    private func openChat(_ userId: String) {
        Task {
            if let r = try? await API.post("/api/bots/start", ["userId": userId]), !r.s("chatId").isEmpty {
                await st.refresh(); st.tab = 0; st.openChatId = r.s("chatId")
            }
        }
    }
}

struct BotEditPage: View {
    @EnvironmentObject var st: Store
    @Environment(\.dismiss) private var dismiss
    let bot: J?
    @State private var name = ""
    @State private var username = ""
    @State private var about = ""
    @State private var start = "Добро пожаловать!"
    @State private var appUrl = ""
    @State private var busy = false
    @State private var note = ""
    @State private var confirmDel = false
    @State private var copied = false

    private var isNew: Bool { (bot?.s("id") ?? "").isEmpty }
    private var token: String { bot?.s("token") ?? "" }
    private var urlOk: Bool { appUrl.isEmpty || appUrl.range(of: "^https?://\\S{3,}$", options: [.regularExpression, .caseInsensitive]) != nil }
    private var canSave: Bool { !busy && urlOk && name.trimmingCharacters(in: .whitespaces).count >= 2 && (!isNew || username.count >= 4) }

    var body: some View {
        AppPage(title: isNew ? "Новый бот" : "Бот", action: isNew ? "Создать" : "Сохранить", actionDisabled: !canSave, onAction: { save() }) {
            FSection(title: "Название") { TextField("Название", text: $name).padding(18).onChange(of: name) { v in if v.count > 40 { name = String(v.prefix(40)) } } }
            FSection(title: "Username", footer: isNew ? "От 4 символов: буквы, цифры и _" : "Username бота менять нельзя") {
                HStack(spacing: 4) {
                    Text("@").foregroundColor(Pal.onVariant)
                    TextField("username", text: $username).textInputAutocapitalization(.never).autocorrectionDisabled().disabled(!isNew)
                        .onChange(of: username) { v in
                            let f = String(v.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "_" }.prefix(24))
                            if f != v { username = f }
                        }
                }.padding(18)
            }
            FSection(title: "Описание") { TextField("Описание", text: $about, axis: .vertical).padding(18) }
            FSection(title: "Ответ на /start") { TextField("Ответ", text: $start, axis: .vertical).padding(18) }
            FSection(title: "Мини-приложение (http / https)") {
                TextField("https://example.com/app", text: $appUrl).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL).padding(18)
            }
            if !urlOk { Text("Адрес должен начинаться с http:// или https://").font(.footnote).foregroundColor(Pal.error).padding(.horizontal, 24) }
            if !isNew && !token.isEmpty {
                FSection(title: "API-ключ", footer: "Сообщения: GET /api/botapi/<ключ>/getUpdates?offset=0\nОтвет: POST /api/botapi/<ключ>/sendMessage {\"chatId\":\"…\",\"text\":\"…\"}") {
                    Text(token).font(.system(size: 12, design: .monospaced)).foregroundColor(Pal.onSurface).textSelection(.enabled).padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 10) {
                        Button { UIPasteboard.general.string = token; copied = true } label: { Text(copied ? "Скопировано" : "Копировать").font(.system(size: 15, weight: .semibold)) }
                        Spacer()
                        Button { regen() } label: { Text("Новый ключ").font(.system(size: 15, weight: .semibold)).foregroundColor(Pal.error) }
                    }.padding(.horizontal, 16).padding(.bottom, 14)
                }
            } else if isNew {
                Text("API-ключ появится сразу после создания.").font(.footnote).foregroundColor(Pal.onVariant)
            }
            if !note.isEmpty { Text(note).font(.system(size: 14, weight: .semibold)).foregroundColor(Pal.error).padding(.horizontal, 16) }
            if !isNew {
                Button { toggle() } label: {
                    Text((bot?["enabled"] as? Bool ?? true) ? "Выключить бота" : "Включить бота").font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.primary).frame(maxWidth: .infinity).frame(height: 48)
                }
                Button { confirmDel = true } label: {
                    Text("Удалить бота").font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.error).frame(maxWidth: .infinity).frame(height: 48)
                }
            }
        }
        .onAppear {
            guard let b = bot else { return }
            name = b.s("name"); username = b.s("username"); about = b.s("about")
            start = b.s("startMessage").isEmpty ? "Добро пожаловать!" : b.s("startMessage"); appUrl = b.s("appUrl")
        }
        .confirmationDialog("Бот и его чаты будут удалены без возможности восстановления.", isPresented: $confirmDel, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) { remove() }
            Button("Отмена", role: .cancel) {}
        }
    }

    private func save() {
        busy = true; note = ""
        Task {
            do {
                var body: J = ["name": name.trimmingCharacters(in: .whitespaces), "about": about.trimmingCharacters(in: .whitespaces), "startMessage": start, "appUrl": appUrl]
                if isNew { body["username"] = username; _ = try await API.post("/api/bots", body) }
                else { _ = try await API.patch("/api/bots/\(bot?.s("id") ?? "")", body) }
                await st.refresh(); dismiss()
            } catch { note = error.localizedDescription }
            busy = false
        }
    }

    private func regen() {
        Task { do { _ = try await API.patch("/api/bots/\(bot?.s("id") ?? "")", ["regenToken": true]); dismiss() } catch { note = error.localizedDescription } }
    }

    private func toggle() {
        let on = !(bot?["enabled"] as? Bool ?? true)
        Task { do { _ = try await API.patch("/api/bots/\(bot?.s("id") ?? "")", ["enabled": on]); dismiss() } catch { note = error.localizedDescription } }
    }

    private func remove() {
        Task { do { _ = try await API.delete("/api/bots/\(bot?.s("id") ?? "")"); await st.refresh(); dismiss() } catch { note = error.localizedDescription } }
    }
}
