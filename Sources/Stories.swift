import SwiftUI
import PhotosUI
import AVKit

struct StoryGroup: Identifiable {
    let id: String          // author id
    let author: J
    let stories: [J]
    var allViewed: Bool { stories.allSatisfy { $0.b("viewed") } }
}

func groupStories(_ list: [J], me: String) -> [StoryGroup] {
    var order: [String] = []
    var map: [String: [J]] = [:]
    for s in list {
        let u = s.s("userId")
        if map[u] == nil { order.append(u) }
        map[u, default: []].append(s)
    }
    let mine = order.filter { $0 == me }, rest = order.filter { $0 != me }
    return (mine + rest).map { uid in
        let l = (map[uid] ?? []).sorted { $0.s("createdAt") < $1.s("createdAt") }
        return StoryGroup(id: uid, author: l.first?.o("author") ?? [:], stories: l)
    }
}

let storyPalettes: [(String, String)] = [("#6D4FE0", "#B06CF0"), ("#E53935", "#FF8A65"), ("#00897B", "#4DD0E1"), ("#1E88E5", "#7E57C2"), ("#F9A825", "#EF6C00"), ("#43A047", "#C0CA33"), ("#D81B60", "#8E24AA"), ("#263238", "#546E7A")]

/// A story as a card: picture, or the text on its gradient.
struct StoryBackdrop: View {
    let s: J
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(hex: s.s("color").isEmpty ? "65558F" : s.s("color")), Color(hex: s.s("color2").isEmpty ? (s.s("color").isEmpty ? "65558F" : s.s("color")) : s.s("color2"))], startPoint: .topLeading, endPoint: .bottomTrailing)
            if let m = s["media"] as? J, !m.s("url").isEmpty {
                if m.s("type").hasPrefix("video") || m.s("url").range(of: "\\.(mp4|mov|m4v|webm)$", options: [.regularExpression, .caseInsensitive]) != nil {
                    if let u = API.url(m.s("url")) { LoopingVideo(url: u) }
                } else {
                    AsyncImage(url: API.url(m.s("url"))) { i in i.resizable().scaledToFill() } placeholder: { ProgressView().tint(.white) }
                }
            } else {
                Text(s.s("text")).font(.system(size: 28, weight: .bold)).foregroundColor(.white).multilineTextAlignment(.center).padding(28).minimumScaleFactor(0.5)
            }
        }
    }
}

struct LoopingVideo: View {
    let url: URL
    @State private var player = AVPlayer()
    var body: some View {
        VideoPlayer(player: player).disabled(true)
            .onAppear { player.replaceCurrentItem(with: AVPlayerItem(url: url)); player.isMuted = false; player.play() }
            .onDisappear { player.pause() }
    }
}

struct StoriesBar: View {
    @EnvironmentObject var st: Store
    @State private var viewer: StoryStart? = nil
    @State private var creating = false

    private var groups: [StoryGroup] { groupStories(st.stories, me: st.me.s("id")) }
    private var mine: StoryGroup? { groups.first { $0.id == st.me.s("id") } }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 14) {
                bubble(author: st.me, name: "Моя история", ring: mine != nil ? (mine!.allViewed ? .gray : .active) : .none, plus: true) {
                    if let m = mine, let i = groups.firstIndex(where: { $0.id == m.id }) { viewer = StoryStart(group: i) } else { creating = true }
                } plusTap: { creating = true }
                ForEach(Array(groups.enumerated()), id: \.element.id) { i, g in
                    if g.id != st.me.s("id") {
                        bubble(author: g.author, name: (g.author.s("name")).split(separator: " ").first.map(String.init) ?? "", ring: g.allViewed ? .gray : .active, plus: false) { viewer = StoryStart(group: i) } plusTap: {}
                    }
                }
            }.padding(.horizontal, 16).padding(.vertical, 6)
        }
        .fullScreenCover(item: $viewer) { v in StoryViewer(groups: groups, startGroup: v.group) }
        .sheet(isPresented: $creating) { NewStorySheet() }
    }

    enum Ring { case none, active, gray }

    private func bubble(author: J, name: String, ring: Ring, plus: Bool, tap: @escaping () -> Void, plusTap: @escaping () -> Void) -> some View {
        VStack(spacing: 5) {
            ZStack(alignment: .bottomTrailing) {
                Button(action: tap) {
                    AvatarView(url: author.s("avatar"), initials: initialsOf(author.s("name")), color: author.s("color"), size: 58)
                        .padding(3)
                        .overlay(Circle().stroke(ring == .active ? AnyShapeStyle(LinearGradient(colors: [Pal.primary, Color(hex: "E5457A")], startPoint: .topLeading, endPoint: .bottomTrailing)) : AnyShapeStyle(ring == .gray ? Pal.onVariant.opacity(0.5) : Color.clear), lineWidth: 2.5))
                }.buttonStyle(.plain).accessibilityIdentifier("story-" + name)
                if plus {
                    Button(action: plusTap) {
                        Image(systemName: "plus").font(.system(size: 11, weight: .bold)).foregroundColor(Pal.onPrimary)
                            .frame(width: 22, height: 22).background(Pal.primary).clipShape(Circle()).overlay(Circle().stroke(Pal.surface, lineWidth: 2))
                    }.buttonStyle(.plain)
                }
            }
            Text(name).font(.system(size: 12)).foregroundColor(Pal.onSurface).lineLimit(1).frame(width: 66)
        }
    }
}

struct StoryStart: Identifiable { let group: Int; var id: Int { group } }

struct StoryViewer: View {
    @EnvironmentObject var st: Store
    @Environment(\.dismiss) private var dismiss
    let groups: [StoryGroup]
    @State var startGroup: Int
    @State private var gi = 0
    @State private var si = 0
    @State private var p = 0.0
    @State private var held = false
    @State private var reply = ""
    @State private var sent = false
    @State private var drag: CGFloat = 0
    @FocusState private var typing: Bool
    private let tick = Timer.publish(every: 0.05, on: .main, in: .common).autoconnect()

    private var group: StoryGroup { groups[min(gi, groups.count - 1)] }
    private var story: J { group.stories[min(si, group.stories.count - 1)] }
    private var own: Bool { group.id == st.me.s("id") }
    private var isVideo: Bool { (story["media"] as? J)?.s("type").hasPrefix("video") == true }
    private var duration: Double { isVideo ? 10 : 5.5 }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.ignoresSafeArea()
                StoryBackdrop(s: story).id(story.s("id")).frame(width: geo.size.width, height: geo.size.height).clipped().ignoresSafeArea()
                LinearGradient(colors: [.black.opacity(0.5), .clear, .black.opacity(0.5)], startPoint: .top, endPoint: .bottom).ignoresSafeArea().allowsHitTesting(false)
                Color.clear.contentShape(Rectangle())
                    .gesture(SpatialTapGesture().onEnded { v in if typing { typing = false } else if v.location.x < geo.size.width / 3 { prev() } else { next() } })
                    .simultaneousGesture(LongPressGesture(minimumDuration: 0.2).onChanged { _ in held = true }.onEnded { _ in held = false })
                VStack(spacing: 10) {
                    bars
                    header
                    Spacer()
                    if let m = story["media"] as? J, !m.s("url").isEmpty, !story.s("text").isEmpty {
                        Text(story.s("text")).font(.system(size: 20, weight: .semibold)).foregroundColor(.white).multilineTextAlignment(.center).padding(.horizontal, 24).padding(.bottom, 10)
                    }
                    footer
                }.padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 10)
            }
            .offset(y: max(0, drag))
            .gesture(DragGesture().onChanged { drag = $0.translation.height }.onEnded { v in if v.translation.height > 120 { dismiss() } else { withAnimation { drag = 0 } } })
        }
        .onAppear { gi = min(startGroup, groups.count - 1); markViewed() }
        .onReceive(tick) { _ in
            guard !held, !typing else { return }
            p += 0.05 / duration
            if p >= 1 { next() }
        }
        .statusBarHidden(true)
    }

    private var bars: some View {
        HStack(spacing: 4) {
            ForEach(0..<group.stories.count, id: \.self) { i in
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.35))
                        Capsule().fill(Color.white).frame(width: g.size.width * (i < si ? 1 : i == si ? CGFloat(min(1, p)) : 0))
                    }
                }.frame(height: 3)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            AvatarView(url: group.author.s("avatar"), initials: initialsOf(group.author.s("name")), color: group.author.s("color"), size: 38)
            VStack(alignment: .leading, spacing: 0) {
                MarkedName(u: group.author, size: 16).font(.system(size: 16, weight: .bold)).foregroundColor(.white)
                Text(ago(story.s("createdAt"))).font(.system(size: 12)).foregroundColor(.white.opacity(0.8))
            }
            Spacer()
            Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 17, weight: .bold)).foregroundColor(.white).frame(width: 40, height: 40).background(.ultraThinMaterial).clipShape(Circle()) }.accessibilityIdentifier("story-close")
        }
    }

    @ViewBuilder private var footer: some View {
        if own {
            HStack {
                Label("\(story.i("viewCount"))", systemImage: "eye.fill").foregroundColor(.white).padding(.horizontal, 14).padding(.vertical, 9).background(.ultraThinMaterial).clipShape(Capsule())
                Label("\(story.i("likeCount"))", systemImage: "heart.fill").foregroundColor(.white).padding(.horizontal, 14).padding(.vertical, 9).background(.ultraThinMaterial).clipShape(Capsule())
                Spacer()
                Button { deleteStory() } label: { Image(systemName: "trash").foregroundColor(.white).frame(width: 44, height: 44).background(.ultraThinMaterial).clipShape(Circle()) }
            }
        } else {
            HStack(spacing: 10) {
                TextField(sent ? "Отправлено" : "Ответить…", text: $reply).focused($typing)
                    .foregroundColor(.white).padding(.horizontal, 16).frame(height: 46).background(.ultraThinMaterial).clipShape(Capsule())
                    .submitLabel(.send).onSubmit { sendReply() }
                Button { like() } label: {
                    Image(systemName: story.b("liked") ? "heart.fill" : "heart").font(.system(size: 22)).foregroundColor(story.b("liked") ? Color(hex: "FF4D6D") : .white)
                        .frame(width: 46, height: 46).background(.ultraThinMaterial).clipShape(Circle())
                }
            }
        }
    }

    private func next() {
        if si + 1 < group.stories.count { si += 1; p = 0; markViewed() }
        else if gi + 1 < groups.count { gi += 1; si = 0; p = 0; markViewed() }
        else { dismiss() }
    }
    private func prev() {
        if p > 0.15 { p = 0; return }
        if si > 0 { si -= 1; p = 0 } else if gi > 0 { gi -= 1; si = max(0, groups[gi].stories.count - 1); p = 0 } else { p = 0 }
    }
    private func markViewed() {
        guard !Store.demo, !own else { return }
        let id = story.s("id")
        Task { _ = try? await API.post("/api/stories/\(id)/view") }
    }
    private func like() {
        let id = story.s("id")
        guard !Store.demo else { return }
        Task { _ = try? await API.post("/api/stories/\(id)/like"); await st.loadStories() }
    }
    private func sendReply() {
        let t = reply.trimmingCharacters(in: .whitespaces); guard !t.isEmpty else { return }
        reply = ""; typing = false
        let id = story.s("id")
        Task { _ = try? await API.post("/api/stories/\(id)/reply", ["text": t]); sent = true }
    }
    private func deleteStory() {
        let id = story.s("id")
        Task { _ = try? await API.delete("/api/stories/\(id)"); await st.loadStories(); dismiss() }
    }
}

struct NewStorySheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var st: Store
    @State private var text = ""
    @State private var pal = 0
    @State private var pick: PhotosPickerItem? = nil
    @State private var media: J? = nil
    @State private var previewData: Data? = nil
    @State private var hours = 24
    @State private var busy = false
    @State private var err = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                ZStack {
                    LinearGradient(colors: [Color(hex: storyPalettes[pal].0), Color(hex: storyPalettes[pal].1)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    if let d = previewData, let ui = UIImage(data: d) { Image(uiImage: ui).resizable().scaledToFill() }
                    if media == nil || !text.isEmpty {
                        TextField(media == nil ? "Напишите что-нибудь…" : "Подпись", text: $text, axis: .vertical).multilineTextAlignment(.center)
                            .font(.system(size: 26, weight: .bold)).foregroundColor(.white).padding(24)
                    }
                }.frame(maxWidth: .infinity).aspectRatio(0.62, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous)).padding(.horizontal, 24)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(0..<storyPalettes.count, id: \.self) { i in
                            Button { pal = i } label: {
                                Circle().fill(LinearGradient(colors: [Color(hex: storyPalettes[i].0), Color(hex: storyPalettes[i].1)], startPoint: .top, endPoint: .bottom)).frame(width: 36, height: 36)
                                    .overlay(Circle().stroke(Pal.onSurface, lineWidth: pal == i ? 3 : 0))
                            }.buttonStyle(.plain)
                        }
                    }.padding(.horizontal, 24)
                }
                HStack(spacing: 12) {
                    PhotosPicker(selection: $pick, matching: .any(of: [.images, .videos])) {
                        Label(media == nil ? "Фото / видео" : "Заменить", systemImage: "photo.on.rectangle").font(.system(size: 15, weight: .semibold))
                            .padding(.horizontal, 16).frame(height: 44).glass(Capsule())
                    }
                    Picker("", selection: $hours) { ForEach([6, 12, 24, 48], id: \.self) { Text("\($0) ч").tag($0) } }.pickerStyle(.menu)
                    Spacer()
                }.padding(.horizontal, 24)
                if !err.isEmpty { Text(err).foregroundColor(Pal.error).font(.footnote) }
                Spacer()
            }
            .padding(.top, 10).background(PageBackground())
            .navigationTitle("Новая история").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(busy ? "…" : "Опубликовать") { publish() }.disabled(busy || (media == nil && text.trimmingCharacters(in: .whitespaces).isEmpty)) }
            }
            .onChange(of: pick) { it in load(it) }
        }
    }

    private func load(_ it: PhotosPickerItem?) {
        guard let it = it else { return }
        Task {
            busy = true; err = ""
            if let d = try? await it.loadTransferable(type: Data.self) {
                let t = it.supportedContentTypes.first
                let ext = t?.preferredFilenameExtension ?? "jpg"
                do {
                    let u = try await API.upload(name: "story.\(ext)", data: d)
                    media = ["url": u, "type": (t?.conforms(to: .movie) ?? false) ? "video/mp4" : "image/jpeg"]
                    previewData = (t?.conforms(to: .movie) ?? false) ? nil : d
                } catch { err = error.localizedDescription }
            }
            busy = false
        }
    }

    private func publish() {
        busy = true; err = ""
        Task {
            var body: J = ["text": text.trimmingCharacters(in: .whitespacesAndNewlines), "color": storyPalettes[pal].0, "color2": storyPalettes[pal].1, "hours": hours]
            if let m = media { body["media"] = m }
            do { _ = try await API.post("/api/stories", body); await st.loadStories(); dismiss() } catch { err = error.localizedDescription }
            busy = false
        }
    }
}
