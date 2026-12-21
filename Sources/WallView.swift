import SwiftUI
import PhotosUI
import AVFoundation
import UniformTypeIdentifiers

@MainActor
final class TrackPlayer: ObservableObject {
    @Published var current: String?
    @Published var playing = false
    @Published var progress: Double = 0
    private var player: AVPlayer?
    private var timer: Timer?
    var queue: [J] = []

    func toggle(_ t: J) {
        let id = t.s("id")
        if current == id, let p = player {
            if playing { p.pause(); playing = false } else { p.play(); playing = true }
            return
        }
        guard let u = API.url(t.s("url")) else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)
        let item = AVPlayerItem(url: u)
        player = AVPlayer(playerItem: item)
        current = id; progress = 0; playing = true
        NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.next() }
        }
        player?.play()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let s = self, let p = s.player, let d = p.currentItem?.duration.seconds, d.isFinite, d > 0 else { return }
                s.progress = p.currentTime().seconds / d
            }
        }
    }

    func seek(_ f: Double) {
        guard let p = player, let d = p.currentItem?.duration.seconds, d.isFinite else { return }
        p.seek(to: CMTime(seconds: d * f, preferredTimescale: 600))
    }

    func next() {
        guard let i = queue.firstIndex(where: { $0.s("id") == current }), i + 1 < queue.count else { playing = false; return }
        toggle(queue[i + 1])
    }

    func stop() { player?.pause(); player = nil; current = nil; playing = false; timer?.invalidate() }
}

struct WallView: View {
    @EnvironmentObject var st: Store
    @StateObject private var tp = TrackPlayer()
    @State private var tab = 0
    @State private var posts: [J] = []
    @State private var tracks: [J] = []
    @State private var loaded = [false, false]
    @State private var sheet = false
    @State private var del: (String, String)? = nil
    @State private var openCm: String? = nil
    @State private var comments: [J] = []
    @State private var cm = ""

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottomTrailing) {
                List {
                    if tab == 0 {
                        ForEach(posts.map(Box.init)) { p in postCard(p.j).listRowSeparator(.hidden) }
                        if loaded[0] && posts.isEmpty { empty("Здесь пока пусто", "Напишите первую запись") }
                    } else {
                        ForEach(tracks.map(Box.init)) { t in trackRow(t.j).listRowSeparator(.hidden) }
                        if loaded[1] && tracks.isEmpty { empty("Треков пока нет", "Загрузите первый трек") }
                    }
                }
                .listStyle(.plain)
                .refreshable { await load() }
                Button { sheet = true } label: {
                    Image(systemName: "plus").font(.system(size: 26, weight: .semibold)).foregroundColor(.white)
                        .frame(width: 60, height: 60).background(Color.brand).clipShape(RoundedRectangle(cornerRadius: 20))
                        .shadow(radius: 6, y: 3)
                }.padding(20)
            }
            .navigationTitle("Стена")
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("", selection: $tab) { Text("Лента").tag(0); Text("Музыка").tag(1) }
                        .pickerStyle(.segmented).frame(width: 220)
                }
            }
            .task(id: tab) { await load() }
            .sheet(isPresented: $sheet) {
                ComposeSheet(music: tab == 1) { item in
                    if tab == 0 { posts.insert(item, at: 0) } else { tracks.insert(item, at: 0); tp.queue = tracks }
                }
            }
            .alert("Удалить?", isPresented: Binding(get: { del != nil }, set: { if !$0 { del = nil } })) {
                Button("Удалить", role: .destructive) { if let d = del { remove(d.0, d.1) } }
                Button("Отмена", role: .cancel) {}
            } message: { Text("Это нельзя отменить.") }
        }
    }

    private func empty(_ a: String, _ b: String) -> some View {
        VStack(spacing: 4) { Text(a).font(.headline); Text(b).foregroundColor(.secondary) }
            .frame(maxWidth: .infinity).padding(.top, 60).listRowSeparator(.hidden)
    }

    private func load() async {
        let kind = tab == 0 ? "posts" : "tracks"
        if let d = try? await API.get("/api/wall/\(kind)?limit=40") {
            if tab == 0 { posts = d.a("items") } else { tracks = d.a("items"); tp.queue = tracks }
            loaded[tab] = true
        }
    }

    private func remove(_ kind: String, _ id: String) {
        Task {
            _ = try? await API.delete("/api/wall/\(kind)/\(id)")
            if kind == "posts" { posts.removeAll { $0.s("id") == id } } else { tracks.removeAll { $0.s("id") == id }; if tp.current == id { tp.stop() } }
        }
    }

    private func like(_ kind: String, _ id: String) {
        Task {
            guard let d = try? await API.post("/api/wall/\(kind)/\(id)/like") else { return }
            func upd(_ l: [J]) -> [J] { l.map { var x = $0; if x.s("id") == id { x["liked"] = d.b("liked"); x["likes"] = d.i("likes") }; return x } }
            if kind == "posts" { posts = upd(posts) } else { tracks = upd(tracks) }
        }
    }

    @ViewBuilder private func postCard(_ p: J) -> some View {
        let id = p.s("id"), au = p.o("author") ?? [:]
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                AvatarView(url: au.s("avatar"), initials: initialsOf(au.s("name")), color: au.s("color"), size: 42)
                VStack(alignment: .leading) { Text(au.s("name")).font(.headline); Text(ago(p.s("createdAt"))).font(.caption).foregroundColor(.secondary) }
            }
            if !p.s("text").isEmpty { Text(p.s("text")) }
            ForEach(p.a("media").map(Box.init2)) { m in
                if m.j.s("type") == "video" {
                    VideoLink(url: m.j.s("url"))
                } else {
                    AsyncImage(url: API.url(m.j.s("url"))) { i in i.resizable().scaledToFit() } placeholder: { ProgressView().frame(height: 120) }
                        .cornerRadius(14)
                }
            }
            HStack(spacing: 18) {
                Button { like("posts", id) } label: { Label("\(p.i("likes"))", systemImage: p.b("liked") ? "heart.fill" : "heart") }
                Button {
                    if openCm == id { openCm = nil } else {
                        openCm = id; comments = []
                        Task { if let d = try? await API.get("/api/wall/posts/\(id)/comments") { comments = d.a("comments") } }
                    }
                } label: { Label("\(p.i("comments"))", systemImage: "bubble.left") }
                Spacer()
                if p.b("canDelete") { Button { del = ("posts", id) } label: { Image(systemName: "trash") }.foregroundColor(.secondary) }
            }.buttonStyle(.borderless).font(.subheadline)
            if openCm == id {
                ForEach(comments.map(Box.init)) { c in
                    HStack(alignment: .top, spacing: 8) {
                        let a = c.j.o("author") ?? [:]
                        AvatarView(url: a.s("avatar"), initials: initialsOf(a.s("name")), color: a.s("color"), size: 30)
                        VStack(alignment: .leading) { Text(a.s("name") + "  " + ago(c.j.s("createdAt"))).font(.caption.bold()); Text(c.j.s("text")).font(.subheadline) }
                    }
                }
                HStack {
                    TextField("Комментарий", text: $cm).textFieldStyle(.roundedBorder)
                    Button {
                        let t = cm.trimmingCharacters(in: .whitespaces); if t.isEmpty { return }
                        Task {
                            if let d = try? await API.post("/api/wall/posts/\(id)/comments", ["text": t]) {
                                comments = d.a("comments"); cm = ""
                                posts = posts.map { var x = $0; if x.s("id") == id { x["comments"] = comments.count }; return x }
                            }
                        }
                    } label: { Image(systemName: "paperplane.fill") }.buttonStyle(.borderless)
                }
            }
        }
        .padding(14).background(Color(.secondarySystemBackground)).cornerRadius(20)
    }

    @ViewBuilder private func trackRow(_ t: J) -> some View {
        let id = t.s("id"), au = t.o("author") ?? [:], on = tp.current == id
        HStack(spacing: 12) {
            Button { tp.queue = tracks; tp.toggle(t) } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 14).fill(Color.brand.opacity(0.3))
                    if !t.s("cover").isEmpty {
                        AsyncImage(url: API.url(t.s("cover"))) { i in i.resizable().scaledToFill() } placeholder: { Color.clear }
                    }
                    Color.black.opacity(0.3)
                    Image(systemName: on && tp.playing ? "pause.fill" : "play.fill").foregroundColor(.white).font(.title3)
                }.frame(width: 54, height: 54).clipShape(RoundedRectangle(cornerRadius: 14))
            }.buttonStyle(.borderless)
            VStack(alignment: .leading, spacing: 3) {
                Text(t.s("title")).font(.headline).lineLimit(1)
                Text((t.s("artist").isEmpty ? "Без исполнителя" : t.s("artist")) + " · " + au.s("name")).font(.subheadline).foregroundColor(.secondary).lineLimit(1)
                if on { ProgressView(value: tp.progress).tint(.brand) }
            }
            Button { like("tracks", id) } label: { Image(systemName: t.b("liked") ? "heart.fill" : "heart") }.buttonStyle(.borderless)
            if t.b("canDelete") { Button { del = ("tracks", id) } label: { Image(systemName: "trash") }.buttonStyle(.borderless).foregroundColor(.secondary) }
        }
        .padding(10).background(on ? Color.brand.opacity(0.15) : Color(.secondarySystemBackground)).cornerRadius(20)
    }
}

extension Box { static func init2(_ j: J) -> Box { Box(j: j.merging(["id": (j["url"] as? String) ?? UUID().uuidString]) { a, _ in a }) } }

struct VideoLink: View {
    let url: String
    var body: some View {
        Link(destination: API.url(url) ?? API.base) {
            ZStack {
                Rectangle().fill(Color.black).frame(height: 200)
                Image(systemName: "play.circle.fill").font(.system(size: 54)).foregroundColor(.white)
            }.cornerRadius(14)
        }
    }
}

struct ComposeSheet: View {
    @Environment(\.dismiss) private var dismiss
    let music: Bool
    let done: (J) -> Void
    @State private var text = ""
    @State private var title = ""
    @State private var artist = ""
    @State private var picks: [PhotosPickerItem] = []
    @State private var media: [(url: String, video: Bool)] = []
    @State private var audio: URL?
    @State private var importing = false
    @State private var coverPick: PhotosPickerItem?
    @State private var busy = false
    @State private var error = ""

    var body: some View {
        NavigationStack {
            Form {
                if !music {
                    Section { TextField("Что у вас нового?", text: $text, axis: .vertical).lineLimit(3...8) }
                    Section {
                        PhotosPicker(selection: $picks, maxSelectionCount: 6, matching: .any(of: [.images, .videos])) {
                            Label(media.isEmpty ? "Фото / видео" : "Добавлено: \(media.count)", systemImage: "photo.on.rectangle")
                        }
                    }
                } else {
                    Section(footer: Text("Музыка открыта для всех: загружайте любые треки до 25 МБ.")) {
                        TextField("Название", text: $title)
                        TextField("Исполнитель", text: $artist)
                        Button { importing = true } label: { Label(audio?.lastPathComponent ?? "Выбрать аудио", systemImage: "music.note") }
                        PhotosPicker(selection: $coverPick, matching: .images) { Label(coverPick == nil ? "Обложка" : "Обложка выбрана", systemImage: "photo") }
                    }
                }
                if !error.isEmpty { Section { Text(error).foregroundColor(.red) } }
            }
            .navigationTitle(music ? "Новый трек" : "Новая запись").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(busy ? "…" : (music ? "Загрузить" : "Опубликовать")) { Task { await submit() } }
                        .disabled(busy || (music ? audio == nil : (text.trimmingCharacters(in: .whitespaces).isEmpty && media.isEmpty)))
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.audio]) { r in
                if case .success(let u) = r { audio = u; if title.isEmpty { title = u.deletingPathExtension().lastPathComponent } }
            }
            .onChange(of: picks) { items in
                Task {
                    busy = true; error = ""
                    media = []
                    for it in items {
                        do {
                            guard let d = try await it.loadTransferable(type: Data.self) else { continue }
                            let t = it.supportedContentTypes.first
                            let ext = t?.preferredFilenameExtension ?? "jpg"
                            let u = try await API.upload(name: "wall.\(ext)", data: d)
                            media.append((u, t?.conforms(to: .movie) ?? false))
                        } catch { self.error = error.localizedDescription }
                    }
                    busy = false
                }
            }
        }
    }

    private func submit() async {
        busy = true; error = ""
        do {
            if !music {
                let d = try await API.post("/api/wall/posts", ["text": text.trimmingCharacters(in: .whitespacesAndNewlines), "media": media.map { $0.url }])
                done(d.o("item") ?? [:])
            } else {
                guard let f = audio else { return }
                let ok = f.startAccessingSecurityScopedResource(); defer { if ok { f.stopAccessingSecurityScopedResource() } }
                let data = try Data(contentsOf: f)
                let au = try await API.upload(name: "track." + (f.pathExtension.isEmpty ? "mp3" : f.pathExtension), data: data)
                var cover = ""
                if let c = coverPick, let cd = try await c.loadTransferable(type: Data.self) { cover = try await API.upload(name: "cover.jpg", data: cd) }
                let d = try await API.post("/api/wall/tracks", ["url": au, "title": title.isEmpty ? f.deletingPathExtension().lastPathComponent : title, "artist": artist, "cover": cover])
                done(d.o("item") ?? [:])
            }
            dismiss()
        } catch { self.error = error.localizedDescription }
        busy = false
    }
}
