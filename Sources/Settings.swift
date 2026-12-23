import SwiftUI
import PhotosUI

enum SPage: Hashable { case themes, stickers, bots, shop, plugins, admin, language, login, folders, profile, wallet, coins, mining, music, appearance, about, notifications, privacy, chats, data, devices, accounts, proxy }

struct SettingsView: View {
    @EnvironmentObject var st: Store
    @Environment(\.barInset) private var barInset
    @State private var path: [SPage] = []

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 8) {
                    HStack { Spacer(); Text("Настройки").font(.system(size: 32, weight: .bold)).foregroundColor(Pal.onSurface); Spacer() }
                        .padding(.horizontal, 22).padding(.top, 10).padding(.bottom, 6)

                    Button { path.append(.profile) } label: {
                        HStack(spacing: 16) {
                            AvatarView(url: st.me.s("avatar"), initials: initialsOf(st.me.s("name")), color: st.me.s("color"), size: 84)
                            VStack(alignment: .leading, spacing: 3) {
                                MarkedName(u: st.me, size: 24).font(.system(size: 24, weight: .bold)).foregroundColor(Pal.onSurface)
                                if !st.me.s("username").isEmpty { Text("@" + st.me.s("username")).font(.system(size: 17)).foregroundColor(Pal.onVariant) }
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundColor(Pal.onVariant)
                        }.padding(18).card(RoundedRectangle(cornerRadius: 32, style: .continuous))
                    }.buttonStyle(.plain).padding(.horizontal, 14)

                    SectionLabel("Профиль и кошелёк")
                    SectionCard {
                        NavRow(icon: "person.2.fill", color: Color(hex: "2F8CF0"), title: "Профиль", subtitle: "Имя, фото, оформление и порядок блоков") { path.append(.profile) }
                        NavRow(icon: "diamond.fill", color: Color(hex: "F59A23"), title: "Кошелёк", subtitle: "Баланс ISK, монеты, подарки и история") { path.append(.wallet) }
                        NavRow(icon: "hammer.fill", color: Color(hex: "16A9A1"), title: "Майнинг", subtitle: "Тапайте и добывайте монеты сообщества") { path.append(.mining) }
                        NavRow(icon: "music.note", color: Color(hex: "E5457A"), title: "Музыка", subtitle: "Внешний вид плеера") { path.append(.music) }
                    }

                    SectionLabel("Чаты")
                    SectionCard {
                        NavRow(icon: "bubble.left.fill", color: Color(hex: "22B573"), title: "Чаты", subtitle: "Отправка по Enter, размер текста") { path.append(.chats) }
                        NavRow(icon: "bell.fill", color: Color(hex: "F58A2B"), title: "Уведомления", subtitle: "Звук и текст сообщений") { path.append(.notifications) }
                        NavRow(icon: "folder.fill", color: Color(hex: "16A9A1"), title: "Папки", subtitle: "Свои вкладки, чаты в папках") { path.append(.folders) }
                        NavRow(icon: "face.smiling.fill", color: Color(hex: "E5457A"), title: "Стикеры и эмодзи", subtitle: "Наборы, свои стикеры, звуки") { path.append(.stickers) }
                        NavRow(icon: "externaldrive.fill", color: Color(hex: "5C6BC0"), title: "Данные и память", subtitle: "Автозагрузка медиа, экономия трафика") { path.append(.data) }
                    }

                    SectionLabel("Внешний вид")
                    SectionCard {
                        NavRow(icon: "paintpalette.fill", color: Color(hex: "6D4FE0"), title: "Оформление", subtitle: "Тема и цвет приложения") { path.append(.appearance) }
                        NavRow(icon: "paintbrush.fill", color: Color(hex: "E0245E"), title: "Стили", subtitle: "Профиль и кнопки, магазин стилей") { path.append(.themes) }
                        NavRow(icon: "globe", color: Color(hex: "2F8CF0"), title: "Язык", subtitle: "Интерфейс приложения") { path.append(.language) }
                    }

                    SectionLabel("Магазин и расширения")
                    SectionCard {
                        NavRow(icon: "bag.fill", color: Color(hex: "F59A23"), title: "Магазин", subtitle: "Плагины и баннеры для профиля") { path.append(.shop) }
                        NavRow(icon: "puzzlepiece.extension.fill", color: Color(hex: "16A9A1"), title: "Плагины", subtitle: "Команды и фильтры текста") { path.append(.plugins) }
                        NavRow(icon: "cpu", color: Color(hex: "7E57C2"), title: "Боты", subtitle: "Bot Studio, API-ключи, мини-приложения") { path.append(.bots) }
                    }

                    SectionLabel("Безопасность и сеть")
                    SectionCard {
                        NavRow(icon: "lock.fill", color: Color(hex: "2F8CF0"), title: "Конфиденциальность", subtitle: "Кто видит вас и пишет вам") { path.append(.privacy) }
                        NavRow(icon: "key.fill", color: Color(hex: "F59A23"), title: "Способы входа", subtitle: "Google, Яндекс, почта") { path.append(.login) }
                        NavRow(icon: "iphone.and.arrow.forward", color: Color(hex: "16A9A1"), title: "Устройства и сеансы", subtitle: "Завершение чужих сеансов") { path.append(.devices) }
                        NavRow(icon: "person.crop.circle.badge.plus", color: Color(hex: "7E57C2"), title: "Аккаунты", subtitle: "Смена и удаление аккаунта") { path.append(.accounts) }
                        NavRow(icon: "network", color: Color(hex: "16A9A1"), title: "Прокси", subtitle: ProxyCfg.shared.active ? "Включён" : "Выключен") { path.append(.proxy) }
                    }

                    if st.me.s("role") == "admin" {
                        SectionLabel("Администрирование")
                        SectionCard {
                            NavRow(icon: "shield.lefthalf.filled", color: Color(hex: "D93025"), title: "Админ-панель", subtitle: "Люди, боты, подарки, чаты, функции") { path.append(.admin) }
                        }
                    }

                    SectionLabel("О приложении")
                    SectionCard {
                        NavRow(icon: "info.circle.fill", color: Color(hex: "00ACC1"), title: "О приложении", subtitle: "Версия 4.02 · iOS") { path.append(.about) }
                    }
                    Spacer().frame(height: barInset + 20)
                }
                .background(alignment: .top) {
                    if !st.me.s("banner").isEmpty {
                        BannerView(banner: st.me.s("banner"), accent: Color(hex: st.me.s("color").isEmpty ? "6D4FE0" : st.me.s("color")), height: 270, pageBg: AnyView(PageBackground()))
                            .frame(height: 270).ignoresSafeArea(edges: .top)
                    }
                }
            }
            .background(PageBackground())
            .navigationDestination(for: SPage.self) { p in
                switch p {
                case .profile: ProfileSettings()
                case .wallet: WalletPage()
                case .coins: CoinsPage()
                case .folders: FoldersPage()
                case .notifications: SettingsSectionPage(section: "notifications", title: "Уведомления")
                case .privacy: PrivacyPage()
                case .shop: ShopPage()
                case .language: LanguagePage()
                case .login: LoginMethodsPage()
                case .plugins: PluginsPage()
                case .admin: AdminPage()
                case .chats: SettingsSectionPage(section: "chats", title: "Чаты")
                case .data: SettingsSectionPage(section: "data", title: "Данные и память")
                case .devices: DevicesPage()
                case .accounts: AccountsPage()
                case .stickers: StickersPage()
                case .bots: BotsPage()
                case .mining: MiningPage()
                case .music: MusicSettingsPage()
                case .appearance: AppearancePage()
                case .themes: ThemePage()
                case .about: AboutPage()
                case .proxy: ProxyPage()
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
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
            GeometryReader { geo in
                ScrollView { VStack(spacing: 10) { content }.frame(width: geo.size.width).padding(.top, 8).padding(.bottom, 40) }
            }
        }
        .background(PageBackground()).toolbar(.hidden, for: .navigationBar)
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
    @State private var order = profileLayoutOrder([])
    private let colors = ["#6D4FE0", "#C2185B", "#E64A19", "#F9A825", "#2E7D32", "#00838F", "#1565C0", "#6A1B9A"]
    var body: some View {
        SubPage(title: "Профиль") {
            PhotosPicker(selection: $avatarPick, matching: .images) {
                AvatarView(url: st.me.s("avatar"), initials: initialsOf(st.me.s("name")), color: st.me.s("color"), size: 104)
                    .overlay(alignment: .bottomTrailing) { Image(systemName: "camera.fill").font(.system(size: 14)).foregroundColor(.white).padding(8).background(Pal.primary).clipShape(Circle()) }
            }
            SectionLabel("Баннер профиля")
            BannerView(banner: st.me.s("banner"), accent: Color(hex: st.me.s("color").isEmpty ? "6D4FE0" : st.me.s("color")), height: 140)
                .frame(height: 140).clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous)).padding(.horizontal, 16)
                .overlay { if st.me.s("banner").isEmpty { Text("Баннера нет").font(.system(size: 14)).foregroundColor(.white.opacity(0.85)) } }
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
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 14) {
                    ForEach(colors, id: \.self) { c in
                        Button { save(["color": c]) } label: {
                            Circle().fill(Color(hex: c)).frame(width: 42, height: 42)
                                .overlay(Circle().stroke(Pal.onSurface, lineWidth: st.me.s("color").lowercased() == c.lowercased() ? 3 : 0))
                        }.buttonStyle(.plain)
                    }
                }.padding(16)
            }
            SectionLabel("Порядок блоков профиля")
            SectionCard {
                ForEach(Array(order.enumerated()), id: \.element) { i, k in
                    HStack(spacing: 10) {
                        Text(["music": "Трек", "channel": "Канал", "username": "Юзернеймы", "about": "Описание"][k] ?? k).font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onSurface)
                        Spacer()
                        Button { moveBlock(i, -1) } label: { Image(systemName: "chevron.up").font(.system(size: 16, weight: .bold)).frame(width: 40, height: 36) }.disabled(i == 0)
                        Button { moveBlock(i, 1) } label: { Image(systemName: "chevron.down").font(.system(size: 16, weight: .bold)).frame(width: 40, height: 36) }.disabled(i == order.count - 1)
                    }.padding(.horizontal, 16).padding(.vertical, 6)
                }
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
        .onAppear { name = st.me.s("name"); about = st.me.s("about"); username = st.me.s("username"); order = profileLayoutOrder(st.me["layout"] as? [String] ?? []) }
        .onChange(of: avatarPick) { it in upload(it, "avatar") }
        .onChange(of: bannerPick) { it in upload(it, "banner") }
    }

    private func save(_ body: J) {
        Task { do { _ = try await API.patch("/api/profile", body); await st.refresh(); note = "Сохранено" } catch { note = error.localizedDescription } }
    }

    private func moveBlock(_ i: Int, _ d: Int) {
        let j = i + d
        guard order.indices.contains(i), order.indices.contains(j) else { return }
        order.swapAt(i, j)
        save(["layout": order])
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

struct MusicSettingsPage: View {
    var body: some View {
        SubPage(title: "Музыка") {
            ForEach(playerOpts) { o in OptSection(opt: o) }
        }
    }
}

struct OptSection: View {
    let opt: PlayerOpt
    @AppStorage var cur: String
    init(opt: PlayerOpt) { self.opt = opt; _cur = AppStorage(wrappedValue: opt.def, opt.key) }
    var body: some View {
        VStack(spacing: 10) {
            SectionLabel(opt.title)
            SectionCard {
                ForEach(opt.values, id: \.0) { v in OptRow(opt: opt, name: v.1, value: v.0, on: cur == v.0) { cur = v.0 } }
            }
        }
    }
}

struct OptRow: View {
    let opt: PlayerOpt, name: String, value: String
    let on: Bool
    let pick: () -> Void
    var body: some View {
        Button(action: pick) {
            HStack(spacing: 14) {
                if opt.key == PL.slider { SeekBar(p: 0.45, kind: value, interactive: false).frame(width: 110, height: 34) }
                Text(name).font(.system(size: 17, weight: on ? .bold : .regular)).foregroundColor(Pal.onSurface)
                Spacer()
                if on { Image(systemName: "checkmark").foregroundColor(Pal.primary).font(.system(size: 17, weight: .bold)) }
            }.padding(.horizontal, 18).padding(.vertical, 12).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

struct AppearancePage: View {
    @AppStorage(Pref.theme) private var theme = "system"
    @AppStorage("pref.accent") private var accent = -1.0
    @AppStorage("pref.fx") private var fx = fxDefault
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
            SectionLabel("Падающие эффекты")
            SectionCard {
                ForEach([("off", "Нет"), ("snow", "Снег"), ("leaves", "Листья"), ("sakura", "Сакура"), ("matrix", "Матрица")], id: \.0) { t in
                    Button { fx = t.0 } label: {
                        HStack { Text(t.1).font(.system(size: 17, weight: fx == t.0 ? .bold : .regular)).foregroundColor(Pal.onSurface); Spacer(); if fx == t.0 { Image(systemName: "checkmark").foregroundColor(Pal.primary) } }
                            .padding(18).contentShape(Rectangle())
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
    private var appVersion: String { "4.02" }
    private var deviceName: String { var s = utsname(); uname(&s); let m = withUnsafePointer(to: &s.machine) { $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) } }; return UIDevice.current.model + " · " + m }
    private func aboutRow(_ a: String, _ b: String) -> some View {
        HStack { Text(a).foregroundColor(Pal.onVariant); Spacer(); Text(b).fontWeight(.semibold).foregroundColor(Pal.onSurface).multilineTextAlignment(.trailing) }.font(.system(size: 16)).padding(.horizontal, 18).padding(.vertical, 13)
    }
    var body: some View {
        SubPage(title: "О приложении") {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(appVersion).font(.system(size: 56, weight: .black)).foregroundColor(Pal.primary).minimumScaleFactor(0.6).lineLimit(1)
                    Text("версия").font(.system(size: 20, weight: .bold)).foregroundColor(Pal.onVariant)
                }
                Spacer()
                LogoView(size: 84)
            }.padding(.horizontal, 24).padding(.top, 6).padding(.bottom, 8)
            SectionLabel("О приложении")
            SectionCard {
                VStack(spacing: 0) {
                    aboutRow("Платформа", "iOS \(UIDevice.current.systemVersion)")
                    aboutRow("Устройство", deviceName)
                    aboutRow("Сборка", appVersion + " · " + ((Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "1"))
                    aboutRow("Пакет", Bundle.main.bundleIdentifier ?? "fun.hitchat.ios")
                    aboutRow("Сервер", "hitchat.fun")
                    aboutRow("Доступно на", "Android · iOS · Web")
                }
            }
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
