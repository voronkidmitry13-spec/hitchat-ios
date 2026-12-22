import SwiftUI
import UIKit

/// Folders are the ones the user creates (ids start with "f_"), stored on the server like in the Android app.
func folderMatches(_ f: J, _ c: J) -> Bool {
    if f.b("unreadOnly") && c.i("unread") == 0 { return false }
    if c.b("archived") { return false }
    let ids = (f["chats"] as? [String]) ?? [], types = (f["types"] as? [String]) ?? []
    if ids.contains(c.s("id")) { return true }
    let t = c.s("type"), isBot = c.a("participants").contains { $0.b("bot") }
    if t == "private" && !isBot && types.contains("private") { return true }
    if (t == "group" || t == "channel") && types.contains("group") { return true }
    if t == "private" && isBot && types.contains("bots") { return true }
    return false
}

struct FoldersPage: View {
    @EnvironmentObject var st: Store
    @State private var edit: J? = nil
    @State private var err = ""

    private var custom: [J] { st.folders.filter { $0.s("id").hasPrefix("f_") } }

    var body: some View {
        SubPage(title: "Папки") {
            Text("Свои вкладки над списком чатов: по типу чатов или по выбранным").font(.system(size: 14)).foregroundColor(Pal.onVariant).padding(.horizontal, 20).frame(maxWidth: .infinity, alignment: .leading)
            SectionCard {
                if custom.isEmpty { Text("Папок пока нет").foregroundColor(Pal.onVariant).padding(18) }
                ForEach(custom.map(Box.init)) { f in
                    Button { edit = f.j } label: {
                        HStack(spacing: 14) {
                            Text(f.j.s("emoji").isEmpty ? "📁" : f.j.s("emoji")).font(.system(size: 26)).frame(width: 44, height: 44).background(Pal.primaryContainer).clipShape(Circle())
                            VStack(alignment: .leading, spacing: 2) {
                                Text(f.j.s("name")).font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onSurface)
                                Text("Чатов: \(((f.j["chats"] as? [String]) ?? []).count)" + typesText(f.j)).font(.system(size: 13)).foregroundColor(Pal.onVariant)
                            }
                            Spacer()
                            if f.j.b("hidden") { Image(systemName: "eye.slash").foregroundColor(Pal.onVariant) }
                            Image(systemName: "chevron.right").foregroundColor(Pal.onVariant)
                        }.padding(.horizontal, 16).padding(.vertical, 10)
                    }.buttonStyle(.plain)
                }
                Button { edit = ["id": "f_" + randomId(), "name": "", "emoji": "", "hidden": false, "types": [] as [String], "unreadOnly": false, "chats": [] as [String]] } label: {
                    HStack { Image(systemName: "plus.circle.fill"); Text("Новая папка"); Spacer() }.font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.primary).padding(16)
                }
            }
            if !err.isEmpty { Text(err).foregroundColor(Pal.error).font(.footnote) }
        }
        .fullScreenCover(item: Binding(get: { edit.map { Box(j: $0) } }, set: { if $0 == nil { edit = nil } })) { b in
            FolderEditor(folder: b.j, isNew: !custom.contains { $0.s("id") == b.id }) { saved in apply(saved) } onDelete: { delete(b.id) }.environmentObject(st)
        }
    }

    private func typesText(_ f: J) -> String {
        let t = (f["types"] as? [String]) ?? []
        if t.isEmpty { return "" }
        return " · " + t.map { $0 == "private" ? "личные" : $0 == "group" ? "группы" : "боты" }.joined(separator: ", ")
    }

    private func randomId() -> String { String((0..<8).map { _ in "abcdefghijklmnopqrstuvwxyz0123456789".randomElement()! }) }

    private func apply(_ f: J) {
        var list = custom
        if let i = list.firstIndex(where: { $0.s("id") == f.s("id") }) { list[i] = f } else { list.append(f) }
        save(list)
    }
    private func delete(_ id: String) { save(custom.filter { $0.s("id") != id }) }

    private func save(_ list: [J]) {
        Task {
            do { _ = try await API.put("/api/folders", ["folders": list]); await st.refresh(); err = "" } catch { err = error.localizedDescription }
        }
    }
}

struct FolderEditor: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var st: Store
    @State var folder: J
    let isNew: Bool
    var onSave: (J) -> Void
    var onDelete: () -> Void

    private var types: [String] { (folder["types"] as? [String]) ?? [] }
    private var chats: [String] { (folder["chats"] as? [String]) ?? [] }

    var body: some View {
        NavigationStack {
            AppPage(title: isNew ? "Новая папка" : "Папка", action: "Сохранить",
                    actionDisabled: folder.s("name").trimmingCharacters(in: .whitespaces).isEmpty,
                    onAction: { onSave(folder); dismiss() }) {
                FSection(title: "Название") {
                    TextField("Работа, друзья, учёба…", text: Binding(get: { folder.s("name") }, set: { folder["name"] = String($0.prefix(24)) })).font(.system(size: 17)).padding(16)
                    Divider().padding(.leading, 16)
                    TextField("Эмодзи (необязательно)", text: Binding(get: { folder.s("emoji") }, set: { folder["emoji"] = String($0.prefix(2)) })).font(.system(size: 17)).padding(16)
                }
                FSection(title: "Какие чаты попадут сюда") {
                    toggle("Личные чаты", "private"); Divider().padding(.leading, 16)
                    toggle("Группы и каналы", "group"); Divider().padding(.leading, 16)
                    toggle("Боты", "bots"); Divider().padding(.leading, 16)
                    Toggle("Только непрочитанные", isOn: Binding(get: { folder.b("unreadOnly") }, set: { folder["unreadOnly"] = $0 })).padding(.horizontal, 16).padding(.vertical, 8).tint(Pal.primary)
                }
                FSection(title: "Выбранные чаты") {
                    ForEach(st.chats.map(Box.init)) { c in
                        Button {
                            var l = chats; if let i = l.firstIndex(of: c.id) { l.remove(at: i) } else { l.append(c.id) }
                            folder["chats"] = l
                        } label: {
                            HStack(spacing: 12) {
                                ChatAvatar(c: c.j, size: 36)
                                Text(c.j.s("title")).foregroundColor(Pal.onSurface)
                                Spacer()
                                Image(systemName: chats.contains(c.id) ? "checkmark.circle.fill" : "circle").foregroundColor(Pal.primary)
                            }.padding(.horizontal, 16).padding(.vertical, 8).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
                FSection { Toggle("Скрыть папку", isOn: Binding(get: { folder.b("hidden") }, set: { folder["hidden"] = $0 })).padding(.horizontal, 16).padding(.vertical, 8).tint(Pal.primary) }
                if !isNew {
                    Button { onDelete(); dismiss() } label: {
                        Text("Удалить папку").font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.error).frame(maxWidth: .infinity).frame(height: 50)
                            .overlay(Capsule().stroke(Pal.error.opacity(0.6), lineWidth: 1.5))
                    }.padding(.horizontal, 14)
                }
            }
        }
    }

    private func toggle(_ title: String, _ key: String) -> some View {
        Toggle(title, isOn: Binding(get: { types.contains(key) }, set: { on in
            var t = types; if on { if !t.contains(key) { t.append(key) } } else { t.removeAll { $0 == key } }
            folder["types"] = t
        })).padding(.horizontal, 16).padding(.vertical, 8).tint(Pal.primary)
    }
}

/// Chat avatar: Favorites gets the blue bookmark badge like in the Android app, everything else the usual picture / initials.
struct ChatAvatar: View {
    let c: J
    var size: CGFloat = 46
    var body: some View {
        if c.s("type") == "saved" {
            Circle().fill(LinearGradient(colors: [Color(hex: "42A5F5"), Color(hex: "1565C0")], startPoint: .top, endPoint: .bottom))
                .frame(width: size, height: size)
                .overlay(Image(systemName: "bookmark.fill").font(.system(size: size * 0.42)).foregroundColor(.white))
        } else {
            AvatarView(url: c.s("avatar"), initials: c.s("initials"), color: c.s("color"), size: size)
        }
    }
}

// MARK: - the system swipe-back gesture keeps working although the navigation bar is hidden

extension UINavigationController: UIGestureRecognizerDelegate {
    override open func viewDidLoad() {
        super.viewDidLoad()
        interactivePopGestureRecognizer?.delegate = self
    }
    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool { viewControllers.count > 1 }
}

/// Swipe a message to the left to reply to it (like Telegram).
struct SwipeToReply: ViewModifier {
    var onReply: () -> Void
    @State private var dx: CGFloat = 0
    @State private var fired = false
    func body(content: Content) -> some View {
        content
            .offset(x: dx)
            .overlay(alignment: .trailing) {
                Image(systemName: "arrowshape.turn.up.left.fill").foregroundColor(Pal.primary).opacity(min(1, Double(-dx) / 60)).scaleEffect(min(1, max(0.4, -dx / 60))).offset(x: 34)
            }
            .simultaneousGesture(DragGesture(minimumDistance: 24, coordinateSpace: .local)
                .onChanged { v in
                    guard abs(v.translation.width) > abs(v.translation.height) * 1.6, v.translation.width < 0 else { return }
                    dx = max(-80, v.translation.width * 0.7)
                    if dx < -56 && !fired { fired = true; UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                }
                .onEnded { _ in
                    if dx < -56 { onReply() }
                    fired = false
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { dx = 0 }
                })
    }
}
extension View { func swipeToReply(_ f: @escaping () -> Void) -> some View { modifier(SwipeToReply(onReply: f)) } }
