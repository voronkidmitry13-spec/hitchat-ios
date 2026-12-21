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

/// The same palette as the Android app (Theme.kt).
enum Pal {
    static let primary = Color.dyn("6D4FE0", "B9A2FF")
    static let primaryDeep = Color.dyn("5A3FD6", "8D70F0")
    static let onPrimary = Color.dyn("FFFFFF", "25104F")
    static let primaryContainer = Color.dyn("ECE5FF", "3D2A82")
    static let onPrimaryContainer = Color.dyn("3B2A85", "EBE2FF")
    static let secondaryContainer = Color.dyn("E7E0FB", "3A3350")
    static let surface = Color.dyn("FBF9FF", "121017")
    static let onSurface = Color.dyn("1A1722", "ECE8F4")
    static let onVariant = Color.dyn("5A5468", "BDB6CA")
    static let container = Color.dyn("F2EEFB", "1B1822")
    static let containerHigh = Color.dyn("EBE6F7", "25212E")
    static let containerHighest = Color.dyn("E2DCF2", "302B3B")
    static let outline = Color.dyn("D9D3E6", "3C3649")
    static let pageBg = Color.dyn("EFEDF2", "0D0B12")
    static let error = Color.dyn("B3261E", "F2B8B5")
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
            .background(Pal.surface).clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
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
                    Text(title).font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onSurface).lineLimit(1)
                    if !subtitle.isEmpty { Text(subtitle).font(.system(size: 14)).foregroundColor(Pal.onVariant).lineLimit(1) }
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 15, weight: .semibold)).foregroundColor(Pal.onVariant)
            }.padding(.horizontal, 16).padding(.vertical, 12).contentShape(Rectangle())
        }.buttonStyle(.plain)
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
                .frame(width: size, height: size).background(bg).clipShape(Circle())
        }.buttonStyle(.plain)
    }
}

/// Page header with a round back button and a pill title (like the Android settings pages).
struct PageHeader: View {
    let title: String
    var back: (() -> Void)?
    var body: some View {
        HStack(spacing: 10) {
            if let b = back { RoundIconButton(icon: "arrow.left", size: 46, action: b) }
            Text(title).font(.system(size: 20, weight: .bold)).foregroundColor(Pal.onSurface)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).frame(height: 46)
                .background(Pal.surface).clipShape(Capsule())
        }.padding(.horizontal, 14).padding(.vertical, 6)
    }
}

struct BounceStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.94 : 1).animation(.spring(response: 0.28, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// The floating bottom bar: the active section grows into a filled capsule with its name, your avatar sits at the end.
struct HomeBar: View {
    @Binding var tab: Int
    @EnvironmentObject var st: Store
    let unread: Bool
    private let items: [(String, String)] = [("Чаты", "bubble.left.and.bubble.right.fill"), ("Друзья", "person.2.fill"), ("Стена", "newspaper.fill"), ("Звонки", "phone.fill"), ("Настройки", "gearshape.fill")]
    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<items.count, id: \.self) { i in
                let on = tab == i
                Button { withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { tab = i } } label: {
                    HStack(spacing: 6) {
                        Image(systemName: items[i].1).font(.system(size: 21, weight: .semibold))
                            .overlay(alignment: .topTrailing) { if i == 0 && unread { Circle().fill(Pal.error).frame(width: 9, height: 9).offset(x: 5, y: -3) } }
                        if on { Text(items[i].0).font(.system(size: 13, weight: .bold)).lineLimit(1).fixedSize() }
                    }
                    .foregroundColor(on ? Pal.onPrimary : Pal.onVariant)
                    .padding(.horizontal, on ? 14 : 10).frame(height: 44)
                    .background(on ? Pal.primary : Color.clear).clipShape(Capsule())
                }.buttonStyle(.plain)
                if i < items.count - 1 { Spacer(minLength: 0) }
            }
            Spacer(minLength: 0)
            Button { withAnimation { tab = 5 } } label: {
                AvatarView(url: st.me.s("avatar"), initials: initialsOf(st.me.s("name")), color: st.me.s("color"), size: 44)
                    .overlay(Circle().stroke(tab == 5 ? Pal.primary : Color.clear, lineWidth: 3))
            }.buttonStyle(.plain)
        }
        .padding(.horizontal, 8).frame(height: 58)
        .background(Pal.containerHigh).clipShape(Capsule())
        .shadow(color: .black.opacity(0.16), radius: 12, y: 4)
        .padding(.horizontal, 12).padding(.bottom, 6)
    }
}

struct LogoView: View {
    var size: CGFloat = 88
    var body: some View { Image("Logo").resizable().scaledToFit().frame(width: size, height: size) }
}

enum Pref {
    static let theme = "pref.theme"
}
