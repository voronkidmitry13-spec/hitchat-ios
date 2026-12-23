import SwiftUI

/// Own full-screen page instead of a system sheet: round back button, title pill, optional action button.
struct AppPage<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    var action: String? = nil
    var actionDisabled = false
    var scroll = true
    var share: URL? = nil
    var onAction: () -> Void = {}
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                RoundIconButton(icon: "arrow.left", size: 46) { dismiss() }.accessibilityIdentifier("back")
                Text(title).font(.system(size: 20, weight: .bold)).foregroundColor(Pal.onSurface).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).frame(height: 46).glass(Capsule())
                if let s = share {
                    ShareLink(item: s) {
                        Image(systemName: "square.and.arrow.up").font(.system(size: 18, weight: .semibold)).foregroundColor(Pal.onSurface)
                            .frame(width: 46, height: 46).glass(Circle())
                    }
                }
                if let a = action {
                    Button(action: onAction) {
                        Text(a).font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.onPrimary).padding(.horizontal, 18).frame(height: 46)
                            .background(Pal.primary.opacity(actionDisabled ? 0.35 : 1)).clipShape(Capsule())
                    }.disabled(actionDisabled)
                }
            }.padding(.horizontal, 14).padding(.vertical, 6)
            if scroll {
                GeometryReader { geo in
                    ScrollView {
                        VStack(spacing: 10) { content }.frame(width: geo.size.width).padding(.top, 8).padding(.bottom, 40)
                    }.scrollDismissesKeyboard(.interactively)
                }
            } else {
                content
            }
        }
        .background(PageBackground())
        .toolbar(.hidden, for: .navigationBar).edgeBack()
    }
}

/// Section of a form page: small caps title, rounded card with rows, optional footer.
struct FSection<Content: View>: View {
    var title: String? = nil
    var footer: String? = nil
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) {
            if let t = title { SectionLabel(t) }
            SectionCard { VStack(spacing: 0) { content } }.padding(.top, title == nil ? 0 : 4)
            if let f = footer {
                Text(f).font(.footnote).foregroundColor(Pal.onVariant).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 28).padding(.top, 6)
            }
        }
    }
}
