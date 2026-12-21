import SwiftUI

struct ChatsView: View {
    @EnvironmentObject var st: Store
    @State private var q = ""

    private var list: [Box] {
        st.chats.map(Box.init).filter {
            q.isEmpty || $0.j.s("title").localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        NavigationStack {
            List(list) { c in
                NavigationLink(value: c.id) { ChatRow(c: c.j) }
            }
            .listStyle(.plain)
            .searchable(text: $q, prompt: "Поиск")
            .navigationTitle("hitchat")
            .navigationDestination(for: String.self) { id in
                if let c = st.chats.first(where: { $0.s("id") == id }) { ChatView(chat: c) }
            }
            .overlay { if st.chats.isEmpty { ProgressView() } }
            .refreshable { await st.refresh() }
        }
    }
}

struct ChatRow: View {
    let c: J
    var body: some View {
        HStack(spacing: 12) {
            AvatarView(url: c.s("avatar"), initials: c.s("initials"), color: c.s("color"))
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(c.s("title")).font(.headline).lineLimit(1)
                    Spacer()
                    Text(clock(c.o("lastMessage")?.s("createdAt") ?? "")).font(.caption).foregroundColor(.secondary)
                }
                HStack {
                    Text(preview).font(.subheadline).foregroundColor(.secondary).lineLimit(1)
                    Spacer()
                    if c.i("unread") > 0 {
                        Text("\(c.i("unread"))").font(.caption.bold()).foregroundColor(.white)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(c.b("muted") ? Color.gray : Color.brand).clipShape(Capsule())
                    }
                }
            }
        }.padding(.vertical, 4)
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
    let chat: J
    @State private var text = ""
    @State private var sending = false
    @FocusState private var focus: Bool

    private var id: String { chat.s("id") }
    private var msgs: [Box] { (st.messages[id] ?? []).map(Box.init) }
    private var meId: String { st.me.s("id") }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(msgs) { m in Bubble(m: m.j, mine: m.j.s("from") == meId).id(m.id) }
                    }.padding(.horizontal, 12).padding(.vertical, 8)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: msgs.count) { _ in
                    if let l = msgs.last { withAnimation { proxy.scrollTo(l.id, anchor: .bottom) } }
                }
                .onAppear { if let l = msgs.last { proxy.scrollTo(l.id, anchor: .bottom) } }
            }
            HStack(spacing: 10) {
                TextField("Сообщение", text: $text, axis: .vertical)
                    .lineLimit(1...5).focused($focus)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(Color(.secondarySystemBackground)).cornerRadius(20)
                Button(action: send) {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 34)).foregroundColor(text.trimmingCharacters(in: .whitespaces).isEmpty ? .gray : .brand)
                }.disabled(sending || text.trimmingCharacters(in: .whitespaces).isEmpty)
            }.padding(.horizontal, 12).padding(.vertical, 8).background(.bar)
        }
        .navigationTitle(chat.s("title")).navigationBarTitleDisplayMode(.inline)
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
            if mine { Spacer(minLength: 50) }
            VStack(alignment: .leading, spacing: 4) {
                if let a = m["attachment"] as? J {
                    let u = a.s("url")
                    if a.s("type").hasPrefix("image") || u.range(of: "\\.(png|jpe?g|webp|gif)$", options: .regularExpression) != nil {
                        AsyncImage(url: API.url(u)) { i in i.resizable().scaledToFit() } placeholder: { ProgressView() }
                            .frame(maxWidth: 240).cornerRadius(12)
                    } else {
                        Label(a.s("name").isEmpty ? "Вложение" : a.s("name"), systemImage: "paperclip").font(.subheadline)
                    }
                }
                if !m.s("text").isEmpty { Text(m.s("text")) }
                Text(clock(m.s("createdAt"))).font(.caption2).foregroundColor(mine ? .white.opacity(0.7) : .secondary)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(mine ? Color.brand : Color(.secondarySystemBackground))
            .foregroundColor(mine ? .white : .primary)
            .cornerRadius(18)
            if !mine { Spacer(minLength: 50) }
        }
    }
}
