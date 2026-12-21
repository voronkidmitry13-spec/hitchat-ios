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

    private func remember() { if let c = ce { for (k, v) in c { if let o = v as? J { CECache.shared.urls[k] = o.s("url"); CECache.shared.fallback[k] = o.s("emoji") } } } }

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
        let _ = remember()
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

// MARK: - custom emoji in the message field

/// Remembers where each custom emoji picture lives (filled by the panel and by messages), and the pictures themselves.
final class CECache {
    static let shared = CECache()
    var urls: [String: String] = [:]
    var fallback: [String: String] = [:]
    private var images: [String: UIImage] = [:]
    func remember(_ items: [J]) { for i in items { let id = i.s("id"); if !id.isEmpty { urls[id] = i.s("url"); fallback[id] = i.s("emoji") } } }
    func image(_ id: String, done: @escaping () -> Void) -> UIImage? {
        if let i = images[id] { return i }
        guard let s = urls[id], let u = API.url(s) else { return nil }
        URLSession.shared.dataTask(with: u) { d, _, _ in
            if let d = d, let i = UIImage(data: d) { DispatchQueue.main.async { self.images[id] = i; done() } }
        }.resume()
        return nil
    }
}

/// Text with the custom emoji of the keyboard panel as small pictures (a message field like on Android).
/// `text` keeps the wire form: custom emoji are `:ce-xxxxxxxx:` tokens.
struct CEField: UIViewRepresentable {
    @Binding var text: String
    @Binding var focused: Bool
    var placeholder: String
    var maxLines = 5

    func makeCoordinator() -> Coord { Coord(self) }

    func makeUIView(context: Context) -> UITextView {
        let v = UITextView()
        v.delegate = context.coordinator
        v.backgroundColor = .clear; v.font = .systemFont(ofSize: 18)
        v.textContainerInset = UIEdgeInsets(top: 8, left: 0, bottom: 8, right: 0); v.textContainer.lineFragmentPadding = 0
        v.isScrollEnabled = false
        let ph = UILabel(); ph.text = placeholder; ph.font = .systemFont(ofSize: 18); ph.textColor = .placeholderText; ph.tag = 77
        ph.translatesAutoresizingMaskIntoConstraints = false; v.addSubview(ph)
        NSLayoutConstraint.activate([ph.leadingAnchor.constraint(equalTo: v.leadingAnchor), ph.topAnchor.constraint(equalTo: v.topAnchor, constant: 8)])
        context.coordinator.view = v
        context.coordinator.render(text)
        return v
    }

    func updateUIView(_ v: UITextView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.serialize() != text { context.coordinator.render(text) }
        v.viewWithTag(77)?.isHidden = !text.isEmpty
        if focused, !v.isFirstResponder { DispatchQueue.main.async { v.becomeFirstResponder() } }
        if !focused, v.isFirstResponder { DispatchQueue.main.async { v.resignFirstResponder() } }
    }

    @available(iOS 16.0, *)
    func sizeThatFits(_ proposal: ProposedViewSize, uiView v: UITextView, context: Context) -> CGSize? {
        let w = proposal.width ?? 280
        let h = v.sizeThatFits(CGSize(width: w, height: .greatestFiniteMagnitude)).height
        let cap = (v.font?.lineHeight ?? 22) * CGFloat(maxLines) + 16
        v.isScrollEnabled = h > cap
        return CGSize(width: w, height: min(max(h, 38), cap))
    }

    final class Coord: NSObject, UITextViewDelegate {
        var parent: CEField
        weak var view: UITextView?
        init(_ p: CEField) { parent = p }

        func serialize() -> String {
            guard let v = view else { return "" }
            let a = v.attributedText ?? NSAttributedString()
            var out = ""
            a.enumerateAttributes(in: NSRange(location: 0, length: a.length)) { at, r, _ in
                if let att = at[.attachment] as? CEAttachment { out += ":ce-" + att.id + ":" }
                else { out += (a.string as NSString).substring(with: r) }
            }
            return out
        }

        func render(_ s: String) {
            guard let v = view else { return }
            let ns = s as NSString
            let out = NSMutableAttributedString()
            let base: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 18), .foregroundColor: UIColor.label]
            var last = 0
            for m in ceRegexPublic.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
                if m.range.location > last { out.append(NSAttributedString(string: ns.substring(with: NSRange(location: last, length: m.range.location - last)), attributes: base)) }
                out.append(attachment(ns.substring(with: m.range(at: 1))))
                last = m.range.location + m.range.length
            }
            if last < ns.length { out.append(NSAttributedString(string: ns.substring(from: last), attributes: base)) }
            v.attributedText = out
            v.typingAttributes = base
            v.invalidateIntrinsicContentSize()
        }

        private func attachment(_ id: String) -> NSAttributedString {
            let att = CEAttachment(id: id)
            let side: CGFloat = 24
            att.bounds = CGRect(x: 0, y: -5, width: side, height: side)
            att.image = CECache.shared.image(id) { [weak self] in self?.render(self?.parent.text ?? "") } ?? emojiImage(CECache.shared.fallback[id] ?? "🙂", side)
            return NSAttributedString(attachment: att)
        }

        private func emojiImage(_ e: String, _ side: CGFloat) -> UIImage {
            UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
                (e as NSString).draw(at: .zero, withAttributes: [.font: UIFont.systemFont(ofSize: side - 6)])
            }
        }

        func textViewDidChange(_ tv: UITextView) {
            parent.text = serialize()
            tv.viewWithTag(77)?.isHidden = !parent.text.isEmpty
            tv.invalidateIntrinsicContentSize()
        }
        func textViewDidBeginEditing(_ tv: UITextView) { if !parent.focused { parent.focused = true } }
        func textViewDidEndEditing(_ tv: UITextView) { if parent.focused { parent.focused = false } }
    }
}

final class CEAttachment: NSTextAttachment {
    var id = ""
    convenience init(id: String) { self.init(data: nil, ofType: nil); self.id = id }
}

let ceRegexPublic = try! NSRegularExpression(pattern: ":ce-([a-f0-9]{8}):")

/// Text for places that cannot draw pictures (chat list, quotes, notifications): custom emoji become their plain emoji.
func plainCE(_ s: String) -> String {
    guard s.contains(":ce-") else { return s }
    let ns = s as NSString
    var out = s
    for m in ceRegexPublic.matches(in: s, range: NSRange(location: 0, length: ns.length)).reversed() {
        let id = ns.substring(with: m.range(at: 1))
        out = (out as NSString).replacingCharacters(in: m.range, with: CECache.shared.fallback[id].flatMap { $0.isEmpty ? nil : $0 } ?? "🙂")
    }
    return out
}
