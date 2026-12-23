import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

// hitchat plugins (.hitp): declarative slash-commands and outgoing-text filters made from a fixed list of safe operations.
// The engine mirrors the website, hitp.py and the Android app (see /plugins-docs.html).

@MainActor
final class Plugins: ObservableObject {
    static let shared = Plugins()
    @Published var mine: [J] = []
    private var loaded = false

    func reset() { mine = []; loaded = false }

    func load(force: Bool = false) async {
        if loaded && !force { return }
        if let d = try? await API.get("/api/plugins/mine") { mine = d.a("plugins"); loaded = true }
    }

    func toggle(_ id: String, _ on: Bool) async {
        mine = mine.map { var x = $0; if x.s("id") == id { x["enabled"] = on }; return x }
        do { _ = try await API.post("/api/plugins/toggle", ["id": id, "enabled": on]) } catch { await load(force: true) }
    }

    func remove(_ id: String) async {
        _ = try? await API.post("/api/plugins/remove", ["id": id])
        await load(force: true)
    }

    /// true when an installed plugin was updated
    func install(_ body: J) async throws -> Bool {
        let r = try await API.post("/api/plugins/install", body)
        await load(force: true)
        return r.b("updated")
    }

    // MARK: engine

    private func words(_ s: String) -> [String] { s.split(whereSeparator: { $0.isWhitespace }).map(String.init) }

    private func applyOps(_ input: String, _ ops: [J]) -> String {
        var s = input
        for o in ops {
            switch o.s("op") {
            case "upper": s = s.uppercased()
            case "lower": s = s.lowercased()
            case "mock":
                var i = 0; var out = ""
                for ch in s {
                    if ch.isLetter { out += (i % 2 == 0) ? ch.lowercased() : ch.uppercased(); i += 1 } else { out.append(ch) }
                }
                s = out
            case "reverse": s = String(s.reversed())
            case "spaced": s = words(s).map { $0.map { String($0) }.joined(separator: " ") }.joined(separator: "   ")
            case "clap": s = words(s).joined(separator: "👏")
            case "replace":
                let f = o.s("find")
                if !f.isEmpty { s = s.replacingOccurrences(of: f, with: o.s("with"), options: (o["ci"] as? Bool) == true ? [.caseInsensitive] : []) }
            case "regex":
                let flags = o.s("flags")
                if let re = try? NSRegularExpression(pattern: o.s("pattern"), options: flags.contains("i") ? [.caseInsensitive] : []) {
                    let tmpl = o.s("with").replacingOccurrences(of: "\\", with: "\\\\")
                    let ns = s as NSString
                    let whole = NSRange(location: 0, length: ns.length)
                    if flags.contains("g") { s = re.stringByReplacingMatches(in: s, range: whole, withTemplate: tmpl) }
                    else if let m = re.firstMatch(in: s, range: whole) {
                        let rep = re.replacementString(for: m, in: s, offset: 0, template: tmpl)
                        s = ns.replacingCharacters(in: m.range, with: rep)
                    }
                }
            case "prefix": s = o.s("text") + s
            case "suffix": s += o.s("text")
            case "map":
                for p in (o["pairs"] as? [[Any]]) ?? [] {
                    if p.count >= 2, let a = p[0] as? String, let b = p[1] as? String, !a.isEmpty { s = s.replacingOccurrences(of: a, with: b) }
                }
            default: break
            }
        }
        return s
    }

    private func template(_ t0: String, args: String, me: String) -> String {
        var t = t0
        if let re = try? NSRegularExpression(pattern: "\\{random:([^{}]*)\\}") {
            let ns = t as NSString
            var out = ""; var last = 0
            for m in re.matches(in: t, range: NSRange(location: 0, length: ns.length)) {
                out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
                out += ns.substring(with: m.range(at: 1)).components(separatedBy: "|").randomElement() ?? ""
                last = m.range.location + m.range.length
            }
            out += ns.substring(from: last)
            t = out
        }
        let now = Date()
        let d = DateFormatter(); d.locale = Locale(identifier: "en_US_POSIX"); d.dateFormat = "dd.MM.yyyy"
        let h = DateFormatter(); h.locale = Locale(identifier: "en_US_POSIX"); h.dateFormat = "HH:mm"
        let items = args.components(separatedBy: CharacterSet(charactersIn: ",|")).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let vals: [(String, String)] = [
            ("{args}", args), ("{me}", me), ("{date}", d.string(from: now)), ("{time}", h.string(from: now)),
            ("{dice}", String(Int.random(in: 1...6))), ("{coin}", ["Орёл", "Решка"].randomElement() ?? "Орёл"),
            ("{pick}", items.randomElement() ?? args.trimmingCharacters(in: .whitespaces))
        ]
        for (k, v) in vals { t = t.replacingOccurrences(of: k, with: v) }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Runs an outgoing message through the enabled plugins: first a matching /command, then every filter.
    func transform(_ text: String, me: String) -> String {
        let act = mine.filter { ($0["enabled"] as? Bool) ?? true }
        if act.isEmpty { return text }
        var t = text
        let tr = t.trimmingCharacters(in: .whitespacesAndNewlines)
        if let re = try? NSRegularExpression(pattern: "^/([A-Za-z][A-Za-z0-9_]*)(?:@\\S+)?(?:\\s+([\\s\\S]*))?$"),
           let m = re.firstMatch(in: tr, range: NSRange(location: 0, length: (tr as NSString).length)) {
            let ns = tr as NSString
            let name = ns.substring(with: m.range(at: 1)).lowercased()
            let args = m.range(at: 2).location == NSNotFound ? "" : ns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines)
            outer: for p in act {
                for c in p.a("commands") where c.s("name") == name {
                    let r = applyOps(template(c.s("template").isEmpty ? "{args}" : c.s("template"), args: args, me: me), c.a("ops"))
                    if !r.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { t = r }
                    break outer
                }
            }
        }
        for p in act { for f in p.a("filters") { t = applyOps(t, f.a("ops")) } }
        return t.count > 4000 ? String(t.prefix(4000)) : t
    }
}

// MARK: - UI

struct PluginLogo: View {
    let p: J
    var size: CGFloat = 52
    var body: some View {
        let logo = p.o("logo") ?? [:]
        let c = Color(hex: logo.s("color").isEmpty ? "7c5cff" : logo.s("color"))
        Group {
            if !p.s("iconUrl").isEmpty, let u = API.url(p.s("iconUrl")) {
                CImage(url: u) { i in i.resizable().scaledToFill() } placeholder: { c }
            } else {
                ZStack {
                    LinearGradient(colors: [c.opacity(0.55), c], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Text(logo.s("emoji").isEmpty ? "🧩" : logo.s("emoji")).font(.system(size: size * 0.5))
                }
            }
        }.frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
    }
}

enum PReq: Identifiable {
    case url(String), data(String), item(J)
    var id: String { switch self { case .url(let u): return "u" + u; case .data(let d): return "d" + String(d.prefix(24)); case .item(let p): return "i" + p.s("id") } }
}

/// Opens a plugin from a file, a link or the store: what it contains and the install button.
struct PluginInstallPage: View {
    @Environment(\.dismiss) private var dismiss
    let req: PReq
    @State private var info: J? = nil
    @State private var same = false
    @State private var err = ""
    @State private var busy = false
    @State private var done = ""

    var body: some View {
        AppPage(title: "Плагин") {
            if !err.isEmpty {
                Text("Не удалось открыть плагин").font(.system(size: 18, weight: .bold)).foregroundColor(Pal.onSurface)
                Text(err).foregroundColor(Pal.onVariant).multilineTextAlignment(.center).padding(.horizontal, 20)
            } else if let p = info {
                PluginLogo(p: p, size: 88).padding(.top, 8)
                Text(p.s("name")).font(.system(size: 24, weight: .bold)).foregroundColor(Pal.onSurface)
                Text("v\(p.s("version").isEmpty ? "1.0.0" : p.s("version")) · \(p.s("author"))" + (p.b("official") ? " · Официальный" : "")).font(.system(size: 13)).foregroundColor(Pal.onVariant)
                Text(p.s("description").isEmpty ? "Автор не добавил описание." : p.s("description")).font(.system(size: 15)).multilineTextAlignment(.center).foregroundColor(Pal.onSurface).padding(.horizontal, 24)
                chips(p)
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "checkmark.shield.fill").foregroundColor(Color(hex: "1A9D63"))
                    Text("Плагин не читает ваши сообщения и не запускает код — он только преобразует текст, который вы отправляете.").font(.system(size: 13)).foregroundColor(Pal.onVariant)
                }.padding(12).background(Pal.container).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)).padding(.horizontal, 16)
                Button { install(p) } label: {
                    Text(done.isEmpty ? (busy ? "…" : (same ? "Уже установлен" : (p.b("installed") || info?.b("installed") == true ? "Обновить" : "Установить"))) : done)
                        .font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onPrimary).frame(maxWidth: .infinity).frame(height: 50)
                        .background(Pal.primary.opacity(same || !done.isEmpty ? 0.4 : 1)).clipShape(Capsule())
                }.disabled(same || busy || !done.isEmpty).padding(.horizontal, 20)
            } else {
                ProgressView().padding(40)
            }
        }
        .task { await inspect() }
    }

    private func chips(_ p: J) -> some View {
        let c = p.a("commands"), f = p.a("filters")
        return FlowLayout {
            ForEach(Array(c.enumerated()), id: \.offset) { _, x in
                Text("/" + x.s("name")).font(.system(size: 13, weight: .semibold)).foregroundColor(Pal.onPrimaryContainer).padding(.horizontal, 10).padding(.vertical, 5).background(Pal.primaryContainer).clipShape(Capsule())
            }
            ForEach(Array(f.enumerated()), id: \.offset) { _, x in
                Text("фильтр · " + x.s("name")).font(.system(size: 13, weight: .semibold)).foregroundColor(Pal.onVariant).padding(.horizontal, 10).padding(.vertical, 5).background(Pal.container).clipShape(Capsule())
            }
        }.padding(.horizontal, 16)
    }

    private func body(_ r: PReq) -> J {
        switch r {
        case .url(let u): return ["url": u]
        case .data(let d): return ["data": d]
        case .item(let p): return ["id": p.s("id")]
        }
    }

    private func inspect() async {
        switch req {
        case .item(let p):
            info = p; same = p.b("installed") && !p.b("hasUpdate")
        default:
            do {
                let j = try await API.post("/api/plugins/inspect", body(req))
                var p = j.o("plugin") ?? [:]
                let already = j.b("installed"); let iv = j.s("installedVersion")
                p["installed"] = already
                info = p
                same = already && (iv.isEmpty || iv == p.s("version"))
            } catch { err = error.localizedDescription }
        }
    }

    private func install(_ p: J) {
        busy = true
        Task {
            do {
                let upd = try await Plugins.shared.install(body(req))
                done = upd ? "Плагин обновлён" : "Плагин установлен"
                try? await Task.sleep(nanoseconds: 900_000_000)
                dismiss()
            } catch { err = error.localizedDescription }
            busy = false
        }
    }
}

struct PluginsPage: View {
    @ObservedObject private var pl = Plugins.shared
    @State private var importing = false
    @State private var req: PReq? = nil
    @State private var note = ""

    var body: some View {
        SubPage(title: "Плагины") {
            Button { importing = true } label: {
                Label("Установить из файла .hitp", systemImage: "square.and.arrow.down").font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.onPrimaryContainer)
                    .frame(maxWidth: .infinity).frame(height: 50).background(Pal.primaryContainer).clipShape(Capsule())
            }.padding(.horizontal, 16)
            if !note.isEmpty { Text(note).font(.footnote).foregroundColor(Pal.error) }
            Text("Плагин — это команды вроде /dice и фильтры исходящего текста. Он не читает ваши сообщения и не запускает код.").font(.footnote).foregroundColor(Pal.onVariant).padding(.horizontal, 24)
            SectionLabel("Установленные · \(pl.mine.count)")
            SectionCard {
                if pl.mine.isEmpty { Text("Плагинов пока нет. Найдите их в магазине.").foregroundColor(Pal.onVariant).padding(18) }
                ForEach(Array(pl.mine.enumerated()), id: \.offset) { _, p in row(p) }
            }
        }
        .task { await pl.load(force: true) }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { res in
            guard case .success(let url) = res else { return }
            let ok = url.startAccessingSecurityScopedResource()
            let d = try? Data(contentsOf: url)
            if ok { url.stopAccessingSecurityScopedResource() }
            guard let data = d else { note = "Не удалось прочитать файл"; return }
            if !url.lastPathComponent.lowercased().hasSuffix(".hitp") { note = "Нужен файл .hitp"; return }
            if data.count > 3 * 1024 * 1024 { note = "Файл больше 3 МБ"; return }
            note = ""; req = .data(data.base64EncodedString())
        }
        .fullScreenCover(item: $req, onDismiss: { Task { await pl.load(force: true) } }) { r in PluginInstallPage(req: r) }
    }

    private func row(_ p: J) -> some View {
        HStack(spacing: 12) {
            PluginLogo(p: p, size: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(p.s("name")).font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onSurface).lineLimit(1)
                Text("v\(p.s("version")) · команд \(p.a("commands").count) · фильтров \(p.a("filters").count)").font(.system(size: 13)).foregroundColor(Pal.onVariant).lineLimit(1)
            }
            Spacer()
            Toggle("", isOn: Binding(get: { (p["enabled"] as? Bool) ?? true }, set: { v in Task { await pl.toggle(p.s("id"), v) } })).labelsHidden()
            Button { Task { await pl.remove(p.s("id")) } } label: { Image(systemName: "trash").foregroundColor(Pal.error) }.buttonStyle(.plain)
        }.padding(.horizontal, 16).padding(.vertical, 10)
    }
}

struct PluginStorePage: View {
    @EnvironmentObject var st: Store
    @State private var q = ""
    @State private var items: [J] = []
    @State private var loaded = false
    @State private var req: PReq? = nil

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundColor(Pal.onVariant)
                TextField("Поиск плагинов", text: $q).textInputAutocapitalization(.never).autocorrectionDisabled()
            }.padding(.horizontal, 16).frame(height: 48).glass(Capsule()).padding(.horizontal, 16)
            SectionCard {
                if loaded && items.isEmpty { Text("Ничего не найдено").foregroundColor(Pal.onVariant).padding(18) }
                ForEach(Array(items.enumerated()), id: \.offset) { _, p in
                    Button { req = .item(p) } label: {
                        HStack(spacing: 12) {
                            PluginLogo(p: p, size: 50)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.s("name")).font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onSurface).lineLimit(1)
                                Text(p.s("description")).font(.system(size: 13)).foregroundColor(Pal.onVariant).lineLimit(2)
                                Text("\(p.s("author")) · \(p.i("installs")) уст." + (p.b("official") ? " · Официальный" : "")).font(.system(size: 12)).foregroundColor(Pal.onVariant).lineLimit(1)
                            }
                            Spacer()
                            Text(p.b("installed") ? (p.b("hasUpdate") ? "Обновить" : "Установлен") : "Установить").font(.system(size: 13, weight: .semibold)).foregroundColor(p.b("installed") && !p.b("hasUpdate") ? Pal.onVariant : Pal.primary)
                        }.padding(.horizontal, 16).padding(.vertical, 10).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }
        .task(id: q) {
            if loaded { try? await Task.sleep(nanoseconds: 250_000_000) }
            let s = q.trimmingCharacters(in: .whitespaces)
            if let d = try? await API.get("/api/plugins/store" + (s.isEmpty ? "" : "?q=" + API.enc(s))) { items = d.a("plugins") }
            loaded = true
        }
        .fullScreenCover(item: $req, onDismiss: { Task { await Plugins.shared.load(force: true); if let d = try? await API.get("/api/plugins/store" + (q.isEmpty ? "" : "?q=" + API.enc(q))) { items = d.a("plugins") } } }) { r in PluginInstallPage(req: r) }
    }
}

// MARK: - store (plugins and banners)

struct ShopPage: View {
    var startTab = 0
    @State private var tab = -1
    var body: some View {
        SubPage(title: "Магазин") {
            HStack(spacing: 8) {
                chip(0, "Плагины", "puzzlepiece.extension.fill")
                chip(1, "Баннеры", "photo.fill")
                chip(2, "Стили", "paintbrush.fill")
                Spacer()
            }.padding(.horizontal, 16)
            if tab == 0 { PluginStorePage() } else if tab == 1 { BannerShopBody() } else if tab == 2 { ThemeShopBody() }
        }
        .onAppear { if tab < 0 { tab = startTab } }
    }
    private func chip(_ i: Int, _ t: String, _ icon: String) -> some View {
        Button { tab = i } label: {
            Label(t, systemImage: icon).font(.system(size: 15, weight: .semibold)).foregroundColor(tab == i ? Pal.onPrimaryContainer : Pal.onVariant)
                .padding(.horizontal, 14).frame(height: 38).background(tab == i ? Pal.primaryContainer : Pal.container).clipShape(Capsule())
        }.buttonStyle(.plain)
    }
}

struct BannerShopBody: View {
    @EnvironmentObject var st: Store
    @State private var q = ""
    @State private var items: [J] = []
    @State private var loaded = false
    @State private var pick: PhotosPickerItem? = nil
    @State private var pendingUrl = ""
    @State private var pendingTitle = ""
    @State private var askTitle = false
    @State private var busy = false
    @State private var note = ""
    @State private var unpub: J? = nil
    @State private var tick = 0

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundColor(Pal.onVariant)
                TextField("Поиск баннеров", text: $q).textInputAutocapitalization(.never).autocorrectionDisabled()
            }.padding(.horizontal, 16).frame(height: 48).glass(Capsule()).padding(.horizontal, 16)
            HStack(spacing: 10) {
                PhotosPicker(selection: $pick, matching: .images) {
                    Text(busy ? "Загрузка…" : "Опубликовать баннер").font(.system(size: 15, weight: .semibold)).foregroundColor(Pal.primary).frame(maxWidth: .infinity).frame(height: 46).overlay(Capsule().stroke(Pal.primary.opacity(0.5), lineWidth: 1.5))
                }.disabled(busy)
                Button { Task { _ = try? await API.patch("/api/profile", ["banner": ""]); await st.refresh(); note = "Баннер убран" } } label: {
                    Text("Убрать мой").font(.system(size: 15, weight: .semibold)).foregroundColor(Pal.error).frame(maxWidth: .infinity).frame(height: 46).overlay(Capsule().stroke(Pal.error.opacity(0.5), lineWidth: 1.5))
                }
            }.padding(.horizontal, 16)
            Text("Картинка PNG, JPG, WebP или GIF. «Поставить» сразу делает баннер шапкой вашего профиля.").font(.footnote).foregroundColor(Pal.onVariant).padding(.horizontal, 24)
            if !note.isEmpty { Text(note).font(.system(size: 14, weight: .semibold)).foregroundColor(Pal.primary) }
            let own = items.filter { $0.b("own") }
            if !own.isEmpty { SectionLabel("Мои публикации"); grid(own) }
            SectionLabel((q.isEmpty ? "Каталог" : "Найдено") + (items.isEmpty ? "" : " · \(items.count)"))
            if loaded && items.isEmpty { Text("Баннеров пока нет").foregroundColor(Pal.onVariant).padding(20) }
            grid(items)
        }
        .task(id: q + String(tick)) {
            if loaded { try? await Task.sleep(nanoseconds: 250_000_000) }
            let s = q.trimmingCharacters(in: .whitespaces)
            if let d = try? await API.get("/api/banners" + (s.isEmpty ? "" : "?q=" + API.enc(s))) { items = d.a("banners") }
            loaded = true
        }
        .onChange(of: pick) { it in upload(it) }
        .alert("Название баннера", isPresented: $askTitle) {
            TextField("Название", text: $pendingTitle)
            Button("Опубликовать") {
                let t = pendingTitle.trimmingCharacters(in: .whitespaces), u = pendingUrl
                guard t.count >= 2 else { note = "Название — от 2 символов"; return }
                Task { do { _ = try await API.post("/api/banners/publish", ["title": t, "url": u]); note = "Баннер опубликован"; tick += 1 } catch { note = error.localizedDescription } }
            }
            Button("Отмена", role: .cancel) {}
        }
        .confirmationDialog("Снять баннер с публикации?", isPresented: Binding(get: { unpub != nil }, set: { if !$0 { unpub = nil } }), titleVisibility: .visible) {
            Button("Снять", role: .destructive) { if let b = unpub { Task { _ = try? await API.post("/api/banners/unpublish", ["id": b.s("id")]); tick += 1 } } }
            Button("Отмена", role: .cancel) {}
        }
    }

    private func grid(_ l: [J]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(Array(l.enumerated()), id: \.offset) { _, b in
                VStack(alignment: .leading, spacing: 0) {
                    CImage(url: API.url(b.s("url"))) { i in i.resizable().scaledToFill() } placeholder: { Pal.containerHigh }
                        .frame(height: 76).frame(maxWidth: .infinity).clipped()
                    VStack(alignment: .leading, spacing: 2) {
                        Text(b.s("title")).font(.system(size: 14, weight: .bold)).foregroundColor(Pal.onSurface).lineLimit(1)
                        Text(b.s("owner") + " · \(b.i("uses")) уст.").font(.system(size: 12)).foregroundColor(Pal.onVariant).lineLimit(1)
                        HStack(spacing: 6) {
                            Button { apply(b) } label: {
                                Text("Поставить").font(.system(size: 12, weight: .semibold)).foregroundColor(Pal.onPrimaryContainer).frame(maxWidth: .infinity).frame(height: 32).background(Pal.primaryContainer).clipShape(Capsule())
                            }.buttonStyle(.plain)
                            if b.b("own") {
                                Button { unpub = b } label: { Image(systemName: "trash").font(.system(size: 14)).foregroundColor(Pal.error).frame(width: 32, height: 32) }.buttonStyle(.plain)
                            }
                        }.padding(.top, 4)
                    }.padding(.horizontal, 10).padding(.vertical, 8)
                }.background(Pal.containerHigh).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
        }.padding(.horizontal, 16)
    }

    private func apply(_ b: J) {
        Task {
            do { _ = try await API.post("/api/banners/apply", ["id": b.s("id")]); await st.refresh(); note = "Баннер установлен на ваш профиль" }
            catch { note = error.localizedDescription }
        }
    }

    private func upload(_ it: PhotosPickerItem?) {
        guard let it = it else { return }
        busy = true; note = ""
        Task {
            do {
                guard let d = try await it.loadTransferable(type: Data.self) else { throw API.Err(msg: "Не удалось прочитать файл") }
                if d.count > 8 * 1024 * 1024 { throw API.Err(msg: "Картинка больше 8 МБ") }
                pendingUrl = try await API.upload(name: "banner.jpg", data: d); pendingTitle = ""; askTitle = true
            } catch { note = error.localizedDescription }
            pick = nil; busy = false
        }
    }
}
