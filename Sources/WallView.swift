import SwiftUI
import PhotosUI
import AVFoundation
import UniformTypeIdentifiers

struct WallView: View {
    @EnvironmentObject var st: Store
    @EnvironmentObject var tp: TrackPlayer
    @Environment(\.barInset) private var barInset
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
                        ForEach(posts.map(Box.init)) { p in postCard(p.j).listRowSeparator(.hidden).listRowBackground(Color.clear) }
                        if loaded[0] && posts.isEmpty { empty("Здесь пока пусто", "Напишите первую запись") }
                    } else {
                        ForEach(tracks.map(Box.init)) { t in trackRow(t.j).listRowSeparator(.hidden).listRowBackground(Color.clear) }
                        if loaded[1] && tracks.isEmpty { empty("Треков пока нет", "Загрузите первый трек") }
                    }
                    Color.clear.frame(height: barInset).listRowBackground(Color.clear).listRowSeparator(.hidden)
                }
                .listStyle(.plain).scrollContentBackground(.hidden).background(PageBackground())
                .refreshable { await load() }
                Button { sheet = true } label: {
                    Image(systemName: "plus").font(.system(size: 26, weight: .semibold)).foregroundColor(.white)
                        .frame(width: 60, height: 60).background(Pal.primary).clipShape(RoundedRectangle(cornerRadius: 20))
                        .shadow(radius: 6, y: 3)
                }.padding(.trailing, 18).padding(.bottom, barInset + 4)
            }
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                TabTitle(title: "Стена") {
                    HStack(spacing: 0) {
                        ForEach(0..<2, id: \.self) { i in
                            Button { tab = i } label: {
                                Text(i == 0 ? "Лента" : "Музыка").font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(tab == i ? Pal.onPrimary : Pal.onVariant)
                                    .padding(.horizontal, 16).padding(.vertical, 9)
                                    .background(tab == i ? Pal.primary : Color.clear).clipShape(Capsule())
                            }.buttonStyle(.plain)
                        }
                    }.padding(3).background(Pal.containerHigh).clipShape(Capsule())
                }
            }
            .task(id: tab) { await load() }
            .fullScreenCover(isPresented: $sheet) {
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
            .frame(maxWidth: .infinity).padding(.top, 60).listRowSeparator(.hidden).listRowBackground(Color.clear)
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
            if kind == "posts" { posts.removeAll { $0.s("id") == id } } else { tracks.removeAll { $0.s("id") == id }; if tp.currentId == id { tp.stop() } }
        }
    }

    private func like(_ kind: String, _ id: String) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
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
                VStack(alignment: .leading) { MarkedName(u: au, size: 17).font(.headline); Text(ago(p.s("createdAt"))).font(.caption).foregroundColor(.secondary) }
            }
            if !p.s("text").isEmpty { Text(p.s("text")) }
            if !p.a("media").isEmpty { MediaCarousel(media: p.a("media")) }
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
        .padding(14).background(Pal.containerHigh).clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    @ViewBuilder private func trackRow(_ t: J) -> some View {
        let id = t.s("id"), au = t.o("author") ?? [:], on = tp.currentId == id
        HStack(spacing: 12) {
            Button { tp.play(t, in: tracks) } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 14).fill(Color.brand.opacity(0.3))
                    if !t.s("cover").isEmpty {
                        CImage(url: API.url(t.s("cover"))) { i in i.resizable().scaledToFill() } placeholder: { Color.clear }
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
        .padding(10).background(on ? Pal.primaryContainer : Pal.containerHigh).clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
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
            AppPage(title: music ? "Новый трек" : "Новая запись", action: busy ? "…" : (music ? "Загрузить" : "Опубликовать"),
                    actionDisabled: busy || (music ? audio == nil : (text.trimmingCharacters(in: .whitespaces).isEmpty && media.isEmpty)),
                    onAction: { Task { await submit() } }) {
                if !music {
                    FSection { TextField("Что у вас нового?", text: $text, axis: .vertical).lineLimit(3...8).font(.system(size: 17)).padding(16) }
                    FSection {
                        PhotosPicker(selection: $picks, maxSelectionCount: 6, matching: .any(of: [.images, .videos])) {
                            Label(media.isEmpty ? "Фото / видео" : "Добавлено: \(media.count)", systemImage: "photo.on.rectangle").foregroundColor(Pal.primary).frame(maxWidth: .infinity, alignment: .leading).padding(16)
                        }
                    }
                } else {
                    FSection(footer: "Музыка открыта для всех: загружайте любые треки до 25 МБ.") {
                        TextField("Название", text: $title).font(.system(size: 17)).padding(16)
                        Divider().padding(.leading, 16)
                        TextField("Исполнитель", text: $artist).font(.system(size: 17)).padding(16)
                        Divider().padding(.leading, 16)
                        Button { importing = true } label: { Label(audio?.lastPathComponent ?? "Выбрать аудио", systemImage: "music.note").foregroundColor(Pal.primary).frame(maxWidth: .infinity, alignment: .leading).padding(16) }
                        Divider().padding(.leading, 16)
                        PhotosPicker(selection: $coverPick, matching: .images) { Label(coverPick == nil ? "Обложка" : "Обложка выбрана", systemImage: "photo").foregroundColor(Pal.primary).frame(maxWidth: .infinity, alignment: .leading).padding(16) }
                    }
                }
                if !error.isEmpty { Text(error).foregroundColor(Pal.error).font(.footnote).padding(.horizontal, 24) }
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
