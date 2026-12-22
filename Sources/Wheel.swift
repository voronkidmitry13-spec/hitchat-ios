import SwiftUI

/// The gift wheel: a reel of variants that spins and slows down on the one that was won.
struct GiftWheel: View {
    let cells: [(name: String, emoji: String, img: String)]
    let winner: Int?
    let onFinished: () -> Void

    @State private var off: CGFloat = 0
    @State private var msg = "Крутим…"
    @State private var width: CGFloat = 0
    @State private var landed = false
    private let cw: CGFloat = 96
    private let loops = 7

    var body: some View {
        VStack {
            Spacer()
            VStack(spacing: 14) {
                Text("Колесо подарка").font(.system(size: 20, weight: .heavy)).foregroundColor(Pal.onSurface)
                ZStack {
                    GeometryReader { geo in
                        HStack(spacing: 0) {
                            ForEach(0..<(loops * Swift.max(cells.count, 1)), id: \.self) { i in cell(i) }
                        }
                        .offset(x: off)
                        .frame(width: geo.size.width, alignment: .leading)
                        .onAppear { width = geo.size.width; startSpin() }
                    }
                    Rectangle().fill(Pal.primary).frame(width: 3)
                }
                .frame(height: 132)
                .background(Pal.container)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                Text(msg).font(.system(size: 16, weight: .bold)).foregroundColor(Pal.primary)
            }
            .padding(20)
            .background(Pal.surface)
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .padding(.horizontal, 20)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(PageBackground())
        .onChange(of: winner) { w in if let w = w { land(w) } }
    }

    @ViewBuilder private func cell(_ i: Int) -> some View {
        VStack(spacing: 2) {
            if !cells.isEmpty {
                let c = cells[i % cells.count]
                Group {
                    if !c.img.isEmpty, let u = API.url(c.img) {
                        CImage(url: u) { im in im.resizable().scaledToFit() } placeholder: { Color.clear }
                    } else {
                        Text(c.emoji.isEmpty ? "🎁" : c.emoji).font(.system(size: 44))
                    }
                }.frame(width: 58, height: 58)
                Text(c.name).font(.system(size: 11)).foregroundColor(Pal.onVariant).lineLimit(1).padding(.horizontal, 4)
            }
        }.frame(width: cw, height: 132)
    }

    private func startSpin() {
        guard !cells.isEmpty else { return }
        if let w = winner { land(w); return }
        off = 0
        withAnimation(.linear(duration: 1.1).repeatForever(autoreverses: false)) { off = -cw * CGFloat(cells.count) }
    }

    private func land(_ w: Int) {
        guard !landed, cells.indices.contains(w) else { return }
        landed = true
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) { off = 0 }
        let target = CGFloat((loops - 2) * cells.count + w) * cw + cw / 2 - width / 2 + CGFloat.random(in: -0.2...0.2) * cw
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
            withAnimation(.timingCurve(0.12, 0.7, 0.12, 1, duration: 3.4)) { off = -target }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.4) { msg = "Выпало: " + cells[w].name }
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.7) { onFinished() }
        }
    }
}
