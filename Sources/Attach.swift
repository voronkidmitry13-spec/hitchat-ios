import SwiftUI
import Photos
import MapKit
import AVFoundation

// MARK: - gallery data

final class GalleryModel: ObservableObject {
    @Published var assets: [PHAsset] = []
    @Published var status: PHAuthorizationStatus = .notDetermined

    func load() {
        status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .notDetermined {
            PHPhotoLibrary.requestAuthorization(for: .readWrite) { s in
                DispatchQueue.main.async { self.status = s; self.fetch() }
            }
        } else { fetch() }
    }

    private func fetch() {
        guard status == .authorized || status == .limited else { return }
        let o = PHFetchOptions()
        o.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        o.fetchLimit = 150
        let r = PHAsset.fetchAssets(with: o)
        var out: [PHAsset] = []
        r.enumerateObjects { a, _, _ in out.append(a) }
        assets = out
    }
}

struct AssetThumb: View {
    let asset: PHAsset
    @State private var img: UIImage? = nil
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color(UIColor.secondarySystemFill)
            if let i = img { Image(uiImage: i).resizable().scaledToFill() }
            if asset.mediaType == .video {
                Label(String(format: "%d:%02d", Int(asset.duration) / 60, Int(asset.duration) % 60), systemImage: "play.fill").font(.system(size: 11, weight: .bold)).foregroundColor(.white)
                    .padding(.horizontal, 6).padding(.vertical, 2).background(.black.opacity(0.5)).clipShape(Capsule()).padding(4)
            }
        }
        .clipped()
        .onAppear {
            let o = PHImageRequestOptions(); o.deliveryMode = .opportunistic; o.resizeMode = .fast; o.isNetworkAccessAllowed = true
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 300, height: 300), contentMode: .aspectFill, options: o) { i, _ in if let i = i { DispatchQueue.main.async { img = i } } }
        }
    }
}

/// Turns a gallery asset into something the server accepts: a JPEG (HEIC converted) or an MP4.
func exportAsset(_ a: PHAsset) async throws -> (String, Data) {
    if a.mediaType == .video {
        let session: AVAssetExportSession = try await withCheckedThrowingContinuation { c in
            let o = PHVideoRequestOptions(); o.isNetworkAccessAllowed = true
            PHImageManager.default().requestExportSession(forVideo: a, options: o, exportPreset: AVAssetExportPresetMediumQuality) { s, _ in
                if let s = s { c.resume(returning: s) } else { c.resume(throwing: API.Err(msg: "Не удалось прочитать видео")) }
            }
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("v-\(UUID().uuidString).mp4")
        session.outputURL = url; session.outputFileType = .mp4
        await session.export()
        guard session.status == .completed, let d = try? Data(contentsOf: url) else { throw API.Err(msg: "Не удалось подготовить видео") }
        try? FileManager.default.removeItem(at: url)
        return ("video.mp4", d)
    }
    let data: Data = try await withCheckedThrowingContinuation { c in
        let o = PHImageRequestOptions(); o.isNetworkAccessAllowed = true; o.deliveryMode = .highQualityFormat
        PHImageManager.default().requestImageDataAndOrientation(for: a, options: o) { d, _, _, _ in
            if let d = d { c.resume(returning: d) } else { c.resume(throwing: API.Err(msg: "Не удалось прочитать фото")) }
        }
    }
    guard let ui = UIImage(data: data) else { throw API.Err(msg: "Не удалось прочитать фото") }
    let maxSide: CGFloat = 2048
    let k = min(1, maxSide / max(ui.size.width, ui.size.height))
    let img: UIImage
    if k < 1 {
        let r = UIGraphicsImageRenderer(size: CGSize(width: ui.size.width * k, height: ui.size.height * k))
        img = r.image { _ in ui.draw(in: CGRect(origin: .zero, size: CGSize(width: ui.size.width * k, height: ui.size.height * k))) }
    } else { img = ui }
    guard let jpg = img.jpegData(compressionQuality: 0.85) else { throw API.Err(msg: "Не удалось подготовить фото") }
    return ("photo.jpg", jpg)
}

// MARK: - the attach panel (replaces the keyboard, like in the Android app)

enum AttachTab: String, CaseIterable {
    case gallery = "Галерея", file = "Файл", place = "Место", poll = "Опрос", music = "Музыка", list = "Список", money = "Перевод"
    var icon: String {
        switch self {
        case .gallery: return "photo.on.rectangle"
        case .file: return "doc.fill"
        case .place: return "mappin.and.ellipse"
        case .poll: return "chart.bar.fill"
        case .music: return "music.note"
        case .list: return "checklist"
        case .money: return "diamond.fill"
        }
    }
}

struct AttachPanel: View {
    let canMoney: Bool
    var onAssets: ([PHAsset]) -> Void
    var onPickFile: () -> Void
    var onPickAudio: () -> Void
    var onGeo: (Double, Double, String) -> Void
    var onPoll: (J) -> Void
    var onList: (J) -> Void
    var onMoney: (Double, String?) -> Void

    @AppStorage("attach.tab") private var tabRaw = AttachTab.gallery.rawValue
    private var tab: AttachTab { AttachTab(rawValue: tabRaw) ?? .gallery }
    private var tabs: [AttachTab] { AttachTab.allCases.filter { $0 != .money || canMoney } }

    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                switch tab {
                case .gallery: GalleryTab(onSend: onAssets)
                case .file: PickTab(icon: "doc.fill", title: "Файлы", text: "Выберите документы, архивы, PDF, любые файлы до 25 МБ", button: "Выбрать файлы", action: onPickFile)
                case .place: PlaceTab(onGeo: onGeo)
                case .poll: PollForm(onCreate: onPoll)
                case .music: PickTab(icon: "music.note", title: "Музыка", text: "Отправьте песню или любой аудиофайл", button: "Выбрать аудио", action: onPickAudio)
                case .list: ListForm(onCreate: onList)
                case .money: MoneyForm(onSend: onMoney)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // floating switcher: only the active tab is a filled button
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(tabs, id: \.self) { t in
                        let on = t == tab
                        Button { tabRaw = t.rawValue } label: {
                            HStack(spacing: 5) {
                                Image(systemName: t.icon).font(.system(size: 18, weight: .semibold))
                                if on { Text(t.rawValue).font(.system(size: 13, weight: .bold)).lineLimit(1) }
                            }
                            .foregroundColor(on ? Pal.onPrimary : Pal.onVariant)
                            .padding(.horizontal, on ? 12 : 10).frame(height: 40)
                            .background(on ? Pal.primary : Color.clear).clipShape(Capsule())
                        }.buttonStyle(.plain).accessibilityIdentifier("atab-" + t.rawValue)
                    }
                }.padding(6)
            }
            .glass(Capsule()).padding(.horizontal, 12).padding(.bottom, 8)
            .frame(maxWidth: 430)
        }
        .frame(height: 330)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

struct GalleryTab: View {
    var onSend: ([PHAsset]) -> Void
    @StateObject private var g = GalleryModel()
    @State private var picked: [String] = []

    var body: some View {
        ZStack(alignment: .bottom) {
            if g.status == .denied || g.status == .restricted {
                VStack(spacing: 10) {
                    Text("Разрешите доступ к фото в настройках iPhone, чтобы выбирать их здесь").multilineTextAlignment(.center).foregroundColor(Pal.onVariant)
                    Button("Открыть настройки") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
                }.padding(24).frame(maxHeight: .infinity)
            } else if g.assets.isEmpty {
                Text(g.status == .notDetermined ? "Загрузка…" : "Нет фото и видео").foregroundColor(Pal.onVariant).frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 3), spacing: 2) {
                        ForEach(g.assets, id: \.localIdentifier) { a in
                            let sel = picked.firstIndex(of: a.localIdentifier)
                            Color.clear.aspectRatio(1, contentMode: .fit).overlay(AssetThumb(asset: a)).clipped()
                                .overlay(alignment: .topTrailing) {
                                    ZStack {
                                        Circle().fill(sel != nil ? Pal.primary : Color.black.opacity(0.25)).frame(width: 24, height: 24).overlay(Circle().stroke(.white, lineWidth: 1.5))
                                        if let s = sel { Text("\(s + 1)").font(.system(size: 12, weight: .bold)).foregroundColor(.white) }
                                    }.padding(5)
                                }
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    if let s = sel { picked.remove(at: s) } else if picked.count < 10 { picked.append(a.localIdentifier) }
                                }
                        }
                    }.padding(.bottom, 130)
                }
            }
            if !picked.isEmpty {
                Button {
                    let chosen = picked.compactMap { id in g.assets.first { $0.localIdentifier == id } }
                    picked = []; onSend(chosen)
                } label: {
                    Text("Отправить (\(picked.count))").font(.system(size: 17, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 50)
                        .background(Pal.primary).foregroundColor(Pal.onPrimary).clipShape(Capsule())
                }.padding(.horizontal, 20).padding(.bottom, 64)
            }
        }
        .onAppear { g.load() }
    }
}

struct PickTab: View {
    let icon: String, title: String, text: String, button: String
    var action: () -> Void
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 40)).foregroundColor(Pal.primary).frame(width: 84, height: 84).background(Pal.primaryContainer).clipShape(Circle())
            Text(title).font(.system(size: 20, weight: .bold)).foregroundColor(Pal.onSurface)
            Text(text).font(.system(size: 15)).foregroundColor(Pal.onVariant).multilineTextAlignment(.center).padding(.horizontal, 30)
            Button(action: action) {
                Text(button).font(.system(size: 17, weight: .semibold)).padding(.horizontal, 30).frame(height: 48).background(Pal.primary).foregroundColor(Pal.onPrimary).clipShape(Capsule())
            }.padding(.top, 6)
        }.frame(maxHeight: .infinity).padding(.bottom, 40)
    }
}

struct PlaceTab: View {
    var onGeo: (Double, Double, String) -> Void
    @State private var region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: 55.751, longitude: 37.618), span: MKCoordinateSpan(latitudeDelta: 0.05, longitudeDelta: 0.05))
    @State private var locator = OneShotLocation()
    var body: some View {
        ZStack(alignment: .bottom) {
            Map(coordinateRegion: $region, showsUserLocation: true)
            Image(systemName: "mappin").font(.system(size: 34)).foregroundColor(Pal.primary).shadow(radius: 3).offset(y: -18).frame(maxHeight: .infinity)
            VStack(spacing: 8) {
                Button { locator.get { c in if let c = c { region.center = c } } } label: {
                    Label("Моё место", systemImage: "location.fill").font(.system(size: 14, weight: .semibold)).padding(.horizontal, 14).frame(height: 38).glass(Capsule())
                }
                Button { onGeo(region.center.latitude, region.center.longitude, "Выбранное место") } label: {
                    Text("Отправить это место").font(.system(size: 17, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 48).background(Pal.primary).foregroundColor(Pal.onPrimary).clipShape(Capsule())
                }.padding(.horizontal, 20)
            }.padding(.bottom, 64)
        }.clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

struct PollForm: View {
    var onCreate: (J) -> Void
    @State private var q = ""
    @State private var opts = ["", ""]
    @State private var multi = false
    @State private var anon = false
    private var cleaned: [String] { opts.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                TextField("Вопрос", text: $q).padding(14).background(Pal.containerHigh).clipShape(RoundedRectangle(cornerRadius: 14))
                ForEach(opts.indices, id: \.self) { i in TextField("Вариант \(i + 1)", text: $opts[i]).padding(14).background(Pal.containerHigh).clipShape(RoundedRectangle(cornerRadius: 14)) }
                if opts.count < 10 { Button("Добавить вариант") { opts.append("") }.font(.system(size: 15, weight: .semibold)) }
                Toggle("Несколько ответов", isOn: $multi); Toggle("Анонимный", isOn: $anon)
                Button { onCreate(["q": q.trimmingCharacters(in: .whitespaces), "options": cleaned, "multi": multi, "anonymous": anon]); q = ""; opts = ["", ""] } label: {
                    Text("Создать опрос").font(.system(size: 17, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 48)
                        .background(q.isEmpty || cleaned.count < 2 ? Pal.primary.opacity(0.4) : Pal.primary).foregroundColor(Pal.onPrimary).clipShape(Capsule())
                }.disabled(q.trimmingCharacters(in: .whitespaces).isEmpty || cleaned.count < 2)
            }.padding(16).padding(.bottom, 70)
        }
    }
}

struct ListForm: View {
    var onCreate: (J) -> Void
    @State private var title = ""
    @State private var items = ["", ""]
    private var cleaned: [String] { items.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                TextField("Название списка", text: $title).padding(14).background(Pal.containerHigh).clipShape(RoundedRectangle(cornerRadius: 14))
                ForEach(items.indices, id: \.self) { i in TextField("Пункт \(i + 1)", text: $items[i]).padding(14).background(Pal.containerHigh).clipShape(RoundedRectangle(cornerRadius: 14)) }
                if items.count < 30 { Button("Добавить пункт") { items.append("") }.font(.system(size: 15, weight: .semibold)) }
                Button { onCreate(["title": title, "items": cleaned]); title = ""; items = ["", ""] } label: {
                    Text("Отправить список").font(.system(size: 17, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 48)
                        .background(cleaned.isEmpty ? Pal.primary.opacity(0.4) : Pal.primary).foregroundColor(Pal.onPrimary).clipShape(Capsule())
                }.disabled(cleaned.isEmpty)
            }.padding(16).padding(.bottom, 70)
        }
    }
}

struct MoneyForm: View {
    var onSend: (Double, String?) -> Void
    @State private var amount = ""
    @State private var balance = 0.0
    @State private var coins: [J] = []
    @State private var sel: String? = nil
    private var value: Double { Double(amount.replacingOccurrences(of: ",", with: ".")) ?? 0 }
    private var held: Double { sel == nil ? balance : (coins.first { $0.s("id") == sel }?.d("held") ?? 0) }
    private var sym: String { sel == nil ? "ISK" : (coins.first { $0.s("id") == sel }?.s("symbol") ?? "") }
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "diamond.fill").font(.system(size: 34)).foregroundColor(.white).frame(width: 74, height: 74).background(Color(hex: "F59A23")).clipShape(RoundedRectangle(cornerRadius: 22))
            Text("Перевод Искр").font(.system(size: 20, weight: .bold)).foregroundColor(Pal.onSurface)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip(nil, "ISK · " + fmtAmt(balance))
                    ForEach(coins.map(Box.init)) { c in chip(c.id, c.j.s("symbol") + " · " + fmtAmt(c.j.d("held"))) }
                }.padding(.horizontal, 16)
            }
            TextField("Сумма, " + sym, text: $amount).keyboardType(.decimalPad).multilineTextAlignment(.center).font(.system(size: 28, weight: .bold)).padding(12).background(Pal.containerHigh).clipShape(RoundedRectangle(cornerRadius: 16)).padding(.horizontal, 50)
            Text("Доступно: " + fmtAmt(held) + " " + sym).font(.system(size: 13)).foregroundColor(Pal.onVariant)
            Button { onSend(value, sel); amount = "" } label: {
                Text("Отправить").font(.system(size: 17, weight: .semibold)).padding(.horizontal, 40).frame(height: 48).background(value > 0 ? Pal.primary : Pal.primary.opacity(0.4)).foregroundColor(Pal.onPrimary).clipShape(Capsule())
            }.disabled(value <= 0 || value > held + 1e-9)
        }.frame(maxHeight: .infinity).padding(.bottom, 50)
        .task { if let d = try? await API.get("/api/coins") { balance = d.d("balance"); coins = d.a("coins").filter { $0.d("held") > 0 } } }
    }

    private func chip(_ id: String?, _ title: String) -> some View {
        Button { sel = id; amount = "" } label: {
            Text(title).font(.system(size: 14, weight: .semibold)).foregroundColor(sel == id ? Pal.onPrimaryContainer : Pal.onVariant)
                .padding(.horizontal, 14).frame(height: 34).background(sel == id ? Pal.primaryContainer : Pal.containerHigh).clipShape(Capsule())
        }.buttonStyle(.plain)
    }
}

// MARK: - emoji + stickers panel

struct StickerPanel: View {
    var onEmoji: (String) -> Void
    var onSticker: (String, String) -> Void
    var onBackspace: () -> Void = {}
    @State private var packs: [J] = []
    @State private var mode = 0         // 0 = emoji (plain + custom emoji sets), 1 = stickers
    @State private var emojiSel = 0     // 0 = plain emoji, 1... = custom emoji sets
    @State private var stickerSel = 0   // index of the sticker set, -1 = the store
    @State private var q = ""           // search over emoji, stickers and sets
    @State private var storeQ = ""
    @State private var found: [J] = []
    @State private var recent: [String] = (UserDefaults.standard.string(forKey: "recentEmoji") ?? "").split(separator: " ").map(String.init)

    private var stickerPacks: [J] { packs.filter { $0.s("kind") != "emoji" } }
    private var emojiPacks: [J] { packs.filter { $0.s("kind") == "emoji" } }
    private var sq: String { q.trimmingCharacters(in: .whitespaces).lowercased() }

    var body: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                searchField
                if sq.isEmpty && stickerSel != -1 { strip }
                Divider().opacity(0.5)
                content
            }
            switcher
        }
        .frame(height: 340).background(.ultraThinMaterial).clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .task { await load() }
    }

    // MARK: search + strip of sets
    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundColor(Pal.onVariant)
            TextField("Поиск эмодзи и стикеров", text: $q).font(.system(size: 15)).autocorrectionDisabled()
            if !q.isEmpty { Button { q = "" } label: { Image(systemName: "xmark.circle.fill").foregroundColor(Pal.onVariant) } }
        }.padding(.horizontal, 12).frame(height: 38).background(Pal.containerHigh).clipShape(Capsule()).padding(.horizontal, 10).padding(.vertical, 6)
    }

    private var strip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                if mode == 0 {
                    chip(isOn: emojiSel == 0) { emojiSel = 0 } label: { Text("😀").font(.system(size: 22)) }
                    ForEach(Array(emojiPacks.enumerated()), id: \.offset) { i, p in
                        chip(isOn: emojiSel == i + 1) { emojiSel = i + 1 } label: { packThumb(p) }
                    }
                } else {
                    ForEach(Array(stickerPacks.enumerated()), id: \.offset) { i, p in
                        chip(isOn: stickerSel == i) { stickerSel = i } label: { packThumb(p) }.accessibilityIdentifier("pack-\(i)")
                    }
                    chip(isOn: false) { stickerSel = -1 } label: { Image(systemName: "plus.circle").font(.system(size: 22)) }
                }
            }.padding(.horizontal, 10).padding(.vertical, 4)
        }
    }

    private func chip<L: View>(isOn: Bool, _ tap: @escaping () -> Void, @ViewBuilder label: () -> L) -> some View {
        Button(action: tap) { label().foregroundColor(Pal.onSurface).frame(width: 44, height: 44).background(isOn ? Pal.primaryContainer : Color.clear).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)) }.buttonStyle(.plain)
    }

    @ViewBuilder private func packThumb(_ p: J) -> some View {
        if let f = p.a("items").first {
            if !f.s("url").isEmpty && f.s("url") != "null", let u = API.url(f.s("url")) { CImage(url: u) { i in i.resizable().scaledToFit() } placeholder: { Color.clear }.frame(width: 30, height: 30) }
            else { Text(f.s("e").isEmpty ? String(p.s("title").prefix(1)) : f.s("e")).font(.system(size: 24)) }
        } else { Text(String(p.s("title").prefix(1))) }
    }

    // MARK: switcher floating over the grid: Эмодзи / Стикеры and backspace
    private var switcher: some View {
        HStack(spacing: 8) {
            HStack(spacing: 4) {
                ForEach([(0, "Эмодзи", "face.smiling"), (1, "Стикеры", "note.text")], id: \.0) { m in
                    Button { withAnimation(.easeOut(duration: 0.15)) { mode = m.0; if m.0 == 1 && stickerSel == -1 { stickerSel = 0 } } } label: {
                        HStack(spacing: 6) {
                            Image(systemName: m.2).font(.system(size: 17, weight: .semibold))
                            if mode == m.0 { Text(m.1).font(.system(size: 13, weight: .bold)).lineLimit(1) }
                        }.foregroundColor(mode == m.0 ? .white : Pal.onVariant).padding(.horizontal, mode == m.0 ? 14 : 12).frame(height: 40)
                            .background(mode == m.0 ? Pal.primary : Color.clear).clipShape(Capsule())
                    }.buttonStyle(.plain).accessibilityIdentifier("mode-\(m.0)")
                }
            }.padding(4).background(.regularMaterial).clipShape(Capsule()).shadow(color: .black.opacity(0.12), radius: 6, y: 2)
            Spacer()
            Button { onBackspace() } label: {
                Image(systemName: "delete.left").font(.system(size: 20)).foregroundColor(Pal.onVariant).frame(width: 50, height: 50).background(.regularMaterial).clipShape(Circle()).shadow(color: .black.opacity(0.12), radius: 6, y: 2)
            }.buttonStyle(.plain)
        }.padding(.horizontal, 10).padding(.bottom, 8)
    }

    // MARK: content
    @ViewBuilder private var content: some View {
        if !sq.isEmpty { searchResults }
        else if mode == 0 { emojiContent }
        else if stickerSel == -1 { storeView }
        else { stickerContent }
    }

    private func isCustom(_ p: J) -> Bool { p.s("kind") == "emoji" }

    private var emojiContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                if emojiSel == 0 || emojiSel > emojiPacks.count {
                    if !recent.isEmpty { header("Недавние"); emojiGrid(recent) }
                    ForEach(emojiSets, id: \.0) { set in header(set.0); emojiGrid(set.1) }
                } else {
                    let p = emojiPacks[emojiSel - 1]
                    header(p.s("title"))
                    customGrid(p.a("items"))
                }
                Color.clear.frame(height: 64)
            }
        }
    }

    private var stickerContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if stickerPacks.isEmpty { Text("Стикеров пока нет. Добавьте наборы кнопкой «+».").font(.system(size: 14)).foregroundColor(Pal.onVariant).padding(24) }
                else {
                    let p = stickerPacks[min(max(stickerSel, 0), stickerPacks.count - 1)]
                    header(p.s("title"))
                    stickerGrid(p, p.a("items"))
                }
                Color.clear.frame(height: 64)
            }
        }
    }

    private var searchResults: some View {
        let items = { (p: J) in p.a("items").filter { it in it.s("name").lowercased().contains(sq) || p.s("title").lowercased().contains(sq) || it.s("e") == sq || it.s("emoji") == sq } }
        let stk = stickerPacks.flatMap { p in items(p).map { (p, $0) } }.prefix(60)
        let cust = emojiPacks.flatMap { p in items(p).map { (p, $0) } }.prefix(80)
        let plain = (recent + emojiSets.flatMap { $0.1 }).filter { $0 == sq }
        return ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                if !plain.isEmpty { header("Эмодзи"); emojiGrid(Array(Set(plain))) }
                if !stk.isEmpty { header("Стикеры"); LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                    ForEach(Array(stk.enumerated()), id: \.offset) { _, t in Button { onSticker(t.0.s("id"), t.1.s("id")) } label: { stickerCell(t.1) }.buttonStyle(.plain) } }.padding(.horizontal, 10) }
                if !cust.isEmpty { header("Наборы эмодзи"); customGrid(cust.map { $0.1 }) }
                if plain.isEmpty && stk.isEmpty && cust.isEmpty { Text("Ничего не найдено").foregroundColor(Pal.onVariant).padding(24) }
                Color.clear.frame(height: 64)
            }
        }
    }

    private func customGrid(_ items: [J]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 6), spacing: 8) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                Button { CECache.shared.remember([it]); onEmoji(":ce-" + it.s("id") + ":") } label: {
                    CImage(url: API.url(it.s("url"))) { i in i.resizable().scaledToFit() } placeholder: { Text(it.s("emoji")) }.frame(width: 44, height: 44)
                }.buttonStyle(.plain)
            }
        }.padding(.horizontal, 10)
    }

    private func stickerGrid(_ p: J, _ items: [J]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                Button { onSticker(p.s("id"), it.s("id")) } label: { stickerCell(it) }.buttonStyle(.plain)
            }
        }.padding(.horizontal, 10)
    }

    @ViewBuilder private func stickerCell(_ it: J) -> some View {
        if !it.s("url").isEmpty && it.s("url") != "null", let u = API.url(it.s("url")) {
            CImage(url: u) { i in i.resizable().scaledToFit() } placeholder: { ProgressView() }.frame(height: 76)
        } else { Text(it.s("e")).font(.system(size: 54)).frame(height: 76) }
    }

    private func header(_ t: String) -> some View {
        Text(t).font(.system(size: 14, weight: .bold)).foregroundColor(Pal.onVariant).padding(.horizontal, 16).padding(.top, 8)
    }

    private func emojiGrid(_ list: [String]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 8), spacing: 6) {
            ForEach(list, id: \.self) { e in
                Button {
                    onEmoji(e)
                    recent = ([e] + recent.filter { $0 != e }).prefix(16).map { $0 }
                    UserDefaults.standard.set(recent.joined(separator: " "), forKey: "recentEmoji")
                } label: { Text(e).font(.system(size: 28)) }.buttonStyle(.plain)
            }
        }.padding(.horizontal, 10)
    }

    // MARK: store of sticker / emoji sets
    private var storeView: some View {
        VStack(spacing: 0) {
            HStack {
                Button { stickerSel = 0 } label: { Image(systemName: "chevron.left").foregroundColor(Pal.primary) }
                Image(systemName: "magnifyingglass").foregroundColor(Pal.onVariant); TextField("Найти набор", text: $storeQ).onChange(of: storeQ) { v in search(v) }
            }.padding(12).background(Pal.containerHigh).clipShape(Capsule()).padding(10)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach((storeQ.isEmpty ? [] : found).map(Box.init)) { p in
                        HStack(spacing: 12) {
                            packThumb(p.j).frame(width: 40, height: 40)
                            VStack(alignment: .leading) { Text(p.j.s("title")).font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.onSurface); Text((isCustom(p.j) ? "эмодзи · " : "стикеры · ") + "\(p.j.a("items").count)").font(.system(size: 13)).foregroundColor(Pal.onVariant) }
                            Spacer()
                            Button(p.j.b("installed") ? "Убрать" : "Добавить") { toggle(p.j) }.font(.system(size: 14, weight: .semibold))
                        }.padding(.horizontal, 16).padding(.vertical, 8)
                    }
                    if storeQ.isEmpty { Text("Введите название набора, чтобы найти и добавить его").font(.system(size: 14)).foregroundColor(Pal.onVariant).padding(24) }
                }
            }
        }
    }

    private func load() async {
        if Store.demo { packs = Demo.stickerPacks; return }
        if let d = try? await API.get("/api/stickers") { packs = d.a("packs"); for p in packs where p.s("kind") == "emoji" { CECache.shared.remember(p.a("items")) } }
    }

    private func search(_ v: String) {
        guard !v.isEmpty else { found = []; return }
        Task {
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard v == storeQ else { return }
            if let d = try? await API.get("/api/stickers/search?q=\(API.enc(v))") { found = d.a("packs") }
        }
    }

    private func toggle(_ p: J) {
        Task {
            _ = try? await API.post("/api/stickers/install", ["pack": p.s("id"), "on": !p.b("installed")])
            await load()
            if let d = try? await API.get("/api/stickers/search?q=\(API.enc(storeQ))") { found = d.a("packs") }
        }
    }
}
