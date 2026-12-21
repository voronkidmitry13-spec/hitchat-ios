import SwiftUI
import WebKit

/// The whole standard emoji set, built from the Unicode ranges (no hand-made short list).
enum EmojiData {
    static func make(_ ranges: [ClosedRange<UInt32>]) -> [String] {
        var out: [String] = []
        for r in ranges {
            for v in r {
                guard let u = Unicode.Scalar(v), u.properties.isEmoji else { continue }
                out.append(u.properties.isEmojiPresentation ? String(u) : String(u) + "\u{FE0F}")
            }
        }
        return out
    }
    static let sections: [(String, [String])] = [
        ("Смайлы", make([0x1F600...0x1F64F, 0x1F910...0x1F93A, 0x1F970...0x1F97A])),
        ("Люди и жесты", make([0x1F440...0x1F4AB, 0x1F90C...0x1F90F, 0x1F9B4...0x1F9BF, 0x1F9D0...0x1F9FF])),
        ("Природа и еда", make([0x1F330...0x1F37F, 0x1F400...0x1F43F, 0x1F980...0x1F9AF])),
        ("Активности и предметы", make([0x1F380...0x1F3FF, 0x1F4AC...0x1F4FF, 0x1F500...0x1F53D])),
        ("Транспорт и места", make([0x1F680...0x1F6C5, 0x1F3D4...0x1F3DF, 0x1F5FA...0x1F5FF])),
        ("Символы", make([0x2600...0x2604, 0x260E...0x2615, 0x2648...0x2653, 0x2660...0x2668, 0x267F...0x2693, 0x26A0...0x26AB, 0x26BD...0x26FA, 0x2702...0x2764, 0x2795...0x2797, 0x1F7E0...0x1F7EB]))
    ].filter { !$0.1.isEmpty }
}

let emojiSets: [(String, [String])] = EmojiData.sections

private let ceRegex = try! NSRegularExpression(pattern: ":ce-([a-f0-9]{8}):")

/// 1...n if the text is only emoji (or only custom emoji), otherwise 0.
func emojiOnlyCount(_ text: String, ce: J?) -> Int {
    let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if t.isEmpty { return 0 }
    var n = 0
    var rest = t
    let ns = t as NSString
    let matches = ceRegex.matches(in: t, range: NSRange(location: 0, length: ns.length))
    n += matches.count
    for m in matches.reversed() { rest = (rest as NSString).replacingCharacters(in: m.range, with: "") }
    for ch in rest where !ch.isWhitespace {
        let sc = ch.unicodeScalars
        guard let f = sc.first, f.value > 0x7F, f.properties.isEmojiPresentation || sc.contains(where: { $0.value == 0xFE0F }) || f.properties.isEmoji else { return 0 }
        n += 1
    }
    return n <= 5 ? n : 0
}

/// A wrapping row layout (words and custom-emoji pictures on one flow).
struct FlowLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, w: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x + sz.width > maxW && x > 0 { y += rowH; x = 0; rowH = 0 }
            x += sz.width; rowH = max(rowH, sz.height); w = max(w, x)
        }
        return CGSize(width: w, height: y + rowH)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x + sz.width > bounds.width && x > 0 { y += rowH; x = 0; rowH = 0 }
            s.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + y), proposal: .unspecified)
            x += sz.width; rowH = max(rowH, sz.height)
        }
    }
}

/// Message text with custom emoji drawn inline as pictures.
struct MessageText: View {
    let text: String
    let ce: J?
    var size: CGFloat = 18
    var tint: Color = Pal.primary

    private enum Seg { case word(String), emoji(String) }

    private var segs: [Seg] {
        let ns = text as NSString
        var out: [Seg] = []
        var last = 0
        func addPlain(_ s: String) {
            let parts = s.replacingOccurrences(of: "\n", with: " \n ").split(separator: " ", omittingEmptySubsequences: false)
            for (i, p) in parts.enumerated() { out.append(.word(String(p) + (i < parts.count - 1 ? " " : ""))) }
        }
        for m in ceRegex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            if m.range.location > last { addPlain(ns.substring(with: NSRange(location: last, length: m.range.location - last))) }
            out.append(.emoji(ns.substring(with: m.range(at: 1)))); last = m.range.location + m.range.length
        }
        if last < ns.length { addPlain(ns.substring(from: last)) }
        return out
    }

    var body: some View {
        if text.contains(":ce-") {
            FlowLayout {
                ForEach(Array(segs.enumerated()), id: \.offset) { _, s in
                    switch s {
                    case .word(let w): Text(w).font(.system(size: size))
                    case .emoji(let id):
                        let e = ce?.o(id)
                        if let u = e.flatMap({ API.url($0.s("url")) }), !(e?.s("url") ?? "").isEmpty { AsyncImage(url: u) { i in i.resizable().scaledToFit() } placeholder: { Text(e?.s("emoji") ?? "🙂").font(.system(size: size)) }.frame(width: size * 1.35, height: size * 1.35) }
                        else { Text(e?.s("emoji") ?? "🙂").font(.system(size: size)) }
                    }
                }
            }
        } else {
            Text(linkified(text)).font(.system(size: size)).tint(tint)
        }
    }
}

/// Animated WebP / GIF stickers: a transparent web view animates what AsyncImage can only show as a still.
struct AnimatedImage: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> WKWebView {
        let w = WKWebView(frame: .zero)
        w.isOpaque = false; w.backgroundColor = .clear; w.scrollView.backgroundColor = .clear
        w.scrollView.isScrollEnabled = false; w.isUserInteractionEnabled = false
        let html = "<html><head><meta name='viewport' content='width=device-width,initial-scale=1'></head><body style='margin:0;background:transparent'><img src='\(url.absoluteString)' style='width:100vw;height:100vh;object-fit:contain'></body></html>"
        w.loadHTMLString(html, baseURL: API.base)
        return w
    }
    func updateUIView(_ w: WKWebView, context: Context) {}
}
