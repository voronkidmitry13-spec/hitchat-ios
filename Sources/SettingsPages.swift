import SwiftUI

private let settingTitles: [String: String] = [
    "compact": "Компактный режим", "enterSend": "Отправка по Enter", "fontSize": "Размер текста",
    "lastSeen": "Время захода", "calls": "Кто может звонить", "messages": "Кто может писать", "readReceipts": "Отчёты о прочтении",
    "avatar": "Фото профиля", "banner": "Баннер профиля", "about": "О себе", "gifts": "Подарки", "music": "Музыка в профиле",
    "enabled": "Уведомления", "sound": "Звук", "preview": "Текст сообщения в уведомлении",
    "autoDownload": "Автозагрузка медиа", "dataSaver": "Экономия трафика", "keepMedia": "Хранить медиа (дней)"
]
private let audienceTitles: [String: String] = ["everyone": "Все", "contacts": "Контакты", "nobody": "Никто"]

/// Every setting of one section of /api/settings as a switch, stepper or picker.
struct SettingsSectionPage: View {
    let section: String
    let title: String
    @State private var data: J = [:]
    @State private var loaded = false
    @State private var err = ""

    private var keys: [String] { (data.o(section)?.keys.sorted() ?? []).filter { k in
        let v = data.o(section)?[k]; return v is Bool || v is String || v is Int || v is Double
    } }

    var body: some View {
        SubPage(title: title) {
            if !loaded { ProgressView().padding(40) }
            SectionCard {
                ForEach(keys, id: \.self) { k in row(k) }
            }
            if !err.isEmpty { Text(err).foregroundColor(Pal.error).font(.footnote) }
        }.task { await load() }
    }

    @ViewBuilder private func row(_ k: String) -> some View {
        let v = data.o(section)?[k]
        let t = settingTitles[k] ?? k
        if let b = v as? Bool {
            Toggle(t, isOn: Binding(get: { b }, set: { save(k, $0) })).font(.system(size: 17)).padding(.horizontal, 18).padding(.vertical, 8)
        } else if let s = v as? String {
            HStack {
                Text(t).font(.system(size: 17)).foregroundColor(Pal.onSurface)
                Spacer()
                Picker("", selection: Binding(get: { s }, set: { save(k, $0) })) {
                    ForEach(["everyone", "contacts", "nobody"], id: \.self) { o in Text(audienceTitles[o] ?? o).tag(o) }
                }.pickerStyle(.menu)
            }.padding(.horizontal, 18).padding(.vertical, 4)
        } else if let n = (v as? Int) ?? (v as? Double).map({ Int($0) }), k != "dndUntil" {
            Stepper("\(t): \(n)", value: Binding(get: { n }, set: { save(k, $0) }), in: k == "fontSize" ? 12...22 : 1...365).font(.system(size: 17)).padding(.horizontal, 18).padding(.vertical, 8)
        }
    }

    private func load() async {
        if Store.demo { loaded = true; return }
        if let d = try? await API.get("/api/settings") { data = d.o("settings") ?? d }
        loaded = true
    }

    private func save(_ k: String, _ v: Any) {
        var sec = data.o(section) ?? [:]; sec[k] = v; data[section] = sec
        Task {
            do { _ = try await API.patch("/api/settings", [section: [k: v]]) } catch { err = error.localizedDescription; await load() }
        }
    }
}

struct DevicesPage: View {
    @State private var devices: [J] = []
    @State private var loaded = false
    var body: some View {
        SubPage(title: "Устройства и сеансы") {
            SectionCard {
                if loaded && devices.isEmpty { Text("Нет данных").foregroundColor(Pal.onVariant).padding(18) }
                ForEach(devices.map(Box.init)) { d in
                    HStack(spacing: 14) {
                        Image(systemName: "iphone").font(.system(size: 22)).foregroundColor(Pal.onPrimaryContainer).frame(width: 46, height: 46).background(Pal.primaryContainer).clipShape(Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(d.j.s("device").isEmpty ? "Устройство" : d.j.s("device")).font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onSurface)
                            Text(d.j.b("current") ? "Это устройство" : "Был(а) " + ago(d.j.s("lastSeen"))).font(.system(size: 13)).foregroundColor(Pal.onVariant)
                        }
                        Spacer()
                        if !d.j.b("current") { Button("Завершить") { end(d.id) }.font(.system(size: 14, weight: .semibold)).foregroundColor(Pal.error) }
                    }.padding(.horizontal, 16).padding(.vertical, 10)
                }
            }
        }.task { await load() }
    }
    private func load() async { if let d = try? await API.get("/api/devices") { devices = d.a("devices") }; loaded = true }
    private func end(_ id: String) { Task { _ = try? await API.delete("/api/devices/\(id)"); await load() } }
}

struct AccountsPage: View {
    @EnvironmentObject var st: Store
    @State private var accounts: [J] = []
    @State private var loaded = false
    @State private var confirm = false
    @State private var word = ""
    @State private var err = ""
    var body: some View {
        SubPage(title: "Аккаунты") {
            SectionLabel("Сохранённые аккаунты")
            SectionCard {
                if loaded && accounts.isEmpty { Text("Других аккаунтов нет").foregroundColor(Pal.onVariant).padding(18) }
                ForEach(accounts.map(Box.init)) { a in
                    HStack(spacing: 14) {
                        AvatarView(url: a.j.s("avatar"), initials: initialsOf(a.j.s("name")), color: a.j.s("color"), size: 46)
                        VStack(alignment: .leading) { Text(a.j.s("name")).font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onSurface); Text(a.j.s("email")).font(.system(size: 13)).foregroundColor(Pal.onVariant) }
                        Spacer()
                        if !a.j.b("current") { Button("Войти") { switchTo(a.id) }.font(.system(size: 15, weight: .semibold)) }
                    }.padding(.horizontal, 16).padding(.vertical, 10)
                }
            }
            SectionLabel("Опасная зона")
            SectionCard {
                Button(role: .destructive) { confirm = true } label: { HStack { Label("Удалить аккаунт", systemImage: "trash"); Spacer() }.padding(18) }
            }
            if !err.isEmpty { Text(err).foregroundColor(Pal.error).font(.footnote) }
        }
        .task { if let d = try? await API.get("/api/accounts") { accounts = d.a("accounts") }; loaded = true }
        .alert("Удалить аккаунт?", isPresented: $confirm) {
            TextField("Введите УДАЛИТЬ", text: $word)
            Button("Удалить", role: .destructive) {
                Task { do { _ = try await API.post("/api/account/delete", ["confirm": word]); await st.logout() } catch { err = error.localizedDescription } }
            }
            Button("Отмена", role: .cancel) {}
        } message: { Text("Все ваши данные будут удалены без возможности восстановления.") }
    }
    private func switchTo(_ id: String) {
        Task { _ = try? await API.post("/api/accounts/switch", ["id": id]); await st.refresh() }
    }
}
