import SwiftUI

// MARK: - privacy (what others see in the profile and who can reach you), like Android's ProfilePrivacy

struct PrivacyPage: View {
    @EnvironmentObject var st: Store
    @State private var data: J = [:]
    @State private var loaded = false
    @State private var err = ""
    @State private var exField: PField? = nil

    struct PField: Identifiable { let key: String; let title: String; var contactsOnly = false; var id: String { key } }
    private let show = [PField(key: "avatar", title: "Фото профиля"), PField(key: "banner", title: "Баннер профиля"), PField(key: "about", title: "О себе"),
                        PField(key: "lastSeen", title: "В сети и «был(а) в сети»"), PField(key: "gifts", title: "Подарки"), PField(key: "music", title: "Музыка в профиле")]
    private let reach = [PField(key: "calls", title: "Кто может мне звонить"), PField(key: "messages", title: "Кто может мне писать", contactsOnly: true)]

    private var priv: J { data.o("privacy") ?? [:] }
    private func ex(_ f: String, _ k: String) -> [String] { ((priv.o("exceptions")?.o(f))?[k] as? [String]) ?? [] }

    var body: some View {
        SubPage(title: "Конфиденциальность") {
            if !loaded { ProgressView().padding(30) }
            SectionLabel("Что видят в профиле")
            ForEach(show) { f in block(f) }
            SectionLabel("Связь")
            ForEach(reach) { f in block(f) }
            SectionCard {
                Toggle(isOn: Binding(get: { (priv["readReceipts"] as? Bool) ?? true }, set: { save("readReceipts", $0) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Отчёты о прочтении").font(.system(size: 17)).foregroundColor(Pal.onSurface)
                        Text("Собеседники видят, что вы прочитали сообщение").font(.system(size: 13)).foregroundColor(Pal.onVariant)
                    }
                }.padding(.horizontal, 18).padding(.vertical, 10)
            }
            if !err.isEmpty { Text(err).foregroundColor(Pal.error).font(.footnote) }
        }
        .task { await load() }
        .fullScreenCover(item: $exField, onDismiss: { Task { await load() } }) { f in
            ExceptionsPage(field: f.key, title: f.title, allow: ex(f.key, "allow"), deny: ex(f.key, "deny"), all: priv.o("exceptions") ?? [:])
        }
    }

    private func block(_ f: PField) -> some View {
        let cur = (priv[f.key] as? String) ?? "everyone"
        let a = ex(f.key, "allow").count, d = ex(f.key, "deny").count
        let opts = f.contactsOnly ? [("everyone", "Все"), ("contacts", "Друзья")] : [("everyone", "Все"), ("contacts", "Друзья"), ("nobody", "Никто")]
        return SectionCard {
            VStack(alignment: .leading, spacing: 10) {
                Text(f.title).font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.onSurface)
                HStack(spacing: 6) {
                    ForEach(opts, id: \.0) { o in
                        Button { save(f.key, o.0) } label: {
                            Text(o.1).font(.system(size: 14, weight: .semibold)).foregroundColor(cur == o.0 ? Pal.onPrimary : Pal.onVariant)
                                .frame(maxWidth: .infinity).frame(height: 38).background(cur == o.0 ? Pal.primary : Pal.container).clipShape(Capsule())
                        }.buttonStyle(.plain)
                    }
                }
            }.padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 8)
            Button { exField = f } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Исключения").font(.system(size: 14, weight: .semibold)).foregroundColor(Pal.onSurface)
                        Text(a == 0 && d == 0 ? "Выбрать, кому показывать и кому нет" : "Всегда видят: \(a) · Никогда не видят: \(d)").font(.system(size: 12)).foregroundColor(Pal.onVariant)
                    }
                    Spacer()
                    Text("Настроить").font(.system(size: 14, weight: .semibold)).foregroundColor(Pal.primary)
                }.padding(.horizontal, 18).padding(.vertical, 10).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
    }

    private func load() async {
        if Store.demo { loaded = true; return }
        if let d = try? await API.get("/api/settings") { data = d.o("settings") ?? d }
        loaded = true
    }

    private func save(_ k: String, _ v: Any) {
        var p = priv; p[k] = v; data["privacy"] = p
        Task { do { _ = try await API.patch("/api/settings", ["privacy": [k: v]]) } catch { err = error.localizedDescription; await load() } }
    }
}

struct ExceptionsPage: View {
    @EnvironmentObject var st: Store
    @Environment(\.dismiss) private var dismiss
    let field: String
    let title: String
    let all: J
    @State private var allow: Set<String>
    @State private var deny: Set<String>
    @State private var tab = 0

    init(field: String, title: String, allow: [String], deny: [String], all: J) {
        self.field = field; self.title = title; self.all = all
        _allow = State(initialValue: Set(allow)); _deny = State(initialValue: Set(deny))
    }

    private var people: [J] { st.contacts }

    var body: some View {
        AppPage(title: "Исключения", action: "Готово", onAction: { save() }) {
            Text(title).font(.system(size: 14)).foregroundColor(Pal.onVariant)
            HStack(spacing: 6) {
                tabBtn(0, "Всегда видят (\(allow.count))"); tabBtn(1, "Никогда не видят (\(deny.count))")
            }.padding(.horizontal, 16)
            Text(tab == 0 ? "Эти люди увидят это, даже если для остальных закрыто." : "Эти люди не увидят это, даже если для остальных открыто.").font(.system(size: 13)).foregroundColor(Pal.onVariant).padding(.horizontal, 20)
            SectionCard {
                if people.isEmpty { Text("Список контактов пуст").foregroundColor(Pal.onVariant).padding(18) }
                ForEach(Array(people.enumerated()), id: \.offset) { _, u in
                    let id = u.s("id"), on = (tab == 0 ? allow : deny).contains(id), other = (tab == 0 ? deny : allow).contains(id)
                    Button { toggle(id) } label: {
                        HStack(spacing: 12) {
                            AvatarView(url: u.s("avatar"), initials: initialsOf(u.s("name")), color: u.s("color"), size: 42)
                            Text(u.s("name")).font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.onSurface).lineLimit(1)
                            Spacer()
                            if other { Text(tab == 0 ? "в «не видят»" : "в «видят»").font(.system(size: 12)).foregroundColor(Pal.onVariant) }
                            Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 22)).foregroundColor(on ? Pal.primary : Pal.onVariant)
                        }.padding(.horizontal, 16).padding(.vertical, 8).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }
    }

    private func tabBtn(_ i: Int, _ t: String) -> some View {
        Button { tab = i } label: {
            Text(t).font(.system(size: 13, weight: .semibold)).foregroundColor(tab == i ? Pal.onPrimary : Pal.onVariant).lineLimit(1)
                .frame(maxWidth: .infinity).frame(height: 40).background(tab == i ? Pal.primary : Pal.container).clipShape(Capsule())
        }.buttonStyle(.plain)
    }

    private func toggle(_ id: String) {
        if tab == 0 { if allow.contains(id) { allow.remove(id) } else { allow.insert(id); deny.remove(id) } }
        else { if deny.contains(id) { deny.remove(id) } else { deny.insert(id); allow.remove(id) } }
    }

    private func save() {
        var ex = all
        ex[field] = ["allow": Array(allow).sorted(), "deny": Array(deny.subtracting(allow)).sorted()] as J
        Task { _ = try? await API.patch("/api/settings", ["privacy": ["exceptions": ex]]); dismiss() }
    }
}

// MARK: - admin panel (only for role == admin)

private let adminFeatures: [(String, String)] = [("calls", "Звонки"), ("wallet", "Weelet и маркет"), ("bots", "Пользовательские боты"), ("qrLogin", "QR-вход"),
                                                 ("uploads", "Загрузка файлов"), ("voice", "Голосовые сообщения"), ("registrations", "Новые регистрации")]
private let adminLogTitles: [String: String] = ["update-user": "Изменён пользователь", "delete-user": "Удалён пользователь", "update-bot": "Изменён бот",
                                                "delete-bot": "Удалён бот", "update-system-bot": "Изменён системный бот", "delete-chat": "Удалён чат", "features": "Изменены функции"]

struct AdminPage: View {
    @EnvironmentObject var st: Store
    @State private var tab = 0
    private let tabs = ["Обзор", "Люди", "Боты", "Чаты", "Журнал"]
    var body: some View {
        SubPage(title: "Админ-панель") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(tabs.enumerated()), id: \.offset) { i, t in
                        Button { tab = i } label: {
                            Text(t).font(.system(size: 14, weight: .semibold)).foregroundColor(tab == i ? Pal.onPrimaryContainer : Pal.onVariant)
                                .padding(.horizontal, 16).frame(height: 38).background(tab == i ? Pal.primaryContainer : Pal.container).clipShape(Capsule())
                        }.buttonStyle(.plain)
                    }
                }.padding(.horizontal, 16)
            }
            if st.me.s("role") != "admin" { Text("Нет доступа").foregroundColor(Pal.onVariant).padding(30) }
            else {
                switch tab {
                case 0: AdminOverview(log: false)
                case 1: AdminUsers()
                case 2: AdminBots()
                case 3: AdminChats()
                default: AdminOverview(log: true)
                }
            }
        }
    }
}

struct AdminOverview: View {
    let log: Bool
    @State private var d: J = [:]
    @State private var err = ""
    var body: some View {
        VStack(spacing: 10) {
            if !err.isEmpty { Text(err).foregroundColor(Pal.error).font(.footnote) }
            if log {
                let items = d.a("log")
                SectionCard {
                    if items.isEmpty { Text("Журнал пуст").foregroundColor(Pal.onVariant).padding(18) }
                    ForEach(Array(items.enumerated()), id: \.offset) { _, o in
                        let act = o.s("action")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(act.hasPrefix("grant:") ? "Выдано/списано" + String(act.dropFirst(6)) : (adminLogTitles[act] ?? act)).font(.system(size: 15, weight: .semibold)).foregroundColor(Pal.onSurface)
                            Text([o.s("admin"), o.s("targetName").isEmpty ? "система" : o.s("targetName"), ago(o.s("createdAt"))].filter { !$0.isEmpty }.joined(separator: " · ")).font(.system(size: 12)).foregroundColor(Pal.onVariant)
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 8)
                    }
                }
            } else {
                let s = d.o("stats") ?? [:]
                let items: [(String, String)] = [("Пользователи", "users"), ("Онлайн", "online"), ("Боты", "bots"), ("Чаты", "chats"), ("Сообщения", "messages"), ("Истории", "stories"),
                                                 ("Наборы стикеров", "packs"), ("Коллекции подарков", "collections"), ("Выпущено подарков", "giftsMinted")]
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(items, id: \.1) { t, k in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(s.i(k))").font(.system(size: 24, weight: .bold)).foregroundColor(Pal.onSurface)
                            Text(t).font(.system(size: 13)).foregroundColor(Pal.onVariant)
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(14).background(Pal.container).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                }.padding(.horizontal, 16)
                Text("ISK у пользователей: \(Int(s.d("iskTotal")))").font(.system(size: 14)).foregroundColor(Pal.onVariant)
                SectionLabel("Функции приложения")
                let f = d.o("features") ?? [:]
                SectionCard {
                    ForEach(adminFeatures, id: \.0) { k, t in
                        Toggle(t, isOn: Binding(get: { (f[k] as? Bool) ?? true }, set: { v in setFeature(k, v) })).font(.system(size: 17)).padding(.horizontal, 18).padding(.vertical, 8)
                    }
                }
            }
        }.task { await load() }
    }
    private func load() async { do { d = try await API.get("/api/admin") } catch { err = error.localizedDescription } }
    private func setFeature(_ k: String, _ v: Bool) {
        var f = d.o("features") ?? [:]; f[k] = v; d["features"] = f
        Task { do { _ = try await API.patch("/api/admin/features", [k: v]) } catch { err = error.localizedDescription; await load() } }
    }
}

struct AdminUsers: View {
    @State private var q = ""
    @State private var users: [J] = []
    @State private var filter = "all"
    @State private var sel: J? = nil
    @State private var err = ""
    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundColor(Pal.onVariant)
                TextField("Имя, почта или username", text: $q).textInputAutocapitalization(.never).autocorrectionDisabled()
            }.padding(.horizontal, 16).frame(height: 48).glass(Capsule()).padding(.horizontal, 16)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach([("all", "Все"), ("admin", "Админы"), ("suspended", "Заблокированные"), ("verified", "С галочкой")], id: \.0) { k, t in
                        Button { filter = k } label: {
                            Text(t).font(.system(size: 13, weight: .semibold)).foregroundColor(filter == k ? Pal.onPrimaryContainer : Pal.onVariant).padding(.horizontal, 12).frame(height: 34)
                                .background(filter == k ? Pal.primaryContainer : Pal.container).clipShape(Capsule())
                        }.buttonStyle(.plain)
                    }
                }.padding(.horizontal, 16)
            }
            if !err.isEmpty { Text(err).foregroundColor(Pal.error).font(.footnote) }
            let shown = users.filter { u in
                switch filter { case "admin": return u.s("role") == "admin"; case "suspended": return u.b("suspended"); case "verified": return u.b("verified"); default: return true }
            }
            Text("Пользователи: \(shown.count)").font(.system(size: 13)).foregroundColor(Pal.onVariant)
            SectionCard {
                ForEach(Array(shown.prefix(80).enumerated()), id: \.offset) { _, u in
                    Button { sel = u } label: {
                        HStack(spacing: 12) {
                            AvatarView(url: u.s("avatar"), initials: initialsOf(u.s("name")), color: u.s("color"), size: 42)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(u.s("name")).font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.onSurface).lineLimit(1)
                                Text([u.s("email"), u.s("role") == "admin" ? "админ" : "", u.b("suspended") ? "заблокирован" : "", u.b("verified") ? "галочка" : ""].filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.system(size: 12)).foregroundColor(Pal.onVariant).lineLimit(1)
                            }
                            Spacer()
                            Text("\(Int(u.d("isk"))) ISK").font(.system(size: 12)).foregroundColor(Pal.onVariant)
                        }.padding(.horizontal, 16).padding(.vertical, 8).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }
        .task(id: q) {
            try? await Task.sleep(nanoseconds: 250_000_000)
            do { users = try await API.get("/api/admin/users?q=" + API.enc(q.trimmingCharacters(in: .whitespaces))).a("users") } catch { err = error.localizedDescription }
        }
        .fullScreenCover(item: Binding(get: { sel.map { Box(j: $0) } }, set: { if $0 == nil { sel = nil } }), onDismiss: { Task { users = (try? await API.get("/api/admin/users?q=" + API.enc(q)).a("users")) ?? users } }) { b in AdminUserPage(user: b.j) }
    }
}

struct AdminUserPage: View {
    @Environment(\.dismiss) private var dismiss
    @State var user: J
    @State private var isk = ""
    @State private var badge = ""
    @State private var note = ""
    @State private var confirmDel = false
    @State private var confirmReset = false

    var body: some View {
        AppPage(title: user.s("name")) {
            SectionCard {
                Toggle("Галочка (верифицирован)", isOn: Binding(get: { user.b("verified") }, set: { v in patch(["verified": v]) })).padding(.horizontal, 18).padding(.vertical, 8)
                Toggle("Заблокирован", isOn: Binding(get: { user.b("suspended") }, set: { v in patch(["suspended": v]) })).padding(.horizontal, 18).padding(.vertical, 8)
                Toggle("Администратор", isOn: Binding(get: { user.s("role") == "admin" }, set: { v in patch(["role": v ? "admin" : "user"]) })).padding(.horizontal, 18).padding(.vertical, 8)
            }
            SectionLabel("Значок")
            SectionCard {
                HStack {
                    TextField("Текст значка", text: $badge).textInputAutocapitalization(.never)
                    Button("Сохранить") { patch(["badge": badge]) }.font(.system(size: 15, weight: .semibold))
                }.padding(.horizontal, 18).padding(.vertical, 12)
            }
            SectionLabel("Баланс · \(Int(user.d("isk"))) ISK")
            SectionCard {
                HStack {
                    TextField("Сумма, можно с минусом", text: $isk).keyboardType(.numbersAndPunctuation)
                    Button("Выдать") { if let n = Double(isk.replacingOccurrences(of: ",", with: ".")) { grant(["isk": n]) } }.font(.system(size: 15, weight: .semibold))
                }.padding(.horizontal, 18).padding(.vertical, 12)
                Button(role: .destructive) { confirmReset = true } label: { HStack { Text("Обнулить кошелёк"); Spacer() }.padding(.horizontal, 18).padding(.vertical, 12) }
            }
            SectionCard {
                Button(role: .destructive) { confirmDel = true } label: { HStack { Label("Удалить пользователя", systemImage: "trash"); Spacer() }.padding(18) }
            }
            if !note.isEmpty { Text(note).font(.footnote).foregroundColor(Pal.primary) }
        }
        .onAppear { badge = user.s("badge") }
        .alert("Удалить пользователя?", isPresented: $confirmDel) {
            Button("Удалить", role: .destructive) { Task { do { _ = try await API.delete("/api/admin/users/\(user.s("id"))"); dismiss() } catch { note = error.localizedDescription } } }
            Button("Отмена", role: .cancel) {}
        } message: { Text("Аккаунт «\(user.s("name"))» и его данные будут удалены. Это нельзя отменить.") }
        .alert("Обнулить кошелёк?", isPresented: $confirmReset) {
            Button("Обнулить", role: .destructive) { grant(["reset": true]) }
            Button("Отмена", role: .cancel) {}
        }
    }

    private func patch(_ b: J) {
        for (k, v) in b { user[k] = v }
        Task { do { _ = try await API.patch("/api/admin/users/\(user.s("id"))", b); note = "Сохранено" } catch { note = error.localizedDescription } }
    }
    private func grant(_ b: J) {
        Task {
            do {
                let r = try await API.post("/api/admin/users/\(user.s("id"))/grant", b)
                if let u = r.o("user") { user = u } else if let n = b["isk"] as? Double { user["isk"] = user.d("isk") + n } else { user["isk"] = 0 }
                note = "Готово"; isk = ""
            } catch { note = error.localizedDescription }
        }
    }
}

struct AdminBots: View {
    @State private var bots: [J] = []
    @State private var loaded = false
    @State private var del: J? = nil
    @State private var err = ""
    var body: some View {
        VStack(spacing: 10) {
            if !err.isEmpty { Text(err).foregroundColor(Pal.error).font(.footnote) }
            SectionCard {
                if loaded && bots.isEmpty { Text("Пользовательских ботов пока нет").foregroundColor(Pal.onVariant).padding(18) }
                ForEach(Array(bots.enumerated()), id: \.offset) { _, b in
                    let on = b.b("enabled")
                    VStack(alignment: .leading, spacing: 6) {
                        Text(b.s("name")).font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.onSurface)
                        Text("@\(b.s("username")) · владелец \(b.s("owner")) · " + (on ? "работает" : "выключен")).font(.system(size: 12)).foregroundColor(Pal.onVariant)
                        HStack(spacing: 10) {
                            Button(on ? "Выключить" : "Включить") { Task { _ = try? await API.patch("/api/admin/bots/\(b.s("id"))", ["enabled": !on]); await load() } }.font(.system(size: 14, weight: .semibold))
                            Button("Удалить") { del = b }.font(.system(size: 14, weight: .semibold)).foregroundColor(Pal.error)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 10)
                }
            }
        }
        .task { await load() }
        .alert("Удалить бота?", isPresented: Binding(get: { del != nil }, set: { if !$0 { del = nil } })) {
            Button("Удалить", role: .destructive) { if let b = del { Task { _ = try? await API.delete("/api/admin/bots/\(b.s("id"))"); await load() } } }
            Button("Отмена", role: .cancel) {}
        } message: { Text("Бот и его чаты будут удалены.") }
    }
    private func load() async { do { bots = try await API.get("/api/admin/bots").a("bots") } catch { err = error.localizedDescription }; loaded = true }
}

struct AdminChats: View {
    @State private var chats: [J] = []
    @State private var q = ""
    @State private var kind = "all"
    @State private var del: J? = nil
    @State private var err = ""
    private let ty = ["private": "личный", "group": "группа", "channel": "канал"]
    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundColor(Pal.onVariant)
                TextField("Название или участники", text: $q).textInputAutocapitalization(.never).autocorrectionDisabled()
            }.padding(.horizontal, 16).frame(height: 48).glass(Capsule()).padding(.horizontal, 16)
            HStack(spacing: 8) {
                ForEach([("all", "Все"), ("channel", "Каналы"), ("group", "Группы")], id: \.0) { k, t in
                    Button { kind = k } label: {
                        Text(t).font(.system(size: 13, weight: .semibold)).foregroundColor(kind == k ? Pal.onPrimaryContainer : Pal.onVariant).padding(.horizontal, 12).frame(height: 34)
                            .background(kind == k ? Pal.primaryContainer : Pal.container).clipShape(Capsule())
                    }.buttonStyle(.plain)
                }
                Spacer()
            }.padding(.horizontal, 16)
            if !err.isEmpty { Text(err).foregroundColor(Pal.error).font(.footnote) }
            let shown = chats.filter { c in (kind == "all" || c.s("type") == kind) && (q.isEmpty || c.s("title").localizedCaseInsensitiveContains(q) || c.s("owner").localizedCaseInsensitiveContains(q)) }
            SectionCard {
                if shown.isEmpty { Text("Чатов нет").foregroundColor(Pal.onVariant).padding(18) }
                ForEach(Array(shown.prefix(150).enumerated()), id: \.offset) { _, x in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(x.s("title")).font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.onSurface).lineLimit(1)
                            Text((ty[x.s("type")] ?? x.s("type")) + " · участников \(x.i("members")) · сообщений \(x.i("messages"))" + (x.s("owner").isEmpty ? "" : " · " + x.s("owner"))).font(.system(size: 12)).foregroundColor(Pal.onVariant).lineLimit(1)
                        }
                        Spacer()
                        Button("Удалить") { del = x }.font(.system(size: 14, weight: .semibold)).foregroundColor(Pal.error)
                    }.padding(.horizontal, 16).padding(.vertical, 8)
                }
            }
        }
        .task { await load() }
        .alert("Удалить чат?", isPresented: Binding(get: { del != nil }, set: { if !$0 { del = nil } })) {
            Button("Удалить", role: .destructive) { if let x = del { Task { _ = try? await API.delete("/api/admin/chats/\(x.s("id"))"); await load() } } }
            Button("Отмена", role: .cancel) {}
        } message: { Text("Чат и все сообщения исчезнут у всех участников. Это нельзя отменить.") }
    }
    private func load() async { do { chats = try await API.get("/api/admin/chats").a("chats") } catch { err = error.localizedDescription } }
}

// MARK: - import a sticker pack from Telegram

struct TgImportPage: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var st: Store
    var onDone: () -> Void = {}
    @State private var link = ""
    @State private var token = ""
    @State private var enabled: Bool? = nil
    @State private var busy = false
    @State private var msg = ""
    @State private var ok = false

    var body: some View {
        AppPage(title: "Перенос из Telegram") {
            Text("Вставьте ссылку на набор стикеров или эмодзи из Telegram: t.me/addstickers/… или t.me/addemoji/…").font(.system(size: 14)).foregroundColor(Pal.onVariant).padding(.horizontal, 20)
            SectionCard {
                TextField("https://t.me/addstickers/…", text: $link).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                    .padding(.horizontal, 18).frame(height: 54)
            }
            if enabled == false {
                SectionLabel("Токен бота Telegram")
                SectionCard {
                    SecureField("Токен от @BotFather", text: $token).textInputAutocapitalization(.never).autocorrectionDisabled().padding(.horizontal, 18).frame(height: 54)
                }
                Text("Для переноса серверу нужен бот Telegram. Создайте его в @BotFather и вставьте токен — это делается один раз.").font(.footnote).foregroundColor(Pal.onVariant).padding(.horizontal, 24)
            }
            Button { run() } label: {
                Text(busy ? "Переносим…" : "Перенести").font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onPrimary).frame(maxWidth: .infinity).frame(height: 52)
                    .background(Pal.primary.opacity(link.contains("t.me/") && !busy ? 1 : 0.4)).clipShape(Capsule())
            }.disabled(!link.contains("t.me/") || busy).padding(.horizontal, 16)
            if !msg.isEmpty { Text(msg).font(.system(size: 14, weight: .semibold)).foregroundColor(ok ? Pal.primary : Pal.error).padding(.horizontal, 20).multilineTextAlignment(.center) }
        }
        .task {
            if let c = UIPasteboard.general.string, c.contains("t.me/add") { link = c.trimmingCharacters(in: .whitespacesAndNewlines) }
            if let d = try? await API.get("/api/stickers/tg-config") { enabled = d.b("enabled") }
        }
    }

    private func run() {
        busy = true; msg = ""
        Task {
            do {
                if enabled == false {
                    let t = token.trimmingCharacters(in: .whitespaces)
                    if t.isEmpty { throw API.Err(msg: "Вставьте токен бота") }
                    _ = try await API.post("/api/stickers/tg-config", ["token": t]); enabled = true
                }
                let r = try await API.post("/api/stickers/import-tg", ["link": link.trimmingCharacters(in: .whitespacesAndNewlines)])
                ok = true; msg = r.b("existed") ? "Этот набор уже был перенесён" : "Набор «\(r.o("pack")?.s("title") ?? "")» перенесён"
                onDone()
            } catch let e as API.Err where e.status == 503 { enabled = false; ok = false; msg = "Нужен токен бота Telegram" }
            catch { ok = false; msg = error.localizedDescription }
            busy = false
        }
    }
}
