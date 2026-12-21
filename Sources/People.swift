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

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                PhotosPicker(selection: $pick, matching: .images) {
                    AvatarView(url: chat.s("avatar"), initials: chat.s("initials"), color: chat.s("color"), size: 110)
                        .overlay(alignment: .bottomTrailing) { if multi && isAdmin { Image(systemName: "camera.fill").font(.system(size: 14)).foregroundColor(.white).padding(8).background(Pal.primary).clipShape(Circle()) } }
                }.disabled(!(multi && isAdmin))
                Text(chat.s("title")).font(.system(size: 26, weight: .bold)).foregroundColor(Pal.onSurface)
                if !chat.s("about").isEmpty { Text(chat.s("about")).foregroundColor(Pal.onVariant).multilineTextAlignment(.center).padding(.horizontal, 24) }

                if multi && isAdmin {
                    SectionLabel("Настройки")
                    SectionCard {
                        VStack(spacing: 0) {
                            TextField("Название", text: $title).padding(16)
                            Divider().padding(.leading, 16)
                            TextField("Описание", text: $about, axis: .vertical).padding(16)
                        }
                    }
                    Button { save() } label: { pill("Сохранить") }.padding(.horizontal, 14)
                }

                if multi {
                    SectionLabel("Участники · \(members.count)")
                    SectionCard {
                        ForEach(members.map(Box.init)) { u in
                            Button { profile = u.j } label: { memberRow(u.j) }.buttonStyle(.plain)
                                .contextMenu { memberMenu(u.j) }
                        }
                        if isAdmin {
                            Button { addSheet = true } label: {
                                HStack { Image(systemName: "person.badge.plus").foregroundColor(Pal.primary); Text("Добавить участников").foregroundColor(Pal.primary).font(.system(size: 17, weight: .semibold)); Spacer() }.padding(16)
                            }
                        }
                    }
                } else if let p = members.first(where: { $0.s("id") != meId }) {
                    SectionCard {
                        Button { profile = p } label: { memberRow(p) }.buttonStyle(.plain)
                    }
                }

                SectionLabel("Действия")
                SectionCard {
                    actionRow("pin", chat.b("pinned") ? "Открепить" : "Закрепить чат", "pin")
                    actionRow("mute", chat.b("muted") ? "Включить звук" : "Отключить уведомления", "bell.slash")
                    actionRow("archive", chat.b("archived") ? "Вернуть из архива" : "В архив", "archivebox")
                    actionRow("clear", "Очистить историю", "eraser", destructive: true)
                    if multi { actionRow("leave", "Покинуть", "rectangle.portrait.and.arrow.right", destructive: true) }
                }
                if !note.isEmpty { Text(note).foregroundColor(Pal.error).font(.footnote) }
                Spacer().frame(height: 30)
            }.padding(.top, 20)
        }
        .background(Pal.pageBg.ignoresSafeArea())
        .navigationTitle("Информация").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } } }
        .onAppear { title = chat.s("title"); about = chat.s("about") }
        .sheet(isPresented: $addSheet) { AddMembersSheet(chatId: id, existing: Set(members.map { $0.s("id") })) }
        .sheet(item: Binding(get: { profile.map { Box(j: $0) } }, set: { if $0 == nil { profile = nil } })) { b in NavigationStack { UserProfileView(user: b.j) }.environmentObject(st) }
        .onChange(of: pick) { it in upload(it) }
    }

    private func pill(_ t: String) -> some View {
        Text(t).font(.system(size: 17, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 50)
            .background(Pal.primary).foregroundColor(Pal.onPrimary).clipShape(Capsule())
    }

    private func memberRow(_ u: J) -> some View {
        HStack(spacing: 14) {
            AvatarView(url: u.s("avatar"), initials: initialsOf(u.s("name")), color: u.s("color"), size: 46)
            VStack(alignment: .leading, spacing: 1) {
                Text(u.s("name")).font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onSurface)
                Text(u.b("online") ? "в сети" : "был(а) недавно").font(.system(size: 13)).foregroundColor(u.b("online") ? Pal.primary : Pal.onVariant)
            }
            Spacer()
            if admins.contains(u.s("id")) { Text("админ").font(.system(size: 12, weight: .semibold)).foregroundColor(Pal.primary).padding(.horizontal, 8).padding(.vertical, 2).background(Pal.primaryContainer).clipShape(Capsule()) }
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
    var body: some View {
        NavigationStack {
            List(st.contacts.filter { !existing.contains($0.s("id")) }.map(Box.init)) { u in
                Button { if picked.contains(u.id) { picked.remove(u.id) } else { picked.insert(u.id) } } label: {
                    HStack(spacing: 12) {
                        AvatarView(url: u.j.s("avatar"), initials: initialsOf(u.j.s("name")), color: u.j.s("color"), size: 42)
                        Text(u.j.s("name")).foregroundColor(Pal.onSurface)
                        Spacer()
                        Image(systemName: picked.contains(u.id) ? "checkmark.circle.fill" : "circle").foregroundColor(Pal.primary)
                    }
                }
            }
            .navigationTitle("Добавить").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Добавить") { Task { _ = try? await API.patch("/api/chats/\(chatId)", ["action": "add", "userIds": Array(picked)]); await st.refresh(); dismiss() } }.disabled(picked.isEmpty)
                }
            }
        }
    }
}

/// Another person's profile: status, contact add/remove, message, music.
struct UserProfileView: View {
    @EnvironmentObject var st: Store
    @Environment(\.dismiss) private var dismiss
    let user: J
    @State private var full: J = [:]
    @State private var tracks: [J] = []
    @State private var isContact = false
    @State private var busy = false
    @State private var opened: String? = nil

    private var u: J { full.isEmpty ? user : full }
    private var id: String { user.s("id") }

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                AvatarView(url: u.s("avatar"), initials: initialsOf(u.s("name")), color: u.s("color"), size: 110).padding(.top, 18)
                Text(u.s("name")).font(.system(size: 26, weight: .bold)).foregroundColor(Pal.onSurface)
                if !u.s("username").isEmpty { Text("@" + u.s("username")).foregroundColor(Pal.onVariant) }
                Text(u.b("online") ? "в сети" : "был(а) недавно").font(.system(size: 14)).foregroundColor(u.b("online") ? Pal.primary : Pal.onVariant)
                if !u.s("about").isEmpty { Text(u.s("about")).foregroundColor(Pal.onSurface).multilineTextAlignment(.center).padding(.horizontal, 24).padding(.top, 4) }

                if id != st.me.s("id") {
                    HStack(spacing: 10) {
                        Button { message() } label: { btn("Написать", "bubble.left.fill", true) }
                        Button { toggleContact() } label: { btn(isContact ? "Убрать из контактов" : "В контакты", isContact ? "person.badge.minus" : "person.badge.plus", false) }
                    }.padding(.horizontal, 14).padding(.top, 8)
                }
                SectionLabel("О человеке")
                SectionCard {
                    VStack(alignment: .leading, spacing: 8) {
                        row("Подарки", "\(u.i("giftCount"))")
                        row("Юзернеймы", "\(u.i("usernameCount"))")
                    }.padding(16)
                }
                if !tracks.isEmpty {
                    SectionLabel("Музыка")
                    SectionCard {
                        ForEach(tracks.prefix(10).map(Box.init2)) { t in
                            HStack(spacing: 12) {
                                CoverThumb(url: t.j.s("cover"), size: 44, radius: 12)
                                VStack(alignment: .leading) { Text(t.j.s("title")).font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.onSurface).lineLimit(1); Text(t.j.s("artist")).font(.system(size: 13)).foregroundColor(Pal.onVariant) }
                                Spacer()
                            }.padding(.horizontal, 16).padding(.vertical, 8)
                        }
                    }
                }
                Spacer().frame(height: 30)
            }
        }
        .background(Pal.pageBg.ignoresSafeArea())
        .navigationTitle("Профиль").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } } }
        .task { await load() }
    }

    private func row(_ a: String, _ b: String) -> some View {
        HStack { Text(a).foregroundColor(Pal.onVariant); Spacer(); Text(b).foregroundColor(Pal.onSurface) }.font(.system(size: 17))
    }
    private func btn(_ t: String, _ icon: String, _ primary: Bool) -> some View {
        Label(t, systemImage: icon).font(.system(size: 15, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 48)
            .background(primary ? Pal.primary : Pal.containerHigh).foregroundColor(primary ? Pal.onPrimary : Pal.onSurface).clipShape(Capsule())
    }

    private func load() async {
        if Store.demo { return }
        if let d = try? await API.get("/api/users/\(id)") { full = d.o("user") ?? d }
        if let t = try? await API.get("/api/users/\(id)/music") { tracks = t.a("tracks") }
        if let c = try? await API.get("/api/contacts") { isContact = c.a("users").contains { $0.s("id") == id } }
    }
    private func message() {
        Task {
            if let d = try? await API.post("/api/chats", ["userId": id]) { _ = d; await st.refresh(); st.tab = 0; dismiss() }
        }
    }
    private func toggleContact() {
        Task {
            if isContact { _ = try? await API.delete("/api/contacts/\(id)") } else { _ = try? await API.post("/api/contacts/\(id)") }
            isContact.toggle(); await st.refresh()
        }
    }
}


/// "Друзья": your contacts, search for people, open profiles.
struct FriendsView: View {
    @EnvironmentObject var st: Store
    @State private var q = ""
    @State private var found: [J] = []
    @State private var contacts: [J] = []
    @State private var profile: J? = nil

    private var list: [J] { q.count >= 2 ? found : (contacts.isEmpty ? st.contacts : contacts) }

    var body: some View {
        VStack(spacing: 0) {
            TabTitle(title: "Друзья") { EmptyView() }
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").foregroundColor(Pal.onSurface)
                TextField("Найти людей", text: $q).onChange(of: q) { v in find(v) }
            }.padding(.horizontal, 18).frame(height: 50).background(Pal.containerHigh).clipShape(Capsule()).padding(.horizontal, 16).padding(.bottom, 8)
            if list.isEmpty {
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
                                        Text(u.j.s("name")).font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onSurface)
                                        if !u.j.s("username").isEmpty { Text("@" + u.j.s("username")).font(.system(size: 14)).foregroundColor(Pal.onVariant) }
                                    }
                                    Spacer()
                                }.padding(.horizontal, 16).padding(.vertical, 8)
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .background(Pal.surface)
        .sheet(item: Binding(get: { profile.map { Box(j: $0) } }, set: { if $0 == nil { profile = nil } })) { b in NavigationStack { UserProfileView(user: b.j) }.environmentObject(st) }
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
