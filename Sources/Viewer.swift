import SwiftUI
import AVKit
import QuickLook
import Photos

struct MediaItem: Identifiable, Equatable {
    let url: String
    let video: Bool
    var id: String { url }
}

func isVideoURL(_ u: String) -> Bool { u.range(of: "\\.(mp4|mov|m4v|webm)$", options: [.regularExpression, .caseInsensitive]) != nil }
func isImageURL(_ u: String) -> Bool { u.range(of: "\\.(png|jpe?g|webp|gif|heic)$", options: [.regularExpression, .caseInsensitive]) != nil }

struct MediaStart: Identifiable { let items: [MediaItem]; let index: Int; var id: String { items.map { $0.url }.joined() + "\(index)" } }

/// Telegram-like full screen viewer: swipe between pictures and videos, pinch / double tap to zoom, drag down to close, share and save.
struct MediaViewer: View {
    @Environment(\.dismiss) private var dismiss
    let items: [MediaItem]
    @State var index: Int
    @State private var drag: CGFloat = 0
    @State private var hdrag: CGFloat = 0
    @State private var zoomed = false
    @State private var chrome = true
    @State private var note = ""

    var body: some View {
        ZStack {
            Color.black.opacity(1 - Double(min(1, abs(drag) / 400))).ignoresSafeArea()
            GeometryReader { geo in
                HStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.offset) { i, it in
                        Group {
                            if abs(i - index) > 1 { Color.clear }
                            else if it.video { VideoPage(url: it.url, active: i == index) }
                            else { ZoomableImage(url: it.url, zoomed: i == index ? $zoomed : .constant(false)) }
                        }.frame(width: geo.size.width, height: geo.size.height).clipped()
                    }
                }
                .offset(x: -CGFloat(index) * geo.size.width + hdrag)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 10)
                    .onChanged { v in
                        if abs(v.translation.width) > abs(v.translation.height) {
                            var d = v.translation.width
                            if (index == 0 && d > 0) || (index == items.count - 1 && d < 0) { d /= 3 }
                            hdrag = d
                        } else if abs(hdrag) < 1 { drag = v.translation.height }
                    }
                    .onEnded { v in
                        let w = geo.size.width
                        if abs(v.translation.height) > 140 && abs(v.translation.height) > abs(v.translation.width) * 1.6 { dismiss(); return }
                        withAnimation(.interactiveSpring(response: 0.3, dampingFraction: 0.85)) {
                            let p = v.predictedEndTranslation.width
                            if (v.translation.width < -w * 0.18 || p < -w * 0.4) && index < items.count - 1 { index += 1 }
                            else if (v.translation.width > w * 0.18 || p > w * 0.4) && index > 0 { index -= 1 }
                            hdrag = 0; drag = 0
                        }
                    }, including: zoomed ? .subviews : .all)
            }
            .ignoresSafeArea()
            .offset(y: drag)
            .simultaneousGesture(TapGesture().onEnded { withAnimation { chrome.toggle() } })

            if chrome {
                VStack {
                    HStack {
                        Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).foregroundColor(.white).frame(width: 42, height: 42).background(.black.opacity(0.4), in: Circle()) }
                        Spacer()
                        if items.count > 1 { Text("\(index + 1) из \(items.count)").font(.system(size: 16, weight: .semibold)).foregroundColor(.white).padding(.horizontal, 14).padding(.vertical, 8).background(.black.opacity(0.4), in: Capsule()) }
                        Spacer()
                        if let u = API.url(items[index].url) {
                            ShareLink(item: u) { Image(systemName: "square.and.arrow.up").font(.system(size: 17, weight: .semibold)).foregroundColor(.white).frame(width: 42, height: 42).background(.black.opacity(0.4), in: Circle()) }
                        }
                    }.padding(.horizontal, 14).padding(.top, 8)
                    Spacer()
                    HStack(spacing: 30) {
                        Button { save() } label: { Label("Сохранить", systemImage: "arrow.down.to.line").font(.system(size: 15, weight: .semibold)).foregroundColor(.white).padding(.horizontal, 18).padding(.vertical, 11).background(.black.opacity(0.4), in: Capsule()) }
                    }.padding(.bottom, 30)
                    if !note.isEmpty { Text(note).font(.footnote).foregroundColor(.white).padding(.bottom, 8) }
                }.transition(.opacity)
            }
        }
        .statusBarHidden(!chrome)
    }

    private func save() {
        let it = items[index]
        guard let u = API.url(it.url) else { return }
        Task {
            do {
                let (tmp, _) = try await API.session.download(from: u)
                let dest = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + (u.pathExtension.isEmpty ? (it.video ? "mp4" : "jpg") : u.pathExtension))
                try? FileManager.default.removeItem(at: dest); try FileManager.default.moveItem(at: tmp, to: dest)
                try await PHPhotoLibrary.shared().performChanges {
                    if it.video { PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: dest) } else { PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: dest) }
                }
                note = "Сохранено в Фото"
            } catch { note = "Не удалось сохранить" }
            try? await Task.sleep(nanoseconds: 2_000_000_000); note = ""
        }
    }
}

struct ZoomableImage: View {
    let url: String
    @Binding var zoomed: Bool
    @State private var scale: CGFloat = 1
    @State private var base: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    var body: some View {
        CImage(url: API.url(url)) { i in i.resizable().scaledToFit() } placeholder: { ProgressView().tint(.white) }
            .scaleEffect(scale).offset(offset)
            .gesture(MagnificationGesture().onChanged { scale = max(1, base * $0); zoomed = scale > 1.02 }.onEnded { _ in base = scale; zoomed = scale > 1.02; if scale <= 1 { withAnimation { offset = .zero; lastOffset = .zero } } })
            .simultaneousGesture(DragGesture().onChanged { v in if scale > 1 { offset = CGSize(width: lastOffset.width + v.translation.width, height: lastOffset.height + v.translation.height) } }.onEnded { _ in lastOffset = offset })
            .onTapGesture(count: 2) { withAnimation(.spring()) { if scale > 1 { scale = 1; base = 1; offset = .zero; lastOffset = .zero; zoomed = false } else { scale = 2.5; base = 2.5; zoomed = true } } }
    }
}

struct VideoPage: View {
    let url: String
    let active: Bool
    @State private var player = AVPlayer()
    var body: some View {
        VideoPlayer(player: player)
            .onAppear { if let u = API.url(url) { player.replaceCurrentItem(with: AVPlayerItem(url: u)) }; if active { player.play() } }
            .onChange(of: active) { a in if a { player.play() } else { player.pause() } }
            .onDisappear { player.pause() }
    }
}

/// A post / chat gallery: one item as is, two or more as a swipeable carousel with a counter; a tap opens the viewer.
struct MediaCarousel: View {
    let media: [J]
    @State private var page = 0
    @State private var start: MediaStart? = nil

    private var items: [MediaItem] { media.map { MediaItem(url: $0.s("url"), video: $0.s("type") == "video" || isVideoURL($0.s("url"))) } }

    var body: some View {
        Group {
            if items.count == 1 { cell(items[0], 0) }
            else if items.count > 1 {
                ZStack(alignment: .bottom) {
                    pager
                    HStack(spacing: 6) { ForEach(0..<items.count, id: \.self) { i in Circle().fill(i == page ? Color.white : Color.white.opacity(0.45)).frame(width: 7, height: 7) } }
                        .padding(.horizontal, 10).padding(.vertical, 6).background(.black.opacity(0.35), in: Capsule()).padding(.bottom, 10)
                }
                .overlay(alignment: .topTrailing) { Text("\(page + 1)/\(items.count)").font(.system(size: 12, weight: .bold)).foregroundColor(.white).padding(.horizontal, 10).padding(.vertical, 4).background(.black.opacity(0.4), in: Capsule()).padding(10) }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .fullScreenCover(item: $start) { s in MediaViewer(items: s.items, index: s.index) }
    }

    /// Own pager: the whole photo area swipes left/right (the stock paging TabView inside a List only reacted in a narrow strip).
    @State private var drag: CGFloat = 0
    private var pager: some View {
        GeometryReader { geo in
            HStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.offset) { i, it in cell(it, i).frame(width: geo.size.width, height: 320).clipped() }
            }
            .offset(x: -CGFloat(page) * geo.size.width + drag)
            .animation(.interactiveSpring(response: 0.3, dampingFraction: 0.85), value: page)
            .contentShape(Rectangle())
            .simultaneousGesture(DragGesture(minimumDistance: 8, coordinateSpace: .local)
                .onChanged { v in
                    guard abs(v.translation.width) > abs(v.translation.height) else { return }
                    var d = v.translation.width
                    if (page == 0 && d > 0) || (page == items.count - 1 && d < 0) { d /= 3 }
                    drag = d
                }
                .onEnded { v in
                    defer { withAnimation(.interactiveSpring(response: 0.3, dampingFraction: 0.85)) { drag = 0 } }
                    guard abs(v.translation.width) > abs(v.translation.height) else { return }
                    let w = geo.size.width, p = v.predictedEndTranslation.width
                    if (v.translation.width < -w * 0.18 || p < -w * 0.4) && page < items.count - 1 { page += 1 }
                    else if (v.translation.width > w * 0.18 || p > w * 0.4) && page > 0 { page -= 1 }
                })
        }.frame(height: 320).clipped()
    }

    private func cell(_ it: MediaItem, _ i: Int) -> some View {
        Group {
            ZStack {
                if it.video {
                    VideoThumb(url: it.url).frame(maxWidth: .infinity).frame(height: items.count > 1 ? 320 : 260)
                    Image(systemName: "play.circle.fill").font(.system(size: 54)).foregroundColor(.white.opacity(0.9)).shadow(radius: 4)
                } else {
                    CImage(url: API.url(it.url)) { img in img.resizable().scaledToFill() } placeholder: { Pal.containerHigh.overlay(ProgressView()) }
                        .frame(maxWidth: .infinity).frame(height: items.count > 1 ? 320 : nil).frame(maxHeight: 420).clipped()
                }
            }
        }.contentShape(Rectangle()).onTapGesture { start = MediaStart(items: items, index: i) }
    }
}

struct VideoThumb: View {
    let url: String
    @State private var img: UIImage? = nil
    var body: some View {
        ZStack {
            Color.black
            if let i = img { Image(uiImage: i).resizable().scaledToFill() }
        }.clipped()
        .task {
            guard img == nil, let u = API.url(url) else { return }
            let gen = AVAssetImageGenerator(asset: AVURLAsset(url: u)); gen.appliesPreferredTrackTransform = true; gen.maximumSize = CGSize(width: 800, height: 800)
            if let cg = try? await gen.image(at: CMTime(seconds: 0.5, preferredTimescale: 600)).image { img = UIImage(cgImage: cg) }
        }
    }
}

// MARK: - files (QuickLook)

struct FileViewer: View {
    @Environment(\.dismiss) private var dismiss
    let url: String
    let name: String
    @State private var local: URL? = nil
    @State private var failed = false
    var body: some View {
        AppPage(title: name.isEmpty ? "Файл" : name, scroll: false, share: local) {
            ZStack {
                if let l = local { QuickLookView(url: l) }
                else if failed { Text("Не удалось открыть файл").foregroundColor(Pal.onVariant) }
                else { ProgressView("Загрузка…") }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .task {
            guard let u = API.url(url) else { failed = true; return }
            do {
                let (tmp, _) = try await API.session.download(from: u)
                let dest = FileManager.default.temporaryDirectory.appendingPathComponent(name.isEmpty ? u.lastPathComponent : name)
                try? FileManager.default.removeItem(at: dest)
                try FileManager.default.moveItem(at: tmp, to: dest)
                local = dest
            } catch { failed = true }
        }
    }
}

struct QuickLookView: UIViewControllerRepresentable {
    let url: URL
    func makeCoordinator() -> Coord { Coord(url) }
    func makeUIViewController(context: Context) -> QLPreviewController { let c = QLPreviewController(); c.dataSource = context.coordinator; return c }
    func updateUIViewController(_ c: QLPreviewController, context: Context) {}
    final class Coord: NSObject, QLPreviewControllerDataSource {
        let url: URL
        init(_ u: URL) { url = u }
        func numberOfPreviewItems(in c: QLPreviewController) -> Int { 1 }
        func previewController(_ c: QLPreviewController, previewItemAt i: Int) -> QLPreviewItem { url as NSURL }
    }
}
