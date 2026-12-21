import SwiftUI
import PhotosUI

enum SPage: Hashable { case profile, wallet, coins, mining, music, appearance, about, notifications, privacy, chats, data, devices, accounts }

struct SettingsView: View {
    @EnvironmentObject var st: Store
    @State private var path: [SPage] = []

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 8) {
                    HStack { Text("Настройки").font(.system(size: 38, weight: .bold)).foregroundColor(Pal.onSurface); Spacer() }
                        .padding(.horizontal, 22).padding(.top, 10).padding(.bottom, 6)

                    Button { path.append(.profile) } label: {
                        HStack(spacing: 16) {
                            AvatarView(url: st.me.s("avatar"), initials: initialsOf(st.me.s("name")), color: st.me.s("color"), size: 84)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(st.me.s("name")).font(.system(size: 24, weight: .bold)).foregroundColor(Pal.onSurface)
                                if !st.me.s("username").isEmpty { Text("@" + st.me.s("username")).font(.system(size: 17)).foregroundColor(Pal.onVariant) }
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundColor(Pal.onVariant)
                        }.padding(18).background(Pal.surface).clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
                    }.buttonStyle(.plain).padding(.horizontal, 14)

                    SectionLabel("Профиль и кошелёк")
                    SectionCard {
                        NavRow(icon: "person.2.fill", color: Color(hex: "2F8CF0"), title: "Профиль и приватность", subtitle: "Имя, фото и данные аккаунта") { path.append(.profile) }
                        NavRow(icon: "diamond.fill", color: Color(hex: "F59A23"), title: "Кошелёк Искры", subtitle: "Баланс ISK и монеты") { path.append(.wallet) }
                        NavRow(icon: "chart.line.uptrend.xyaxis", color: Color(hex: "22B573"), title: "Монеты сообщества", subtitle: "Курсы, графики, покупка и продажа") { path.append(.coins) }
                        NavRow(icon: "hammer.fill", color: Color(hex: "16A9A1"), title: "Майнинг", subtitle: "Тапайте и добывайте монеты сообщества") { path.append(.mining) }
                        NavRow(icon: "music.note", color: Color(hex: "E5457A"), title: "Музыка", subtitle: "Внешний вид плеера") { path.append(.music) }
                    }

                    SectionLabel("Внешний вид и чаты")
                    SectionCard {
                        NavRow(icon: "paintpalette.fill", color: Color(hex: "6D4FE0"), title: "Оформление", subtitle: "Тема и цвет приложения") { path.append(.appearance) }
                        NavRow(icon: "bubble.left.fill", color: Color(hex: "22B573"), title: "Чаты", subtitle: "Отправка по Enter, размер текста") { path.append(.chats) }
                        NavRow(icon: "bell.fill", color: Color(hex: "F58A2B"), title: "Уведомления", subtitle: "Звук и текст сообщений") { path.append(.notifications) }
                        NavRow(icon: "externaldrive.fill", color: Color(hex: "5C6BC0"), title: "Данные и память", subtitle: "Автозагрузка медиа, экономия трафика") { path.append(.data) }
                    }

                    SectionLabel("Приватность и безопасность")
                    SectionCard {
                        NavRow(icon: "lock.fill", color: Color(hex: "2F8CF0"), title: "Приватность", subtitle: "Кто видит вас и пишет вам") { path.append(.privacy) }
                        NavRow(icon: "iphone.and.arrow.forward", color: Color(hex: "16A9A1"), title: "Устройства и сеансы", subtitle: "Завершение чужих сеансов") { path.append(.devices) }
                        NavRow(icon: "person.crop.circle.badge.plus", color: Color(hex: "7E57C2"), title: "Аккаунты", subtitle: "Смена и удаление аккаунта") { path.append(.accounts) }
                    }

                    SectionLabel("О приложении")
                    SectionCard {
                        NavRow(icon: "info.circle.fill", color: Color(hex: "00ACC1"), title: "О приложении", subtitle: "hitchat для iOS · 1.1") { path.append(.about) }
                    }
                    Spacer().frame(height: 110)
                }
            }
            .background(Pal.pageBg)
            .navigationDestination(for: SPage.self) { p in
                switch p {
                case .profile: ProfileSettings()
                case .wallet: WalletPage()
                case .coins: CoinsPage()
                case .notifications: SettingsSectionPage(section: "notifications", title: "Уведомления")
                case .privacy: SettingsSectionPage(section: "privacy", title: "Приватность")
                case .chats: SettingsSectionPage(section: "chats", title: "Чаты")
                case .data: SettingsSectionPage(section: "data", title: "Данные и память")
                case .devices: DevicesPage()
                case .accounts: AccountsPage()
                case .mining: MiningPage()
                case .music: MusicSettingsPage()
                case .appearance: AppearancePage()
                case .about: AboutPage()
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }
}

/// The "profile" tab (your avatar in the bottom bar).
struct ProfilePage: View {
    @EnvironmentObject var st: Store
    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                AvatarView(url: st.me.s("avatar"), initials: initialsOf(st.me.s("name")), color: st.me.s("color"), size: 120).padding(.top, 40)
                Text(st.me.s("name")).font(.system(size: 28, weight: .bold)).foregroundColor(Pal.onSurface)
                if !st.me.s("username").isEmpty { Text("@" + st.me.s("username")).font(.system(size: 17)).foregroundColor(Pal.onVariant) }
                Text(st.me.s("email")).font(.system(size: 15)).foregroundColor(Pal.onVariant)
                Spacer().frame(height: 12)
                SectionCard {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Подарки: \(st.me.i("giftCount"))").foregroundColor(Pal.onSurface)
                        Text("Юзернеймы: \(st.me.i("usernameCount"))").foregroundColor(Pal.onSurface)
                    }.font(.system(size: 17)).padding(18).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }.background(Pal.pageBg)
    }
}

struct SubPage<Content: View>: View {
    let title: String
    @EnvironmentObject var st: Store
    @Environment(\.dismiss) private var dismiss
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) {
            PageHeader(title: title, back: { dismiss() })
            ScrollView { VStack(spacing: 10) { content }.padding(.top, 8).padding(.bottom, 40) }
        }
        .background(Pal.pageBg.ignoresSafeArea()).toolbar(.hidden, for: .navigationBar)
        .onAppear { st.depth += 1 }.onDisappear { st.depth = max(0, st.depth - 1) }
    }
}

struct ProfileSettings: View {
    @EnvironmentObject var st: Store
    @State private var name = ""
    @State private var about = ""
    @State private var username = ""
    @State private var busy = false
    @State private var note = ""
    @State private var avatarPick: PhotosPickerItem? = nil
    @State private var bannerPick: PhotosPickerItem? = nil
    private let colors = ["#6D4FE0", "#C2185B", "#E64A19", "#F9A825", "#2E7D32", "#00838F", "#1565C0", "#6A1B9A"]
    var body: some View {
        SubPage(title: "Профиль") {
            PhotosPicker(selection: $avatarPick, matching: .images) {
                AvatarView(url: st.me.s("avatar"), initials: initialsOf(st.me.s("name")), color: st.me.s("color"), size: 104)
                    .overlay(alignment: .bottomTrailing) { Image(systemName: "camera.fill").font(.system(size: 14)).foregroundColor(.white).padding(8).background(Pal.primary).clipShape(Circle()) }
            }
            PhotosPicker(selection: $bannerPick, matching: .images) {
                Label("Сменить баннер профиля", systemImage: "photo.on.rectangle").font(.system(size: 15, weight: .semibold)).foregroundColor(Pal.primary)
            }
            SectionLabel("Имя (до 10 символов)")
            SectionCard { TextField("Ваше имя", text: $name).font(.system(size: 18)).padding(18) }
            SectionLabel("О себе")
            SectionCard { TextField("Пара слов о себе", text: $about, axis: .vertical).font(.system(size: 18)).padding(18) }
            SectionLabel("Юзернейм")
            SectionCard { TextField("username", text: $username).textInputAutocapitalization(.never).autocorrectionDisabled().font(.system(size: 18)).padding(18) }
            SectionLabel("Цвет профиля")
            SectionCard {
                HStack(spacing: 12) {
                    ForEach(colors, id: \.self) { c in
                        Button { save(["color": c]) } label: {
                            Circle().fill(Color(hex: c)).frame(width: 32, height: 32)
                                .overlay(Circle().stroke(Pal.onSurface, lineWidth: st.me.s("color").lowercased() == c.lowercased() ? 3 : 0))
                        }.buttonStyle(.plain)
                    }
                }.padding(16)
            }
            Button { saveAll() } label: {
                Text(busy ? "Сохраняем…" : "Сохранить").font(.system(size: 17, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 52)
                    .background(Pal.primary).foregroundColor(Pal.onPrimary).clipShape(Capsule())
            }.disabled(busy).padding(.horizontal, 14)
            if !note.isEmpty { Text(note).foregroundColor(Pal.onVariant).font(.footnote) }
            SectionLabel("Аккаунт")
            SectionCard {
                HStack { Text("Почта").foregroundColor(Pal.onVariant); Spacer(); Text(st.me.s("email")).foregroundColor(Pal.onSurface) }.font(.system(size: 17)).padding(18)
            }
        }
        .onAppear { name = st.me.s("name"); about = st.me.s("about"); username = st.me.s("username") }
        .onChange(of: avatarPick) { it in upload(it, "avatar") }
        .onChange(of: bannerPick) { it in upload(it, "banner") }
    }

    private func save(_ body: J) {
        Task { do { _ = try await API.patch("/api/profile", body); await st.refresh(); note = "Сохранено" } catch { note = error.localizedDescription } }
    }

    private func saveAll() {
        busy = true; note = ""
        Task {
            do {
                _ = try await API.patch("/api/profile", ["name": name.trimmingCharacters(in: .whitespaces), "about": about])
                let u = username.trimmingCharacters(in: .whitespaces)
                if !u.isEmpty && u != st.me.s("username") { _ = try await API.post("/api/profile/username", ["username": u]) }
                await st.refresh(); note = "Сохранено"
            } catch { note = error.localizedDescription }
            busy = false
        }
    }

    private func upload(_ it: PhotosPickerItem?, _ field: String) {
        guard let it = it else { return }
        Task {
            if let d = try? await it.loadTransferable(type: Data.self) {
                do { let u = try await API.upload(name: "\(field).jpg", data: d); _ = try await API.patch("/api/profile", [field: u]); await st.refresh(); note = "Сохранено" }
                catch { note = error.localizedDescription }
            }
            avatarPick = nil; bannerPick = nil
        }
    }
}

struct WalletPage: View {
    @State private var mine: J = [:]
    @State private var coins: [J] = []
    var body: some View {
        SubPage(title: "Кошелёк Искры") {
            VStack(spacing: 6) {
                Text("Баланс").foregroundColor(Pal.onVariant)
                Text(String(format: "%.2f ISK", mine.d("balance"))).font(.system(size: 40, weight: .bold)).foregroundColor(Pal.onSurface)
            }.frame(maxWidth: .infinity).padding(.vertical, 26).background(Pal.surface).clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous)).padding(.horizontal, 14)
            SectionLabel("Монеты сообщества")
            SectionCard {
                if coins.isEmpty { Text("Монет пока нет").foregroundColor(Pal.onVariant).padding(18) }
                ForEach(coins.map(Box.init)) { c in
                    HStack(spacing: 14) {
                        Text(String(c.j.s("symbol").prefix(2))).font(.system(size: 16, weight: .bold)).foregroundColor(.white)
                            .frame(width: 46, height: 46).background(Color(hex: c.j.s("color").isEmpty ? "6D4FE0" : c.j.s("color"))).clipShape(Circle())
                        VStack(alignment: .leading) { Text(c.j.s("name")).font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onSurface); Text(c.j.s("symbol")).font(.system(size: 14)).foregroundColor(Pal.onVariant) }
                        Spacer()
                        Text(String(format: "%.4g ISK", c.j.d("price"))).font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.onSurface)
                    }.padding(.horizontal, 16).padding(.vertical, 10)
                }
            }
        }
        .task {
            if let m = try? await API.get("/api/mining") { mine = m }
            if let c = try? await API.get("/api/coins") { coins = c.a("coins") }
        }
    }
}

struct MusicSettingsPage: View {
    var body: some View {
        SubPage(title: "Музыка") {
            ForEach(playerOpts) { o in
                SectionLabel(o.title)
                SectionCard {
                    ForEach(o.values, id: \.0) { v in OptRow(opt: o, value: v.0, name: v.1) }
                }
            }
        }
    }
}

struct OptRow: View {
    let opt: PlayerOpt, value: String, name: String
    @State private var tick = 0
    var body: some View {
        let on = (UserDefaults.standard.string(forKey: opt.key) ?? opt.def) == value
        Button {
            UserDefaults.standard.set(value, forKey: opt.key); tick += 1
        } label: {
            HStack(spacing: 14) {
                if opt.key == PL.slider { SeekBar(p: 0.45, kind: value, interactive: false).frame(width: 110, height: 34) }
                Text(name).font(.system(size: 17, weight: on ? .bold : .regular)).foregroundColor(Pal.onSurface)
                Spacer()
                if on { Image(systemName: "checkmark").foregroundColor(Pal.primary).font(.system(size: 17, weight: .bold)) }
            }.padding(.horizontal, 18).padding(.vertical, 12).contentShape(Rectangle())
        }.buttonStyle(.plain).id(tick)
    }
}

struct AppearancePage: View {
    @AppStorage(Pref.theme) private var theme = "system"
    @AppStorage("pref.accent") private var accent = -1.0
    var body: some View {
        SubPage(title: "Оформление") {
            SectionLabel("Цвет приложения")
            SectionCard {
                ForEach(accentChoices, id: \.0) { c in
                    Button { accent = c.0 } label: {
                        HStack(spacing: 14) {
                            Circle().fill(c.0 < 0 ? Color(hex: "6D4FE0") : Color(hue: c.0 / 360, saturation: 0.65, brightness: 0.82)).frame(width: 30, height: 30)
                            Text(c.1).font(.system(size: 17, weight: accent == c.0 ? .bold : .regular)).foregroundColor(Pal.onSurface)
                            Spacer()
                            if accent == c.0 { Image(systemName: "checkmark").foregroundColor(Pal.primary) }
                        }.padding(.horizontal, 18).padding(.vertical, 10).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
            SectionLabel("Тема")
            SectionCard {
                ForEach([("system", "Как в системе"), ("light", "Светлая"), ("dark", "Тёмная")], id: \.0) { t in
                    Button { theme = t.0 } label: {
                        HStack { Text(t.1).font(.system(size: 17, weight: theme == t.0 ? .bold : .regular)).foregroundColor(Pal.onSurface); Spacer(); if theme == t.0 { Image(systemName: "checkmark").foregroundColor(Pal.primary) } }
                            .padding(18).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }
    }
}

struct AboutPage: View {
    @EnvironmentObject var st: Store
    @State private var confirm = false
    var body: some View {
        SubPage(title: "О приложении") {
            LogoView(size: 96).padding(.top, 10)
            Text("hitchat").font(.system(size: 26, weight: .bold)).foregroundColor(Pal.onSurface)
            Text("Версия 1.1 · iOS").foregroundColor(Pal.onVariant)
            SectionCard {
                Link(destination: API.base) { HStack { Label("Открыть hitchat.fun", systemImage: "globe"); Spacer() }.padding(18) }
            }
            SectionCard {
                Button(role: .destructive) { confirm = true } label: { HStack { Label("Выйти из аккаунта", systemImage: "rectangle.portrait.and.arrow.right"); Spacer() }.padding(18) }
            }
        }
        .confirmationDialog("Выйти из аккаунта?", isPresented: $confirm, titleVisibility: .visible) {
            Button("Выйти", role: .destructive) { Task { await st.logout() } }
        }
    }
}
