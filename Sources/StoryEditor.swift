import SwiftUI
import PhotosUI
import AVKit

// MARK: - model (the same fields as on Android / the site)

struct StoryOv: Identifiable, Equatable {
    var id = UUID()
    var k = "text"
    var s = ""
    var x = 0.5
    var y = 0.5
    var z = 30.0
    var r = 0.0
    var c = "#ffffff"
    var bg = false
}

struct StoryInk: Identifiable {
    let id = UUID()
    var c: String
    var w: Double
    var p: [Double]
}

let storyFilters: [(String, String)] = [("", "Без"), ("mono", "Ч/Б"), ("warm", "Тёплый"), ("cool", "Холод"), ("vivid", "Яркий"), ("fade", "Плёнка"), ("noir", "Нуар")]
private let storyInkColors = ["#ffffff", "#000000", "#ff3b5c", "#ff9f0a", "#ffd60a", "#30d158", "#0a84ff", "#bf5af2"]
private let storyEmojis = "😀😂🥹😍😎🥳😭😡🤯🥶🤔😴🙈🙏👍👎👏🔥💥✨🎉🎁❤️🧡💛💚💙💜🖤💔💯⭐🌈☀️🌙⚡❄️🍕🍔🍩🍺⚽🏀🎮🎧🎤🎬📸🚀🚗✈️🏝️🐶🐱🐼🦊🐸🌹🍀".map { String($0) }

extension View {
    @ViewBuilder func storyFilter(_ n: String) -> some View {
        switch n {
        case "mono": self.saturation(0)
        case "warm": self.colorMultiply(Color(red: 1, green: 0.93, blue: 0.82))
        case "cool": self.colorMultiply(Color(red: 0.84, green: 0.94, blue: 1))
        case "vivid": self.saturation(1.8)
        case "fade": self.saturation(0.8).contrast(0.85).brightness(0.08)
        case "noir": self.saturation(0).contrast(1.45).brightness(-0.05)
        default: self
        }
    }
}

private func hexLum(_ h: String) -> Double {
    let s = h.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
    guard s.count == 6, let v = UInt64(s, radix: 16) else { return 1 }
    return (0.299 * Double((v >> 16) & 255) + 0.587 * Double((v >> 8) & 255) + 0.114 * Double(v & 255)) / 255
}

func storyOv(from j: J) -> StoryOv {
    StoryOv(k: j.s("k").isEmpty ? "text" : j.s("k"), s: j.s("s"), x: j.d("x"), y: j.d("y"), z: j.d("z") > 0 ? j.d("z") : 30, r: j.d("r"), c: j.s("c").isEmpty ? "#ffffff" : j.s("c"), bg: j.b("bg"))
}

func drawStoryInk(_ ctx: GraphicsContext, _ size: CGSize, c: String, w: Double, p: [Double]) {
    guard p.count >= 2 else { return }
    var path = Path()
    for i in 0..<(p.count / 2) {
        let pt = CGPoint(x: p[i * 2] * Double(size.width), y: p[i * 2 + 1] * Double(size.height))
        if i == 0 { path.move(to: pt); path.addLine(to: CGPoint(x: pt.x + 0.1, y: pt.y)) } else { path.addLine(to: pt) }
    }
    ctx.stroke(path, with: .color(Color(hex: c)), style: StrokeStyle(lineWidth: CGFloat(w) * size.width / 360, lineCap: .round, lineJoin: .round))
}

/// One text or emoji laid over a story.
struct StoryOvText: View {
    let o: StoryOv
    let w: CGFloat
    var body: some View {
        let size = CGFloat(o.z) * w / 360
        if o.k == "emoji" {
            Text(o.s).font(.system(size: size))
        } else if o.bg {
            Text(o.s).font(.system(size: size, weight: .bold)).multilineTextAlignment(.center)
                .foregroundColor(hexLum(o.c) > 0.5 ? .black : .white)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Color(hex: o.c)).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        } else {
            Text(o.s).font(.system(size: size, weight: .bold)).multilineTextAlignment(.center)
                .foregroundColor(Color(hex: o.c)).shadow(color: .black.opacity(0.5), radius: 4, y: 2)
        }
    }
}

/// Read-only layer: drawing and overlays of a published story (used by the viewer and the tiles).
struct StoryOverlaysView: View {
    let s: J
    var body: some View {
        let ovs: [J] = (s["overlays"] as? [J]) ?? []
        let inks: [J] = (s["strokes"] as? [J]) ?? []
        GeometryReader { g in
            ZStack {
                Canvas { ctx, size in
                    for k in inks { drawStoryInk(ctx, size, c: k.s("c"), w: k.d("w"), p: (k["p"] as? [Double]) ?? []) }
                }
                ForEach(0..<ovs.count, id: \.self) { i in
                    let o = storyOv(from: ovs[i])
                    StoryOvText(o: o, w: g.size.width).rotationEffect(.degrees(o.r)).position(x: g.size.width * o.x, y: g.size.height * o.y)
                }
            }
        }.allowsHitTesting(false)
    }
}

// MARK: - draggable overlay inside the editor

private struct OvItem: View {
    @Binding var o: StoryOv
    let size: CGSize
    var onEdit: () -> Void
    var onDelete: () -> Void
    @State private var drag = CGSize.zero
    @State private var mag: CGFloat = 1
    @State private var rot = Angle.zero

    var body: some View {
        StoryOvText(o: o, w: size.width)
            .scaleEffect(mag)
            .rotationEffect(Angle.degrees(o.r) + rot)
            .position(x: size.width * o.x + drag.width, y: size.height * o.y + drag.height)
            .gesture(
                DragGesture()
                    .onChanged { drag = $0.translation }
                    .onEnded { v in
                        o.x = min(1, max(0, o.x + Double(v.translation.width / size.width)))
                        o.y = min(1, max(0, o.y + Double(v.translation.height / size.height)))
                        drag = .zero
                    }
                    .simultaneously(with: MagnificationGesture().onChanged { mag = $0 }.onEnded { m in o.z = min(220, max(10, o.z * Double(m))); mag = 1 })
                    .simultaneously(with: RotationGesture().onChanged { rot = $0 }.onEnded { a in o.r += a.degrees; rot = .zero })
            )
            .onTapGesture(perform: onEdit)
            .contextMenu { Button(role: .destructive, action: onDelete) { Label("Удалить", systemImage: "trash") } }
    }
}

private struct TextOvSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var o: StoryOv
    var isNew: Bool
    var onDone: (StoryOv) -> Void
    var onDelete: () -> Void
    @FocusState private var focus: Bool

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Button("Отмена") { dismiss() }.foregroundColor(Pal.onVariant)
                Spacer()
                Button("Готово") { onDone(o); dismiss() }.font(.system(size: 17, weight: .bold)).foregroundColor(Pal.primary).disabled(o.s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            TextField("Текст", text: $o.s, axis: .vertical).focused($focus).font(.system(size: 22, weight: .bold)).padding(16)
                .background(Pal.container).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(storyInkColors, id: \.self) { c in
                        Button { o.c = c } label: { Circle().fill(Color(hex: c)).frame(width: 34, height: 34).overlay(Circle().stroke(Pal.onSurface, lineWidth: o.c == c ? 3 : 0.5)) }.buttonStyle(.plain)
                    }
                }
            }
            Toggle("Плашка под текстом", isOn: $o.bg).tint(Pal.primary)
            if !isNew { Button(role: .destructive) { onDelete(); dismiss() } label: { Text("Удалить").foregroundColor(Pal.error).frame(maxWidth: .infinity).frame(height: 44) } }
            Spacer()
        }
        .padding(20).background(Pal.surface.ignoresSafeArea())
        .onAppear { focus = true }
    }
}

private struct EmojiOvSheet: View {
    @Environment(\.dismiss) private var dismiss
    var onPick: (String) -> Void
    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 52))], spacing: 8) {
                ForEach(storyEmojis, id: \.self) { e in
                    Button { onPick(e); dismiss() } label: { Text(e).font(.system(size: 36)) }.buttonStyle(.plain)
                }
            }.padding(16)
        }.background(Pal.surface.ignoresSafeArea())
    }
}

// MARK: - the editor

struct NewStorySheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var st: Store
    @State private var pal = 0
    @State private var picks: [PhotosPickerItem] = []
    @State private var photos: [UIImage] = []
    @State private var gifData: Data? = nil
    @State private var collage = 0
    @State private var asChannel: String? = nil
    @State private var media: J? = nil
    @State private var isVideo = false
    @State private var mediaURL = ""
    @State private var ovs: [StoryOv] = []
    @State private var inks: [StoryInk] = []
    @State private var live: [Double] = []
    @State private var filter = ""
    @State private var filtersOpen = false
    @State private var drawing = false
    @State private var brush = "#ffffff"
    @State private var bw = 7.0
    @State private var caption = ""
    @State private var hours = 24
    @State private var busy = false
    @State private var err = ""
    @State private var editing: StoryOv? = nil
    @State private var editingNew = false
    @State private var emojiOpen = false

    private var canPublish: Bool { !busy && (media != nil || !photos.isEmpty || !caption.trimmingCharacters(in: .whitespaces).isEmpty || !ovs.isEmpty || !inks.isEmpty) }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            GeometryReader { g in
                let w = min(g.size.width - 24, (g.size.height - 8) * 9 / 16), h = w * 16 / 9
                canvas(w: w, h: h).frame(width: w, height: h).clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .frame(width: g.size.width, height: g.size.height)
            }
            if !err.isEmpty { Text(err).font(.footnote).foregroundColor(Color(hex: "FF6B6B")).padding(.horizontal, 16) }
            tools
            bottomBar
        }
        .background(Color(hex: "0E0D12").ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onChange(of: picks) { it in load(it) }
        .sheet(item: $editing) { o in
            TextOvSheet(o: o, isNew: editingNew, onDone: { n in
                if let i = ovs.firstIndex(where: { $0.id == n.id }) { ovs[i] = n } else { ovs.append(n) }
            }, onDelete: { ovs.removeAll { $0.id == o.id } })
        }
        .sheet(isPresented: $emojiOpen) { EmojiOvSheet { e in ovs.append(StoryOv(k: "emoji", s: e, z: 70)) } }
    }

    // MARK: pieces

    private var topBar: some View {
        HStack(spacing: 10) {
            Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 17, weight: .bold)).foregroundColor(.white).frame(width: 42, height: 42).background(Color.white.opacity(0.14)).clipShape(Circle()) }
            Spacer()
            if drawing {
                Button { if !inks.isEmpty { inks.removeLast() } } label: { Image(systemName: "arrow.uturn.backward").font(.system(size: 17, weight: .bold)).foregroundColor(.white).frame(width: 42, height: 42).background(Color.white.opacity(0.14)).clipShape(Circle()) }
                Button { drawing = false } label: { Text("Готово").font(.system(size: 16, weight: .bold)).foregroundColor(.white).padding(.horizontal, 16).frame(height: 42).background(Color.white.opacity(0.14)).clipShape(Capsule()) }
            }
        }.padding(.horizontal, 12).padding(.vertical, 6)
    }

    @ViewBuilder private func canvas(w: CGFloat, h: CGFloat) -> some View {
        ZStack {
            LinearGradient(colors: [Color(hex: storyPalettes[pal].0), Color(hex: storyPalettes[pal].1)], startPoint: .topLeading, endPoint: .bottomTrailing)
            if photos.count == 1 {
                Image(uiImage: photos[0]).resizable().scaledToFill().frame(width: w, height: h).clipped().storyFilter(filter)
            } else if photos.count > 1 {
                CollagePreview(photos: photos, variant: collage, w: w, h: h).storyFilter(filter)
            } else if isVideo, let u = API.url(mediaURL) {
                LoopingVideo(url: u, muted: true).frame(width: w, height: h).clipped()
            }
            Canvas { ctx, size in
                for k in inks { drawStoryInk(ctx, size, c: k.c, w: k.w, p: k.p) }
                if !live.isEmpty { drawStoryInk(ctx, size, c: brush, w: bw, p: live) }
            }.allowsHitTesting(false)
            ForEach($ovs) { $o in
                OvItem(o: $o, size: CGSize(width: w, height: h), onEdit: { if o.k == "text" { editingNew = false; editing = o } }, onDelete: { let i = o.id; ovs.removeAll { $0.id == i } })
                    .allowsHitTesting(!drawing)
            }
            if media == nil && photos.isEmpty && ovs.isEmpty && inks.isEmpty {
                Text("Добавьте фото, видео, текст или рисунок").font(.system(size: 17, weight: .semibold)).foregroundColor(.white.opacity(0.85)).multilineTextAlignment(.center).padding(30).allowsHitTesting(false)
            }
            if drawing {
                Color.clear.contentShape(Rectangle()).gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { v in live.append(contentsOf: [((Double(v.location.x / w)) * 1000).rounded() / 1000, ((Double(v.location.y / h)) * 1000).rounded() / 1000]) }
                        .onEnded { _ in if !live.isEmpty { inks.append(StoryInk(c: brush, w: bw, p: live)); live = [] } }
                )
            }
        }
    }

    @ViewBuilder private var tools: some View {
        if drawing {
            VStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(storyInkColors, id: \.self) { c in
                            Button { brush = c } label: { Circle().fill(Color(hex: c)).frame(width: 32, height: 32).overlay(Circle().stroke(Color.white, lineWidth: brush == c ? 3 : 0.5)) }.buttonStyle(.plain)
                        }
                    }.padding(.horizontal, 16)
                }
                HStack { Image(systemName: "scribble").foregroundColor(.white.opacity(0.7)); Slider(value: $bw, in: 3...22).tint(.white) }.padding(.horizontal, 20)
            }.padding(.vertical, 8)
        } else {
            VStack(spacing: 8) {
                if filtersOpen && !photos.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(storyFilters, id: \.0) { k, t in
                                Button { filter = k } label: { Text(t).font(.system(size: 14, weight: .semibold)).foregroundColor(filter == k ? .black : .white).padding(.horizontal, 14).frame(height: 34).background(filter == k ? Color.white : Color.white.opacity(0.16)).clipShape(Capsule()) }.buttonStyle(.plain)
                            }
                        }.padding(.horizontal, 16)
                    }
                }
                HStack(spacing: 0) {
                    tool("textformat", "Текст") { editingNew = true; editing = StoryOv() }
                    tool("face.smiling", "Эмодзи") { emojiOpen = true }
                    tool("pencil.tip", "Рисунок") { drawing = true; filtersOpen = false }
                    if !photos.isEmpty { tool("camera.filters", "Фильтры", on: filtersOpen) { filtersOpen.toggle() } }
                    PhotosPicker(selection: $picks, maxSelectionCount: 4, matching: .any(of: [.images, .videos])) { toolLabel("photo.on.rectangle", (media == nil && photos.isEmpty) ? "Фото" : "Ещё", on: false) }
                    if photos.count >= 2 { tool("square.grid.2x2", "Коллаж") { collage = (collage + 1) % collageVariants(photos.count) } }
                    if media != nil || !photos.isEmpty { tool("trash", "Убрать") { media = nil; photos = []; gifData = nil; isVideo = false; mediaURL = ""; filter = ""; collage = 0; filtersOpen = false } }
                    else { tool("paintpalette", "Фон") { pal = (pal + 1) % storyPalettes.count } }
                }.padding(.horizontal, 8)
            }.padding(.vertical, 6)
        }
    }

    private func tool(_ icon: String, _ t: String, on: Bool = false, _ a: @escaping () -> Void) -> some View {
        Button(action: a) { toolLabel(icon, t, on: on) }.buttonStyle(.plain)
    }
    private func toolLabel(_ icon: String, _ t: String, on: Bool) -> some View {
        VStack(spacing: 3) {
            Image(systemName: icon).font(.system(size: 21))
            Text(t).font(.system(size: 11, weight: .semibold))
        }.foregroundColor(on ? Color(hex: "FFD60A") : .white).frame(maxWidth: .infinity).frame(height: 48)
    }

    @ViewBuilder private var channelRow: some View {
        let me = st.me.s("id")
        let chans = st.chats.filter { $0.s("type") == "channel" && (($0["admins"] as? [String]) ?? []).contains(me) }
        if !chans.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    chip("Я", asChannel == nil) { asChannel = nil }
                    ForEach(0..<chans.count, id: \.self) { i in chip(chans[i].s("title"), asChannel == chans[i].s("id")) { asChannel = chans[i].s("id") } }
                }.padding(.horizontal, 12)
            }.padding(.vertical, 4)
        }
    }

    private func chip(_ t: String, _ on: Bool, _ a: @escaping () -> Void) -> some View {
        Button(action: a) { Text(t).font(.system(size: 14, weight: .semibold)).lineLimit(1).foregroundColor(on ? .black : .white).padding(.horizontal, 14).frame(height: 32).background(on ? Color.white : Color.white.opacity(0.16)).clipShape(Capsule()) }.buttonStyle(.plain)
    }

    private var bottomBar: some View {
        VStack(spacing: 0) {
            channelRow
            bottomRow
        }
    }

    private var bottomRow: some View {
        HStack(spacing: 8) {
            TextField("Подпись", text: $caption).foregroundColor(.white).padding(.horizontal, 16).frame(height: 46).background(Color.white.opacity(0.14)).clipShape(Capsule())
            Menu {
                ForEach([6, 12, 24, 48], id: \.self) { n in Button("\(n) ч") { hours = n } }
            } label: { Text("\(hours) ч").font(.system(size: 15, weight: .semibold)).foregroundColor(.white).padding(.horizontal, 12).frame(height: 46).background(Color.white.opacity(0.14)).clipShape(Capsule()) }
            Button { publish() } label: {
                Group { if busy { ProgressView().tint(.white) } else { Image(systemName: "paperplane.fill").font(.system(size: 18, weight: .bold)) } }
                    .foregroundColor(.white).frame(width: 52, height: 46).background(Color(hex: "6D4FE0").opacity(canPublish ? 1 : 0.4)).clipShape(Capsule())
            }.disabled(!canPublish)
        }.padding(.horizontal, 12).padding(.bottom, 8).padding(.top, 2)
    }

    // MARK: media + publishing

    private func load(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        busy = true; err = ""
        Task {
            do {
                if let v = items.first(where: { $0.supportedContentTypes.contains { $0.conforms(to: .movie) } }) {
                    guard let d = try await v.loadTransferable(type: Data.self) else { throw API.Err(msg: "Не удалось прочитать видео") }
                    if d.count > 24 * 1024 * 1024 { throw API.Err(msg: "Видео больше 24 МБ — выберите покороче") }
                    let a = try await API.uploadAtt(name: "story.mp4", data: d)
                    media = ["url": a.s("url"), "type": a.s("type").isEmpty ? "video/mp4" : a.s("type")]
                    mediaURL = a.s("url"); isVideo = true; photos = []; gifData = nil; filter = ""; filtersOpen = false
                } else {
                    if isVideo { media = nil; isVideo = false; mediaURL = "" }
                    var got: [UIImage] = []
                    for it in items {
                        guard let d = try await it.loadTransferable(type: Data.self), let ui = UIImage(data: d) else { continue }
                        if items.count == 1 && photos.isEmpty && it.supportedContentTypes.contains(where: { $0.conforms(to: .gif) }) { gifData = d } else { gifData = nil }
                        got.append(ui)
                    }
                    if got.isEmpty { throw API.Err(msg: "Не удалось прочитать фото") }
                    photos = Array((photos + got).prefix(4))
                    if photos.count > 1 { gifData = nil }
                    if photos.count > got.count { collage = 0 }
                }
            } catch { err = error.localizedDescription }
            busy = false; picks = []
        }
    }

    private func publish() {
        busy = true; err = ""
        Task {
            do {
                var body: J = ["text": caption.trimmingCharacters(in: .whitespacesAndNewlines), "color": storyPalettes[pal].0, "color2": storyPalettes[pal].1, "hours": hours]
                if let ch = asChannel { body["channelId"] = ch }
                if let m = media { body["media"] = m }
                else if !photos.isEmpty {
                    var name = "story.jpg", data: Data? = nil
                    if let g = gifData { name = "story.gif"; data = g }
                    else if photos.count == 1 { data = storyJPEG(photos[0], limit: 2000) }
                    else { data = bakeCollage(photos, variant: collage) }
                    guard let bytes = data else { throw API.Err(msg: "Не удалось подготовить фото") }
                    let a = try await API.uploadAtt(name: name, data: bytes)
                    body["media"] = ["url": a.s("url"), "type": a.s("type").isEmpty ? (gifData != nil ? "image/gif" : "image/jpeg") : a.s("type")]
                    if !filter.isEmpty && gifData == nil { body["filter"] = filter }
                    if gifData != nil && !filter.isEmpty { body["filter"] = filter }
                }
                if !ovs.isEmpty {
                    var arr: [J] = []
                    for o in ovs { arr.append(["k": o.k, "s": o.s, "x": o.x, "y": o.y, "z": o.z, "r": o.r, "c": o.c, "bg": o.bg]) }
                    body["overlays"] = arr
                }
                if !inks.isEmpty {
                    var arr: [J] = []
                    for k in inks { arr.append(["c": k.c, "w": k.w, "p": k.p]) }
                    body["strokes"] = arr
                }
                _ = try await API.post("/api/stories", body); await st.loadStories(); dismiss()
            } catch { err = error.localizedDescription }
            busy = false
        }
    }
}

// MARK: - collage

func collageRects(_ n: Int, _ v: Int) -> [[CGFloat]] {
    switch n {
    case 1: return [[0, 0, 1, 1]]
    case 2: return v % 2 == 0 ? [[0, 0, 0.5, 1], [0.5, 0, 0.5, 1]] : [[0, 0, 1, 0.5], [0, 0.5, 1, 0.5]]
    case 3:
        switch v % 3 {
        case 0: return [[0, 0, 0.5, 1], [0.5, 0, 0.5, 0.5], [0.5, 0.5, 0.5, 0.5]]
        case 1: return [[0, 0, 1, 0.5], [0, 0.5, 0.5, 0.5], [0.5, 0.5, 0.5, 0.5]]
        default: return (0..<3).map { [0, CGFloat($0) / 3, 1, 1.0 / 3] }
        }
    default:
        if v % 2 == 0 { return [[0, 0, 0.5, 0.5], [0.5, 0, 0.5, 0.5], [0, 0.5, 0.5, 0.5], [0.5, 0.5, 0.5, 0.5]] }
        return (0..<4).map { [0, CGFloat($0) / 4, 1, 0.25] }
    }
}
func collageVariants(_ n: Int) -> Int { n == 2 ? 2 : (n == 3 ? 3 : 2) }

private struct CollagePreview: View {
    let photos: [UIImage]
    let variant: Int
    let w: CGFloat
    let h: CGFloat
    var body: some View {
        let rects = collageRects(photos.count, variant)
        ZStack {
            Color(hex: "111111")
            ForEach(0..<min(photos.count, rects.count), id: \.self) { i in
                let r = rects[i], gap: CGFloat = 2
                Image(uiImage: photos[i]).resizable().scaledToFill()
                    .frame(width: r[2] * w - gap * 2, height: r[3] * h - gap * 2).clipped()
                    .position(x: (r[0] + r[2] / 2) * w, y: (r[1] + r[3] / 2) * h)
            }
        }.frame(width: w, height: h).clipped()
    }
}

func bakeCollage(_ photos: [UIImage], variant: Int) -> Data? {
    let W: CGFloat = 1080, H: CGFloat = 1920, gap: CGFloat = 8
    let f = UIGraphicsImageRendererFormat(); f.scale = 1
    let rects = collageRects(photos.count, variant)
    return UIGraphicsImageRenderer(size: CGSize(width: W, height: H), format: f).image { ctx in
        UIColor(red: 0.07, green: 0.07, blue: 0.07, alpha: 1).setFill(); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
        for (i, r) in rects.enumerated() where i < photos.count {
            let dest = CGRect(x: r[0] * W + gap / 2, y: r[1] * H + gap / 2, width: r[2] * W - gap, height: r[3] * H - gap)
            let img = photos[i]
            let k = Swift.max(dest.width / img.size.width, dest.height / img.size.height)
            let sz = CGSize(width: img.size.width * k, height: img.size.height * k)
            ctx.cgContext.saveGState()
            ctx.cgContext.clip(to: dest)
            img.draw(in: CGRect(x: dest.midX - sz.width / 2, y: dest.midY - sz.height / 2, width: sz.width, height: sz.height))
            ctx.cgContext.restoreGState()
        }
    }.jpegData(compressionQuality: 0.9)
}

func storyJPEG(_ ui: UIImage, limit: CGFloat) -> Data? {
    let k = Swift.min(1, limit / Swift.max(ui.size.width, ui.size.height))
    let size = CGSize(width: (ui.size.width * k).rounded(), height: (ui.size.height * k).rounded())
    let f = UIGraphicsImageRendererFormat(); f.scale = 1
    return UIGraphicsImageRenderer(size: size, format: f).image { _ in ui.draw(in: CGRect(origin: .zero, size: size)) }.jpegData(compressionQuality: 0.9)
}
