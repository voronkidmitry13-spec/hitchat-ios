import SwiftUI
import PhotosUI

struct ChatsView: View {
    @EnvironmentObject var st: Store
    @State private var q = ""
    @State private var open: J? = nil
    @State private var pushed = false

    private var list: [Box] {
        st.chats.map(Box.init).filter { q.isEmpty || $0.j.s("title").localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    LogoView(size: 46)
                    Text("hitchat").font(.system(size: 30, weight: .bold)).foregroundColor(Pal.onSurface)
                    Spacer()
                }.padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 10)

                HStack(spacing: 12) {
                    Image(systemName: "magnifyingglass").font(.system(size: 19, weight: .medium)).foregroundColor(Pal.onSurface)
                    TextField("Поиск людей, чатов и сообщений", text: $q).font(.system(size: 17))
                }
                .padding(.horizontal, 18).frame(height: 54).background(Pal.containerHigh).clipShape(Capsule())
                .padding(.horizontal, 16).padding(.bottom, 10)

                if st.chats.isEmpty {
                    Spacer(); ProgressView(); Spacer()
                } else {
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(list) { c in
                                Button { open = c.j; pushed = true } label: { ChatRow(c: c.j) }.buttonStyle(.plain)
                            }
                        }.padding(.bottom, 20)
                    }
                    .refreshable { await st.refresh() }
                }
            }
            .background(Pal.surface)
            .navigationDestination(isPresented: $pushed) { if let c = open { ChatView(chat: c) } }
            .toolbar(.hidden, for: .navigationBar)
        }
    }
}

struct ChatRow: View {
    let c: J
    var body: some View {
        HStack(spacing: 14) {
            AvatarView(url: c.s("avatar"), initials: c.s("initials"), color: c.s("color"), size: 56)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(c.s("title")).font(.system(size: 18, weight: .semibold)).foregroundColor(Pal.onSurface).lineLimit(1)
                    if c.b("pinned") { Image(systemName: "pin.fill").font(.system(size: 12)).foregroundColor(Pal.onVariant) }
                    Spacer()
                    Text(clock(c.o("lastMessage")?.s("createdAt") ?? c.s("createdAt"))).font(.system(size: 14)).foregroundColor(Pal.onVariant)
                }
                HStack {
                    Text(preview).font(.system(size: 16)).foregroundColor(Pal.onVariant).lineLimit(1)
                    Spacer()
                    if c.i("unread") > 0 {
                        Text("\(c.i("unread"))").font(.system(size: 13, weight: .bold)).foregroundColor(Pal.onPrimary)
                            .padding(.horizontal, 8).frame(minWidth: 24, minHeight: 24)
                            .background(c.b("muted") ? Pal.onVariant : Pal.primary).clipShape(Capsule())
                    }
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(c.b("pinned") ? Pal.container : Color.clear)
        .contentShape(Rectangle())
    }
    private var preview: String {
        guard let m = c.o("lastMessage") else { return "Нет сообщений" }
        let t = m.s("text")
        if !t.isEmpty { return t }
        return m["attachment"] is J ? "Вложение" : "Сообщение"
    }
}

struct ChatView: View {
    @EnvironmentObject var st: Store
    @Environment(\.dismiss) private var dismiss
    let chat: J
    @State private var text = ""
    @State private var sending = false
    @State private var pick: PhotosPickerItem?
    @FocusState private var focus: Bool

    private var id: String { chat.s("id") }
    private var msgs: [Box] { (st.messages[id] ?? []).map(Box.init) }
    private var meId: String { st.me.s("id") }
    private var canSend: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var subtitle: String {
        switch chat.s("type") {
        case "saved": return "Заметки и сохранённые сообщения"
        case "group", "channel": return "\(chat.i("memberCount")) участников"
        default: return "в сети"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                RoundIconButton(icon: "arrow.left", size: 46) { dismiss() }
                HStack(spacing: 12) {
                    AvatarView(url: chat.s("avatar"), initials: chat.s("initials"), color: chat.s("color"), size: 44)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(chat.s("title")).font(.system(size: 18, weight: .bold)).foregroundColor(Pal.onSurface).lineLimit(1)
                        Text(subtitle).font(.system(size: 13)).foregroundColor(Pal.onVariant).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 8).padding(.vertical, 5).background(Pal.surface).clipShape(Capsule())
                RoundIconButton(icon: "ellipsis", size: 46) { }
            }.padding(.horizontal, 10).padding(.vertical, 6)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(msgs) { m in Bubble(m: m.j, mine: m.j.s("from") == meId).id(m.id) }
                    }.padding(.horizontal, 10).padding(.vertical, 8)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: msgs.count) { _ in
                    if let l = msgs.last { withAnimation { proxy.scrollTo(l.id, anchor: .bottom) } }
                }
                .onAppear { if let l = msgs.last { proxy.scrollTo(l.id, anchor: .bottom) } }
            }

            HStack(alignment: .bottom, spacing: 8) {
                PhotosPicker(selection: $pick, matching: .any(of: [.images, .videos])) {
                    Image(systemName: "paperclip").font(.system(size: 21, weight: .semibold)).foregroundColor(Pal.onPrimaryContainer)
                        .frame(width: 52, height: 52).background(Pal.primaryContainer).clipShape(Circle())
                }
                HStack(alignment: .bottom, spacing: 8) {
                    Image(systemName: "face.smiling.inverse").font(.system(size: 24)).foregroundColor(Pal.onSurface).padding(.bottom, 14)
                    TextField("Сообщение", text: $text, axis: .vertical).lineLimit(1...5).focused($focus)
                        .font(.system(size: 18)).padding(.vertical, 14)
                    if canSend {
                        Button(action: send) {
                            Image(systemName: "arrow.up.circle.fill").font(.system(size: 36)).foregroundColor(Pal.primary)
                        }.padding(.bottom, 8).disabled(sending)
                    } else {
                        Image(systemName: "mic.fill").font(.system(size: 22)).foregroundColor(Pal.onSurface).padding(.bottom, 15)
                    }
                }
                .padding(.horizontal, 14).background(Pal.containerHigh).clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            }.padding(.horizontal, 10).padding(.vertical, 8)
        }
        .background(Pal.pageBg.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .onChange(of: pick) { it in
            guard let it = it else { return }
            Task {
                sending = true
                if let d = try? await it.loadTransferable(type: Data.self) {
                    let ext = it.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg"
                    if let att = try? await API.uploadAtt(name: "photo.\(ext)", data: d) {
                        _ = try? await API.post("/api/chats/\(id)/messages", ["text": "", "attachment": att])
                        await st.refresh()
                    }
                }
                pick = nil; sending = false
            }
        }
    }

    private func send() {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        text = ""; sending = true
        Task {
            do { _ = try await API.post("/api/chats/\(id)/messages", ["text": t]); await st.refresh() }
            catch { text = t }
            sending = false
        }
    }
}

struct Bubble: View {
    let m: J
    let mine: Bool
    var body: some View {
        HStack {
            if mine { Spacer(minLength: 56) }
            VStack(alignment: .leading, spacing: 4) {
                if let a = m["attachment"] as? J {
                    let u = a.s("url")
                    if a.s("type").hasPrefix("image") || u.range(of: "\\.(png|jpe?g|webp|gif)$", options: .regularExpression) != nil {
                        AsyncImage(url: API.url(u)) { i in i.resizable().scaledToFit() } placeholder: { ProgressView().frame(height: 120) }
                            .frame(maxWidth: 250).clipShape(RoundedRectangle(cornerRadius: 14))
                    } else {
                        Label(a.s("name").isEmpty ? "Вложение" : a.s("name"), systemImage: "paperclip").font(.system(size: 16))
                    }
                }
                if !m.s("text").isEmpty { Text(m.s("text")).font(.system(size: 18)) }
                HStack(spacing: 4) {
                    Spacer(minLength: 0)
                    Text(clock(m.s("createdAt"))).font(.system(size: 12))
                    if mine { Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)) }
                }.opacity(0.75)
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(
                Group {
                    if mine { LinearGradient(colors: [Pal.primary, Pal.primaryDeep], startPoint: .topLeading, endPoint: .bottomTrailing) }
                    else { Pal.surface }
                }
            )
            .foregroundColor(mine ? Pal.onPrimary : Pal.onSurface)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            if !mine { Spacer(minLength: 56) }
        }
    }
}

// MARK: - friends and calls

struct FriendsView: View {
    @EnvironmentObject var st: Store
    var body: some View {
        VStack(spacing: 0) {
            TabTitle(title: "Друзья") { EmptyView() }
            if st.contacts.isEmpty {
                Spacer()
                Text("Пока никого").font(.system(size: 20, weight: .semibold)).foregroundColor(Pal.onSurface)
                Text("Люди из ваших чатов появятся здесь").foregroundColor(Pal.onVariant).padding(.top, 4)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(st.contacts.map(Box.init)) { u in
                            HStack(spacing: 14) {
                                AvatarView(url: u.j.s("avatar"), initials: initialsOf(u.j.s("name")), color: u.j.s("color"), size: 52)
                                VStack(alignment: .leading) {
                                    Text(u.j.s("name")).font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onSurface)
                                    if !u.j.s("username").isEmpty { Text("@" + u.j.s("username")).font(.system(size: 14)).foregroundColor(Pal.onVariant) }
                                }
                                Spacer()
                            }.padding(.horizontal, 16).padding(.vertical, 8)
                        }
                    }
                }
            }
        }.background(Pal.surface)
    }
}

struct CallsView: View {
    @State private var calls: [J] = []
    @State private var loaded = false
    var body: some View {
        VStack(spacing: 0) {
            TabTitle(title: "Звонки") { EmptyView() }
            if loaded && calls.isEmpty {
                Spacer()
                Text("Звонков пока нет").font(.system(size: 20, weight: .semibold)).foregroundColor(Pal.onSurface)
                Text("История звонков появится здесь").foregroundColor(Pal.onVariant).padding(.top, 4)
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(calls.map(Box.init)) { c in
                            HStack(spacing: 14) {
                                Image(systemName: c.j.b("video") ? "video.fill" : "phone.fill").foregroundColor(Pal.onPrimaryContainer)
                                    .frame(width: 48, height: 48).background(Pal.primaryContainer).clipShape(Circle())
                                VStack(alignment: .leading) {
                                    Text(c.j.s("title").isEmpty ? (c.j.o("peer")?.s("name") ?? "Звонок") : c.j.s("title")).font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onSurface)
                                    Text(ago(c.j.s("createdAt"))).font(.system(size: 14)).foregroundColor(Pal.onVariant)
                                }
                                Spacer()
                            }.padding(.horizontal, 16).padding(.vertical, 8)
                        }
                    }
                }
            }
        }
        .background(Pal.surface)
        .task { if let d = try? await API.get("/api/calls/mine") { calls = d.a("calls"); loaded = true } else { loaded = true } }
    }
}
