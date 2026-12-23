import SwiftUI
import UIKit

extension UIColor {
    convenience init(hex: String) {
        var h = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        if h.count == 3 { h = h.map { "\($0)\($0)" }.joined() }
        var v: UInt64 = 0
        Scanner(string: h).scanHexInt64(&v)
        if h.count != 6 { v = 0x65558F }
        self.init(red: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
    }
}

extension Color {
    /// A colour that follows light / dark mode.
    static func dyn(_ light: String, _ dark: String) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
}

/// The same palette as the Android app (Theme.kt). With an accent hue chosen in Settings every tone is rebuilt from it, like `tinted()` there.
enum Pal {
    static var hue: Double { (UserDefaults.standard.object(forKey: "pref.accent") as? Double) ?? -1 }

    private static func hsl(_ h: Double, _ s: Double, _ l: Double) -> UIColor {
        let v = l + s * min(l, 1 - l)
        let sat = v == 0 ? 0 : 2 * (1 - l / v)
        return UIColor(hue: CGFloat(h / 360), saturation: CGFloat(sat), brightness: CGFloat(v), alpha: 1)
    }
    private static func tone(_ light: String, _ dark: String, _ lt: (Double, Double), _ dk: (Double, Double)) -> Color {
        let h = hue
        if h < 0 { return Color.dyn(light, dark) }
        return Color(UIColor { $0.userInterfaceStyle == .dark ? hsl(h, dk.0, dk.1) : hsl(h, lt.0, lt.1) })
    }

    static var primary: Color { tone("6D4FE0", "B9A2FF", (0.65, 0.52), (0.9, 0.80)) }
    static var primaryDeep: Color { tone("5A3FD6", "8D70F0", (0.65, 0.45), (0.8, 0.65)) }
    static var onPrimary: Color { tone("FFFFFF", "25104F", (0.0, 1.0), (0.6, 0.15)) }
    static var primaryContainer: Color { tone("ECE5FF", "3D2A82", (1.0, 0.93), (0.45, 0.30)) }
    static var onPrimaryContainer: Color { tone("3B2A85", "EBE2FF", (0.6, 0.22), (0.9, 0.92)) }
    static var secondaryContainer: Color { tone("E7E0FB", "3A3350", (0.7, 0.92), (0.25, 0.26)) }
    static var surface: Color { tone("FBF9FF", "121017", (1.0, 0.985), (0.12, 0.07)) }
    static let onSurface = Color.dyn("1A1722", "ECE8F4")
    static let onVariant = Color.dyn("5A5468", "BDB6CA")
    static var container: Color { tone("F2EEFB", "1B1822", (0.5, 0.95), (0.13, 0.11)) }
    static var containerHigh: Color { tone("EBE6F7", "25212E", (0.45, 0.93), (0.13, 0.15)) }
    static var containerHighest: Color { tone("E2DCF2", "302B3B", (0.4, 0.90), (0.13, 0.19)) }
    static var outline: Color { tone("D9D3E6", "3C3649", (0.3, 0.86), (0.12, 0.25)) }
    static let pageBg = Color.dyn("EFEDF2", "0D0B12")
    static let error = Color.dyn("B3261E", "F2B8B5")
}

let accentChoices: [(Double, String)] = [(-1, "Фиолетовый"), (0, "Красный"), (24, "Оранжевый"), (45, "Жёлтый"), (140, "Зелёный"), (175, "Бирюзовый"), (210, "Синий"), (270, "Индиго"), (320, "Розовый")]

private struct BarInsetKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }
extension EnvironmentValues {
    /// Height taken by the floating bottom bar / mini player: scroll content and floating buttons keep this far from the bottom.
    var barInset: CGFloat { get { self[BarInsetKey.self] } set { self[BarInsetKey.self] = newValue } }
}

// MARK: - glass (Telegram-like translucent surfaces)

extension View {
    /// Frosted translucent surface with a hairline edge.
    func glass<S: Shape>(_ shape: S) -> some View {
        self.background(.ultraThinMaterial, in: shape)
            .overlay(shape.stroke(Pal.onSurface.opacity(0.08), lineWidth: 0.8))
    }
    /// Card: slightly see-through so the page background shows.
    func card<S: Shape>(_ shape: S) -> some View {
        self.background(Pal.surface.opacity(0.82), in: shape)
            .overlay(shape.stroke(Pal.onSurface.opacity(0.06), lineWidth: 0.8))
    }
}

/// Soft coloured wallpaper so the frosted bars have something to blur.
struct PageBackground: View {
    var body: some View {
        ZStack {
            Pal.pageBg
            RadialGradient(colors: [Pal.primary.opacity(0.20), .clear], center: .init(x: 0.1, y: 0.05), startRadius: 0, endRadius: 360)
            RadialGradient(colors: [Pal.primaryContainer.opacity(0.9), .clear], center: .init(x: 0.95, y: 0.55), startRadius: 0, endRadius: 420)
            RadialGradient(colors: [Pal.primary.opacity(0.12), .clear], center: .init(x: 0.2, y: 1.0), startRadius: 0, endRadius: 380)
        }.ignoresSafeArea()
    }
}

// MARK: - building blocks

struct TabTitle<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack {
            Text(title).font(.system(size: 30, weight: .bold)).foregroundColor(Pal.onSurface)
            Spacer()
            trailing
        }.padding(.horizontal, 20).padding(.top, 10).padding(.bottom, 6)
        .background(alignment: .top) {
            Rectangle().fill(.thinMaterial)
                .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.72), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                .ignoresSafeArea(edges: .top)
        }
    }
}

struct SectionLabel: View {
    let text: String
    init(_ t: String) { text = t }
    var body: some View {
        Text(text.uppercased()).font(.system(size: 13, weight: .bold)).foregroundColor(Color.dyn("3F5D95", "A9C1F0"))
            .padding(.horizontal, 24).padding(.top, 14).padding(.bottom, 2).frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SectionCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .card(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .padding(.horizontal, 14)
    }
}

struct NavRow: View {
    let icon: String
    let color: Color
    let title: String
    var subtitle: String = ""
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(color).frame(width: 54, height: 54)
                    .overlay(Image(systemName: icon).font(.system(size: 23, weight: .semibold)).foregroundColor(.white))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onSurface).lineLimit(1).minimumScaleFactor(0.8)
                    if !subtitle.isEmpty { Text(subtitle).font(.system(size: 14)).foregroundColor(Pal.onVariant).lineLimit(1).minimumScaleFactor(0.8) }
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 15, weight: .semibold)).foregroundColor(Pal.onVariant)
            }.padding(.horizontal, 16).padding(.vertical, 12).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("nav-" + title)
    }
}

struct RoundIconButton: View {
    let icon: String
    var size: CGFloat = 44
    var tint: Color = Pal.onSurface
    var bg: Color = Pal.surface
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: size * 0.42, weight: .semibold)).foregroundColor(tint)
                .frame(width: size, height: size).glass(Circle())
        }.buttonStyle(.plain)
    }
}

/// Page header with a round back button and a pill title (like the Android settings pages).
struct PageHeader: View {
    let title: String
    var back: (() -> Void)?
    var body: some View {
        ZStack {
            Text(title).font(.system(size: 20, weight: .bold)).foregroundColor(Pal.onSurface).lineLimit(1).minimumScaleFactor(0.7)
                .padding(.horizontal, 64)
            HStack {
                if let b = back { RoundIconButton(icon: "arrow.left", size: 44, action: b).accessibilityIdentifier("back") }
                Spacer()
            }
        }.frame(height: 46).padding(.horizontal, 14).padding(.vertical, 6)
    }
}

/// Swipe from the left edge goes back everywhere (the system gesture is off while the navigation bar is hidden).
extension UINavigationController: UIGestureRecognizerDelegate {
    override open func viewDidLoad() { super.viewDidLoad(); interactivePopGestureRecognizer?.delegate = self }
    public func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool { viewControllers.count > 1 }
}

/// For full-screen covers (they have no navigation stack to pop): a swipe from the left edge closes the page.
struct EdgeBack: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    func body(content: Content) -> some View {
        content.simultaneousGesture(DragGesture(minimumDistance: 20).onEnded { v in
            if v.startLocation.x < 28 && v.translation.width > 90 && abs(v.translation.height) < 80 { dismiss() }
        })
    }
}
extension View { func edgeBack() -> some View { modifier(EdgeBack()) } }

struct BounceStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.94 : 1).animation(.spring(response: 0.28, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// The floating bottom bar: the active section grows into a filled capsule with its name, your avatar sits at the end.
/// It never asks for more width than the screen gives (the label shrinks instead).
/// Springy press feedback: the button shrinks a little while it is held.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.92 : 1).animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

struct HomeBar: View {
    @Binding var tab: Int
    @EnvironmentObject var st: Store
    let unread: Bool
    private let items: [(String, String)] = [("Чаты", "bubble.left.and.bubble.right.fill"), ("Друзья", "person.2.fill"), ("Стена", "newspaper.fill"), ("Звонки", "phone.fill"), ("Настройки", "gearshape.fill")]

    var body: some View {
        // the labelled version if it fits, otherwise only icons (the active one stays a filled capsule)
        ViewThatFits(in: .horizontal) {
            bar(labels: true)
            bar(labels: false)
        }
        .padding(.horizontal, 12).padding(.bottom, 6)
    }

    private func bar(labels: Bool) -> some View {
        HStack(spacing: 2) {
            ForEach(0..<items.count, id: \.self) { i in
                let on = tab == i
                Button { if tab != i { UIImpactFeedbackGenerator(style: .light).impactOccurred() }; withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { tab = i } } label: {
                    HStack(spacing: 5) {
                        Image(systemName: items[i].1).font(.system(size: 19, weight: .semibold)).scaleEffect(on ? 1.1 : 1).animation(.spring(response: 0.3, dampingFraction: 0.55), value: on)
                        if on && labels { Text(items[i].0).font(.system(size: 13, weight: .bold)).lineLimit(1).fixedSize() }
                    }
                    .foregroundColor(on ? Pal.onPrimary : Pal.onVariant)
                    .padding(.horizontal, on ? 13 : 0)
                    .frame(minWidth: 40).frame(height: 42)
                    .background(on ? Pal.primary.opacity(0.92) : Color.clear).clipShape(Capsule())
                    .overlay(alignment: .topTrailing) { if i == 0 && unread && !on { let n = st.chats.filter { !$0.b("muted") }.reduce(0) { $0 + $1.i("unread") }; Text(n > 99 ? "99+" : "\(n)").font(.system(size: 10, weight: .bold)).foregroundColor(.white).padding(.horizontal, 5).frame(minWidth: 17, minHeight: 17).background(Capsule().fill(Pal.error)).offset(x: 2, y: 2).transition(.scale) } }
                }.buttonStyle(PressStyle()).accessibilityIdentifier("tab\(i)")
                if i < items.count - 1 { Spacer(minLength: 0) }
            }
            Spacer(minLength: 0)
            Button { if tab != 5 { UIImpactFeedbackGenerator(style: .light).impactOccurred() }; withAnimation { tab = 5 } } label: {
                AvatarView(url: st.me.s("avatar"), initials: initialsOf(st.me.s("name")), color: st.me.s("color"), size: 38)
                    .padding(4).background(Circle().fill(tab == 5 ? Color(hex: st.me.s("color").isEmpty ? "6D4FE0" : st.me.s("color")) : Color.clear))
                    .animation(.easeInOut(duration: 0.25), value: tab)
            }.buttonStyle(.plain).frame(width: 44).accessibilityIdentifier("tab5")
        }
        .padding(.horizontal, 8).frame(height: 56).frame(maxWidth: .infinity)
        .glass(Capsule())
        .shadow(color: .black.opacity(0.10), radius: 14, y: 4)
    }
}

struct LogoView: View {
    var size: CGFloat = 88
    var body: some View { Image("Logo").resizable().scaledToFit().frame(width: size, height: size) }
}

enum Pref {
    static let theme = "pref.theme"
}
