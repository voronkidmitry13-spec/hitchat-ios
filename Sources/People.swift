import SwiftUI
import PhotosUI

/// Group / channel / private chat details: members, roles, rename, avatar, leave.
struct ChatInfoView: View {
    @EnvironmentObject var st: Store
    @Environment(\.dismiss) private var dismiss
    let chat: J
    @State private var title = ""
    @State private var about = ""
    @State private var addSheet = false
    @State private var pick: PhotosPickerItem? = nil
    @State private var note = ""
    @State private var profile: J? = nil

    private var id: String { chat.s("id") }
    private var meId: String { st.me.s("id") }
    private var admins: [String] { (chat["admins"] as? [String]) ?? [] }
    private var isAdmin: Bool { admins.contains(meId) }
    private var multi: Bool { chat.s("type") == "group" || chat.s("type") == "channel" }
    private var members: [J] { chat.a("participants") }

    @State private var editing = false
    @State private var bannerPick: PhotosPickerItem? = nil
    @State private var confirm: String? = nil
    private var peer: J? { members.first { $0.s("id") != meId } }
    private var owner: String { chat.s("ownerId").isEmpty ? (admins.first ?? "") : chat.s("ownerId") }
    private var isOwner: Bool { owner == meId }
    private func role(_ uid: String) -> String { uid == owner ? "Владелец" : (admins.contains(uid) ? "Админ" : "") }
    private var coverBanner: String { multi ? chat.s("banner") : (peer?.s("banner") ?? "") }
    private var coverColor: Color { Color(hex: (multi ? chat.s("color") : (peer?.s("color") ?? chat.s("color"))).isEmpty ? "6D4FE0" : (multi ? chat.s("color") : (peer?.s("color") ?? chat.s("color")))) }
    private var status: String {
        switch chat.s("type") {
        case "saved": return "Заметки и сохранённые сообщения"
        case "channel": return "\(max(chat.i("memberCount"), members.count)) подписчиков"
        case "group": return "\(members.count) участников · \(members.filter { $0.b("online") && $0.s("id") != meId }.count) в сети"
        default: return (peer?.b("online") ?? false) ? "в сети" : seen(peer)
        }
    }
    private func seen(_ u: J?) -> String { let t = u?.s("lastSeen") ?? ""; return t.isEmpty ? "был(а) недавно" : "был(а) " + ago(t) }

    var body: some View {
        ZStack(alignment: .top) {
            ScrollView {
                VStack(spacing: 12) {
                    // cover: banner that dissolves into the page, big avatar, title, status
                    ZStack(alignment: .bottom) {
                        BannerView(banner: coverBanner, accent: coverColor, height: 250, pageBg: AnyView(PageBackground())).frame(maxHeight: .infinity, alignment: .top)
                        VStack(spacing: 6) {
                            PhotosPicker(selection: $pick, matching: .images) {
                                ChatAvatar(c: chat, size: 104).padding(4).background(Pal.pageBg, in: Circle()).shadow(color: .black.opacity(0.2), radius: 8, y: 3)
                            }.disabled(!(multi && isAdmin))
                            Text(chat.s("title")).font(.system(size: 26, weight: .bold)).foregroundColor(Pal.onSurface).multilineTextAlignment(.center).padding(.horizontal, 20)
                            Text(status).font(.system(size: 15)).foregroundColor(Pal.onVariant)
                            if !multi, let p = peer {
                                if !p.s("username").isEmpty { Text("@" + p.s("username")).font(.system(size: 15)).foregroundColor(Pal.primary) }
                                if !p.s("about").isEmpty { Text(plainCE(p.s("about"))).foregroundColor(Pal.onSurface).multilineTextAlignment(.center).padding(.horizontal, 24).padding(.top, 4) }
                            }
                        }
                    }.frame(height: 400)

                    if multi && !chat.s("about").isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Описание").font(.system(size: 12)).foregroundColor(Pal.onVariant)
                            Text(plainCE(chat.s("about"))).foregroundColor(Pal.onSurface)
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(14).card(RoundedRectangle(cornerRadius: 18, style: .continuous)).padding(.horizontal, 16)
                    }

                    HStack(spacing: 10) {
                        tile(chat.b("muted") ? "bell.fill" : "bell.slash.fill", chat.b("muted") ? "Включить звук" : "Без звука") { act("mute") }
                        if multi && isAdmin { tile("person.badge.plus", "Добавить") { addSheet = true } }
                        tile("pin.fill", chat.b("pinned") ? "Открепить" : "Закрепить") { act("pin") }
                    }.padding(.horizontal, 16)

                    if multi && editing && isAdmin {
                        SectionLabel("Настройки")
                        SectionCard {
                            VStack(spacing: 0) {
                                TextField("Название", text: $title).padding(16)
                                Divider().padding(.leading, 16)
                                TextField("Описание", text: $about, axis: .vertical).padding(16)
                                Divider().padding(.leading, 16)
                                HStack {
                                    PhotosPicker(selection: $bannerPick, matching: .images) { Label("Баннер", systemImage: "photo").foregroundColor(Pal.primary) }
                                    Spacer()
                                    if !chat.s("banner").isEmpty { Button("Убрать") { Task { _ = try? await API.patch("/api/chats/\(id)", ["action": "update", "banner": ""]); await st.refresh() } }.foregroundColor(Pal.error) }
                                }.padding(16)
                            }
                        }
                        Button { save() } label: { pill("Сохранить") }.padding(.horizontal, 14)
                    }

                    if multi && (chat.s("type") != "channel" || isAdmin) {
                        SectionLabel((chat.s("type") == "channel" ? "Подписчики" : "Участники") + " · \(max(chat.i("memberCount"), members.count))")
                        SectionCard {
                            ForEach(sortedMembers.map(Box.init)) { u in
                                HStack(spacing: 0) {
                                    Button { profile = u.j } label: { memberRow(u.j) }.buttonStyle(.plain)
                                    if multi && (isOwner || isAdmin) && u.id != meId && u.id != owner {
                                        Menu { memberMenu(u.j) } label: { Image(systemName: "ellipsis").foregroundColor(Pal.onVariant).frame(width: 44, height: 44) }
                                    }
                                }
                            }
                        }
                        VStack(spacing: 8) {
                            Button { confirm = "leave" } label: { HStack { Image(systemName: "rectangle.portrait.and.arrow.right"); Text("Покинуть " + (chat.s("type") == "channel" ? "канал" : "группу")) }.foregroundColor(Pal.error).frame(maxWidth: .infinity).frame(height: 48).overlay(Capsule().stroke(Pal.error.opacity(0.6), lineWidth: 1.5)) }
                            if isOwner { Button { confirm = "delete" } label: { Text("Удалить " + (chat.s("type") == "channel" ? "канал" : "группу")).font(.system(size: 17, weight: .semibold)).foregroundColor(.white).frame(maxWidth: .infinity).frame(height: 48).background(Pal.error).clipShape(Capsule()) } }
                        }.padding(.horizontal, 16)
                    } else if !multi {
                        SectionCard {
                            actionRow("archive", chat.b("archived") ? "Вернуть из архива" : "В архив", "archivebox")
                            actionRow("clear", "Очистить историю", "eraser", destructive: true)
                        }
                    }
                    if !note.isEmpty { Text(note).foregroundColor(Pal.error).font(.footnote) }
                    Spacer().frame(height: 30)
                }
            }
            .ignoresSafeArea(edges: .top)
            HStack {
                RoundIconButton(icon: "arrow.left", size: 42) { dismiss() }
                Spacer()
                if multi && isAdmin { RoundIconButton(icon: editing ? "checkmark" : "pencil", size: 42) { editing.toggle() } }
            }.padding(.horizontal, 10).padding(.top, 6)
        }
        .background(PageBackground())
        .toolbar(.hidden, for: .navigationBar).edgeBack()
        .onAppear { title = chat.s("title"); about = chat.s("about") }
        .fullScreenCover(isPresented: $addSheet) { AddMembersSheet(chatId: id, existing: Set(members.map { $0.s("id") })) }
        .fullScreenCover(item: Binding(get: { profile.map { Box(j: $0) } }, set: { if $0 == nil { profile = nil } })) { b in NavigationStack { UserProfileView(user: b.j) }.environmentObject(st) }
        .onChange(of: pick) { it in upload(it) }
        .onChange(of: bannerPick) { it in uploadBanner(it) }
        .confirmationDialog(confirm == "delete" ? "Удалить для всех? Отменить нельзя." : "Покинуть «\(chat.s("title"))»?", isPresented: Binding(get: { confirm != nil }, set: { if !$0 { confirm = nil } }), titleVisibility: .visible) {
            Button(confirm == "delete" ? "Удалить" : "Покинуть", role: .destructive) { let a = confirm ?? "leave"; Task { do { _ = try await API.patch("/api/chats/\(id)", ["action": a]); await st.refresh(); dismiss() } catch { note = error.localizedDescription } } }
            Button("Отмена", role: .cancel) {}
        }
    }

    private var sortedMembers: [J] {
        members.sorted { a, b in
            let ra = !role(a.s("id")).isEmpty, rb = !role(b.s("id")).isEmpty
            if ra != rb { return ra }
            if a.b("online") != b.b("online") { return a.b("online") }
            return a.s("name") < b.s("name")
        }
    }

    private func tile(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 22)).foregroundColor(Pal.primary)
                Text(label).font(.system(size: 12, weight: .bold)).foregroundColor(Pal.onVariant).lineLimit(1).minimumScaleFactor(0.8)
            }.frame(maxWidth: .infinity).frame(height: 64).card(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }.buttonStyle(BounceStyle())
    }

    private func act(_ a: String) { Task { _ = try? await API.patch("/api/chats/\(id)", ["action": a]); await st.refresh() } }

    private func uploadBanner(_ it: PhotosPickerItem?) {
        guard let it = it else { return }
        Task {
            if let d = try? await it.loadTransferable(type: Data.self), let u = try? await API.upload(name: "banner.jpg", data: d) {
                _ = try? await API.patch("/api/chats/\(id)", ["action": "update", "banner": u]); await st.refresh()
            }
            bannerPick = nil
        }
    }

    private func pill(_ t: String) -> some View {
        Text(t).font(.system(size: 17, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 50)
            .background(Pal.primary).foregroundColor(Pal.onPrimary).clipShape(Capsule())
    }

    private func memberRow(_ u: J) -> some View {
        HStack(spacing: 14) {
            AvatarView(url: u.s("avatar"), initials: initialsOf(u.s("name")), color: u.s("color"), size: 46)
            VStack(alignment: .leading, spacing: 1) {
                MarkedName(u: u, size: 17).font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onSurface)
                Text((u.s("id") == meId ? "вы · " : "") + (u.b("online") ? "в сети" : seen(u))).font(.system(size: 13)).foregroundColor(u.b("online") ? Pal.primary : Pal.onVariant)
            }
            Spacer()
            if !role(u.s("id")).isEmpty { Text(role(u.s("id"))).font(.system(size: 12, weight: .semibold)).foregroundColor(Pal.primary).padding(.horizontal, 8).padding(.vertical, 2).background(Pal.primaryContainer).clipShape(Capsule()) }
        }.padding(.horizontal, 16).padding(.vertical, 8)
    }

    @ViewBuilder private func memberMenu(_ u: J) -> some View {
        let uid = u.s("id")
        if multi && isAdmin && uid != meId {
            if admins.contains(uid) { Button { memberAct("demote", uid) } label: { Label("Снять админа", systemImage: "person.fill.badge.minus") } }
            else { Button { memberAct("promote", uid) } label: { Label("Сделать админом", systemImage: "person.fill.badge.plus") } }
            Button(role: .destructive) { memberAct("remove", uid) } label: { Label("Исключить", systemImage: "person.fill.xmark") }
        }
    }

    private func actionRow(_ a: String, _ t: String, _ icon: String, destructive: Bool = false) -> some View {
        Button {
            Task {
                do { _ = try await API.patch("/api/chats/\(id)", ["action": a]); await st.refresh(); if a == "leave" || a == "clear" { dismiss() } }
                catch { note = error.localizedDescription }
            }
        } label: {
            HStack { Image(systemName: icon).frame(width: 26); Text(t).font(.system(size: 17)); Spacer() }
                .foregroundColor(destructive ? Pal.error : Pal.onSurface).padding(16)
        }
    }

    private func memberAct(_ a: String, _ uid: String) {
        Task { do { _ = try await API.patch("/api/chats/\(id)", ["action": a, "userId": uid]); await st.refresh() } catch { note = error.localizedDescription } }
    }

    private func save() {
        Task { do { _ = try await API.patch("/api/chats/\(id)", ["action": "update", "title": title, "about": about]); await st.refresh(); note = "" } catch { note = error.localizedDescription } }
    }

    private func upload(_ it: PhotosPickerItem?) {
        guard let it = it else { return }
        Task {
            if let d = try? await it.loadTransferable(type: Data.self), let u = try? await API.upload(name: "chat.jpg", data: d) {
                _ = try? await API.patch("/api/chats/\(id)", ["action": "update", "avatar": u]); await st.refresh()
            }
            pick = nil
        }
    }
}

struct AddMembersSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var st: Store
    let chatId: String
    let existing: Set<String>
    @State private var picked: Set<String> = []
    private var list: [Box] { st.contacts.filter { !existing.contains($0.s("id")) }.map(Box.init) }
    var body: some View {
        AppPage(title: "Добавить", action: "Добавить", actionDisabled: picked.isEmpty, onAction: {
            Task { _ = try? await API.patch("/api/chats/\(chatId)", ["action": "add", "userIds": Array(picked)]); await st.refresh(); dismiss() }
        }) {
            SectionCard {
                ForEach(list) { u in
                    Button { if picked.contains(u.id) { picked.remove(u.id) } else { picked.insert(u.id) } } label: {
                        HStack(spacing: 12) {
                            AvatarView(url: u.j.s("avatar"), initials: initialsOf(u.j.s("name")), color: u.j.s("color"), size: 42)
                            MarkedName(u: u.j, size: 17).foregroundColor(Pal.onSurface)
                            Spacer()
                            Image(systemName: picked.contains(u.id) ? "checkmark.circle.fill" : "circle").foregroundColor(Pal.primary)
                        }.padding(.horizontal, 16).padding(.vertical, 8).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }
    }
}

/// "Друзья": your contacts, search for people, open profiles.
struct FriendsView: View {
    @EnvironmentObject var st: Store
    @Environment(\.barInset) private var barInset
    @State private var q = ""
    @State private var found: [J] = []
    @State private var contacts: [J] = []
    @State private var profile: J? = nil

    private var list: [J] { q.count >= 2 ? found : (contacts.isEmpty ? st.contacts : contacts) }

    private var friendsHeader: some View {
        VStack(spacing: 0) {
            TabTitle(title: "Друзья") { EmptyView() }
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").foregroundColor(Pal.onSurface)
                TextField("Найти людей", text: $q).onChange(of: q) { v in find(v) }
            }.padding(.horizontal, 18).frame(height: 50).glass(Capsule()).padding(.horizontal, 16).padding(.bottom, 8)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if list.isEmpty {
                friendsHeader
                Spacer()
                Text(q.count >= 2 ? "Никого не нашли" : "Пока никого").font(.system(size: 20, weight: .semibold)).foregroundColor(Pal.onSurface)
                Text("Найдите людей по имени или @юзернейму").foregroundColor(Pal.onVariant).padding(.top, 4)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(list.map(Box.init)) { u in
                            Button { profile = u.j } label: {
                                HStack(spacing: 14) {
                                    AvatarView(url: u.j.s("avatar"), initials: initialsOf(u.j.s("name")), color: u.j.s("color"), size: 52)
                                    VStack(alignment: .leading) {
                                        MarkedName(u: u.j, size: 17).font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onSurface)
                                        if !u.j.s("username").isEmpty { Text("@" + u.j.s("username")).font(.system(size: 14)).foregroundColor(Pal.onVariant) }
                                    }
                                    Spacer()
                                }.padding(.horizontal, 16).padding(.vertical, 8)
                            }.buttonStyle(.plain)
                        }
                    }.padding(.bottom, barInset)
                }
                .safeAreaInset(edge: .top, spacing: 0) { friendsHeader }
            }
        }
        .background(PageBackground())
        .fullScreenCover(item: Binding(get: { profile.map { Box(j: $0) } }, set: { if $0 == nil { profile = nil } })) { b in NavigationStack { UserProfileView(user: b.j) }.environmentObject(st) }
        .task { if !Store.demo, let d = try? await API.get("/api/contacts") { contacts = d.a("users") } }
    }

    private func find(_ v: String) {
        guard v.count >= 2 else { found = []; return }
        Task {
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard v == q else { return }
            if let d = try? await API.get("/api/users?search=\(API.enc(v))") { found = d.a("users") }
        }
    }
}
