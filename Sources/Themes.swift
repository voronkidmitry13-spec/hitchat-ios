import SwiftUI

/// Account styles (same data as on the site and Android): profile look and button looks, kept on the account.
/// Free CSS exists on the website only; the apps read the structured fields.
@MainActor final class ThemeStore: ObservableObject {
    static let shared = ThemeStore()
    @Published var mine: J = [:]
    @Published var others: [String: J] = [:]
    @Published var from = ""
    private var loaded = false

    func reset() { mine = [:]; others = [:]; from = ""; loaded = false }
    func loadMine(force: Bool = false) async {
        if loaded && !force { return }
        if let d = try? await API.get("/api/theme") { mine = d.o("theme") ?? [:]; from = d.o("from")?.s("title") ?? ""; loaded = true }
    }
    func loadFor(_ id: String) async {
        if others[id] != nil { return }
        if let d = try? await API.get("/api/users/\(id)/theme") { others[id] = d.o("theme") ?? [:] }
    }
    func theme(_ id: String, own: Bool) -> J { own ? mine : (others[id] ?? [:]) }
    func save() async -> Bool {
        guard let d = try? await API.put("/api/theme", ["theme": mine]) else { return false }
        mine = d.o("theme") ?? [:]; from = ""; return true
    }
    func clear() async { _ = try? await API.post("/api/theme/reset"); mine = [:]; from = "" }
    func apply(_ id: String) async -> Bool {
        guard let d = try? await API.post("/api/themes/apply", ["id": id]) else { return false }
        mine = d.o("theme") ?? [:]; from = d.o("from")?.s("title") ?? ""; return true
    }
    /// Edit one value: path "profile.avatarSize" or "buttons.msg.scale"; nil removes it.
    func set(_ path: String, _ v: Any?) {
        let ks = path.split(separator: ".").map(String.init)
        func put(_ o: J, _ i: Int) -> J {
            var o = o
            if i == ks.count - 1 { if let v = v, !((v as? String) == ""), !((v as? Bool) == false) { o[ks[i]] = v } else { o.removeValue(forKey: ks[i]) } }
            else { let n = put(o.o(ks[i]) ?? [:], i + 1); if n.isEmpty { o.removeValue(forKey: ks[i]) } else { o[ks[i]] = n } }
            return o
        }
        mine = put(mine, 0)
    }
    func get(_ path: String) -> Any? { var o: Any? = mine; for k in path.split(separator: ".") { o = (o as? J)?[String(k)] }; return o }
    func num(_ path: String) -> Double? { (get(path) as? NSNumber)?.doubleValue }
    func hides(_ key: String) -> Bool { ((mine.o("profile")?["hide"] as? [String]) ?? []).contains(key) }
    func hide(_ key: String, _ on: Bool) {
        var cur = (mine.o("profile")?["hide"] as? [String]) ?? []
        cur.removeAll { $0 == key }; if on { cur.append(key) }
        set("profile.hide", cur.isEmpty ? nil : cur)
    }
    /// Accent of the whole app from the account style.
    var accent: Color? { let h = mine.o("vars")?.s("accent") ?? ""; return h.count >= 7 ? Color(hex: String(h.dropFirst())) : nil }
}

extension Dictionary where Key == String, Value == Any {
    func dbl(_ k: String, _ def: Double) -> Double { (self[k] as? NSNumber)?.doubleValue ?? def }
    func hex(_ k: String) -> Color? { let h = s(k); return h.count >= 7 ? Color(hex: String(h.dropFirst())) : nil }
    func btn(_ key: String) -> J? { o("buttons")?.o(key) }
    func hidesKey(_ key: String) -> Bool { ((o("profile")?["hide"] as? [String]) ?? []).contains(key) }
}

private let swatchList = ["#6d4fe0", "#e0245e", "#e0644f", "#f2994a", "#27ae60", "#00897b", "#1e88e5", "#8e44ad", "#546e7a", "#111111"]

struct ThemePage: View {
    @EnvironmentObject var st: Store
    @ObservedObject private var ts = ThemeStore.shared
    @State private var toast = ""
    @State private var publish = false
    @State private var title = ""
    @State private var open: String? = nil

    private let btns = [("back", "Назад"), ("edit", "Править профиль"), ("msg", "Сообщение"), ("call", "Звонок"), ("video", "Видео"), ("friend", "В друзья")]

    var body: some View {
        SubPage(title: "Стили") {
            NavigationLink { ShopPage(startTab: 2) } label: {
                Label("Магазин стилей", systemImage: "bag.fill").font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.primary)
                    .frame(maxWidth: .infinity).frame(height: 46).overlay(Capsule().stroke(Pal.primary, lineWidth: 1.5))
            }.padding(.horizontal, 18)
            editor
            if !toast.isEmpty { Text(toast).font(.footnote).foregroundColor(Pal.onVariant) }
        }
        .task { await ts.loadMine() }
        .alert("Название стиля", isPresented: $publish) {
            TextField("Название", text: $title)
            Button("Опубликовать") { Task { let ok = (try? await API.post("/api/themes/publish", ["title": title, "theme": ts.mine])) != nil; toast = ok ? "Стиль опубликован в магазине" : "Не получилось опубликовать"; title = "" } }
            Button("Отмена", role: .cancel) {}
        }
    }

    private var editor: some View { editorBody }
}

/// The «Стили» chip of the main shop (Настройки -> Магазин): everybody's published styles.
struct ThemeShopBody: View {
    @ObservedObject private var ts = ThemeStore.shared
    @State private var store: [J]? = nil
    @State private var toast = ""
    var body: some View {
        Group {
            if !toast.isEmpty { Text(toast).font(.footnote).foregroundColor(Pal.onVariant) }
            if let l = store {
                if l.isEmpty { Text("Пока пусто. Опубликуйте первый стиль из редактора.").foregroundColor(Pal.onVariant).padding(20) }
                ForEach(l.map(Box.init)) { b in
                    let t = b.j
                    SectionCard {
                        HStack(spacing: 12) {
                            RoundedRectangle(cornerRadius: 12).fill(Color(hex: String((t.s("accent").isEmpty ? "#7c5cff" : t.s("accent")).dropFirst()))).frame(width: 44, height: 44)
                            VStack(alignment: .leading) { Text(t.s("title")).font(.headline).lineLimit(1); Text(t.s("owner") + " · \(t.i("uses")) исп.").font(.caption).foregroundColor(Pal.onVariant) }
                            Spacer()
                            if t.b("own") { Button("Снять") { Task { _ = try? await API.post("/api/themes/unpublish", ["id": t.s("id")]); store = store?.filter { $0.s("id") != t.s("id") } } }.foregroundColor(Pal.error) }
                            Button("Применить") { Task { toast = await ts.apply(t.s("id")) ? "Стиль установлен на аккаунт" : "Не удалось применить" } }.buttonStyle(.borderedProminent)
                        }.padding(14)
                    }
                }
            } else { ProgressView().padding(30) }
        }.task { store = ((try? await API.get("/api/themes"))?.a("themes")) ?? [] }
    }
}

extension ThemePage {
    @ViewBuilder var editorBody: some View {
        Group {
            if !ts.from.isEmpty { Text("Стиль из магазина: \(ts.from). Любая правка делает его вашим.").font(.footnote).foregroundColor(Pal.onVariant).padding(.horizontal, 20) }
            SectionLabel("Цвет приложения")
            SectionCard { VStack(alignment: .leading) { swatches("Главный цвет", "vars.accent") }.padding(.vertical, 10) }
            SectionLabel("Профиль")
            SectionCard {
                VStack(alignment: .leading, spacing: 4) {
                    slider("Размер аватара", "profile.avatarSize", 48...180, 108)
                    slider("Высота обложки", "profile.coverHeight", 120...360, 200)
                    slider("Размер имени", "profile.nameSize", 16...48, 28)
                    slider("Скругление карточек", "profile.cardRadius", 0...40, 20)
                    swatches("Акцент профиля", "profile.accent"); swatches("Фон страницы", "profile.bg"); swatches("Фон карточек", "profile.cardBg")
                    TextField("Подпись под именем", text: Binding(get: { (ts.get("profile.tagline") as? String) ?? "" }, set: { ts.set("profile.tagline", String($0.prefix(60))) }))
                        .textFieldStyle(.roundedBorder).padding(.horizontal, 18).padding(.vertical, 6)
                    Toggle("Скрыть «в сети»", isOn: Binding(get: { ts.hides("status") }, set: { ts.hide("status", $0) })).padding(.horizontal, 18)
                    Toggle("Скрыть подарки у аватара", isOn: Binding(get: { ts.hides("orbit") }, set: { ts.hide("orbit", $0) })).padding(.horizontal, 18)
                }.padding(.vertical, 10)
            }
            SectionLabel("Кнопки профиля")
            ForEach(btns, id: \.0) { k, name in
                SectionCard {
                    VStack(spacing: 0) {
                        Button { open = open == k ? nil : k } label: {
                            HStack { Text(name).font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onSurface); Spacer()
                                if ts.mine.btn(k) != nil { Circle().fill(Pal.primary).frame(width: 8, height: 8) }
                                Image(systemName: open == k ? "chevron.up" : "chevron.down").foregroundColor(Pal.onVariant) }.padding(16).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        if open == k {
                            VStack(alignment: .leading, spacing: 4) {
                                if k != "back" && k != "edit" {
                                    TextField("Название", text: Binding(get: { (ts.get("buttons.\(k).label") as? String) ?? "" }, set: { ts.set("buttons.\(k).label", String($0.prefix(20))) })).textFieldStyle(.roundedBorder).padding(.horizontal, 18)
                                }
                                Toggle("Скрыть кнопку", isOn: Binding(get: { (ts.get("buttons.\(k).hidden") as? Bool) == true }, set: { ts.set("buttons.\(k).hidden", $0) })).padding(.horizontal, 18)
                                slider("Размер", "buttons.\(k).scale", 0.5...2, 1, frac: true)
                                if k != "back" && k != "edit" { slider("Скругление", "buttons.\(k).radius", 0...40, 20) }
                                swatches("Цвет фона", "buttons.\(k).color")
                                slider("Сдвиг вправо", "buttons.\(k).dx", -80...80, 0); slider("Сдвиг вниз", "buttons.\(k).dy", -80...80, 0)
                            }.padding(.bottom, 12)
                        }
                    }
                }
            }
            VStack(spacing: 10) {
                Button { Task { toast = await ts.save() ? "Стиль сохранён на аккаунте" : "Не удалось сохранить" } } label: { Text("Сохранить на аккаунт").font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onPrimary).frame(maxWidth: .infinity).frame(height: 50).background(Pal.primary, in: Capsule()) }
                Button { publish = true } label: { Text("Опубликовать в магазин").font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.primary).frame(maxWidth: .infinity).frame(height: 48).overlay(Capsule().stroke(Pal.primary, lineWidth: 1.5)) }
                Button { Task { await ts.clear(); toast = "Стиль сброшен" } } label: { Text("Сбросить всё").foregroundColor(Pal.error) }
                Text("Свободный CSS (профиль и интерфейс) есть на сайте hitchat.fun, он сохраняется в тот же стиль.").font(.footnote).foregroundColor(Pal.onVariant)
            }.padding(.horizontal, 18).padding(.top, 8)
        }
    }

    private func slider(_ t: String, _ path: String, _ r: ClosedRange<Double>, _ def: Double, frac: Bool = false) -> some View {
        let cur = ts.num(path)
        return VStack(alignment: .leading, spacing: 0) {
            HStack { Text(t).font(.system(size: 15)).foregroundColor(Pal.onSurface); Spacer()
                Text(cur == nil ? "по умолчанию" : (frac ? String(format: "%.2f", cur!) : "\(Int(cur!))")).font(.caption).foregroundColor(Pal.onVariant)
                if cur != nil { Button { ts.set(path, nil) } label: { Image(systemName: "xmark") }.buttonStyle(.borderless).foregroundColor(Pal.onVariant) }
            }
            Slider(value: Binding(get: { cur ?? def }, set: { ts.set(path, frac ? (($0 * 20).rounded() / 20) : $0.rounded()) }), in: r)
        }.padding(.horizontal, 18)
    }

    private func swatches(_ t: String, _ path: String) -> some View {
        let cur = ts.get(path) as? String
        return VStack(alignment: .leading, spacing: 6) {
            Text(t).font(.system(size: 15)).foregroundColor(Pal.onSurface)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    Button { ts.set(path, nil) } label: { Image(systemName: "xmark").frame(width: 34, height: 34).overlay(Circle().stroke(cur == nil ? Pal.primary : Pal.onVariant.opacity(0.4), lineWidth: 2)) }.buttonStyle(.plain).foregroundColor(Pal.onVariant)
                    ForEach(swatchList, id: \.self) { h in
                        Button { ts.set(path, h) } label: { Circle().fill(Color(hex: String(h.dropFirst()))).frame(width: 34, height: 34).overlay(Circle().stroke(Pal.onSurface, lineWidth: (cur ?? "").lowercased() == h ? 3 : 0)) }.buttonStyle(.plain)
                    }
                }
            }
        }.padding(.horizontal, 18).padding(.vertical, 4)
    }
}
