import SwiftUI

// MARK: - sign-up: consent -> name -> username -> greeting (like Android's SignupFlow)

private let trKeys: [String] = "абвгдеёжзийклмнопрстуфхцчшщыэюя".map { String($0) }
private let trVals: [String] = ["a", "b", "v", "g", "d", "e", "e", "zh", "z", "i", "y", "k", "l", "m", "n", "o", "p", "r", "s", "t", "u", "f", "h", "c", "ch", "sh", "sch", "y", "e", "yu", "ya"]
private let trMap: [String: String] = Dictionary(uniqueKeysWithValues: zip(trKeys, trVals))

private func slug(_ name: String) -> String {
    let mapped: String = name.lowercased().map { (ch: Character) -> String in trMap[String(ch)] ?? String(ch) }.joined()
    var s = String(mapped.filter { (ch: Character) -> Bool in (ch >= "a" && ch <= "z") || (ch >= "0" && ch <= "9") || ch == "_" })
    if s.count < 5 { s += String(String(Int.random(in: 10000...99999)).prefix(5 - s.count + 2)) }
    return String(s.prefix(20))
}

struct SignupFlow: View {
    @EnvironmentObject var st: Store
    var onDone: () -> Void
    @State private var step = 0
    @State private var agree = false
    @State private var name = ""
    @State private var uname = ""
    @State private var err = ""
    @State private var busy = false
    @State private var greeting = false
    @FocusState private var focus: Bool

    var body: some View {
        if greeting { GreetingScreen(name: name.isEmpty ? st.me.s("name") : name, onDone: onDone) }
        else {
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    ForEach(0..<3, id: \.self) { i in
                        Capsule().fill(i <= step ? Pal.primary : Pal.containerHigh).frame(height: 5).animation(.easeOut(duration: 0.35), value: step)
                    }
                }.padding(.horizontal, 22).padding(.top, 14).padding(.bottom, 18)
                ScrollView {
                    VStack(spacing: 10) {
                        switch step {
                        case 0: consent
                        case 1: nameStep
                        default: usernameStep
                        }
                        if !err.isEmpty && step != 2 { Text(err).foregroundColor(Pal.error).multilineTextAlignment(.center).padding(.top, 6) }
                    }.padding(.horizontal, 22).frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
                Button { next() } label: {
                    Text(step == 2 ? "Готово" : "Продолжить").font(.system(size: 17, weight: .bold)).foregroundColor(Pal.onPrimary)
                        .frame(maxWidth: .infinity).frame(height: 54).background(Pal.primary.opacity(canNext ? 1 : 0.4)).clipShape(Capsule())
                }.disabled(!canNext || busy).padding(.horizontal, 22).padding(.vertical, 12)
                if step > 0 { Button("Назад") { step -= 1; err = "" }.foregroundColor(Pal.onVariant).padding(.bottom, 8) }
            }
            .background(PageBackground())
            .onAppear { let n = st.me.s("name"); if name.isEmpty && n != "Пользователь" { name = n } }
        }
    }

    private var canNext: Bool {
        switch step { case 0: return agree; case 1: return !name.trimmingCharacters(in: .whitespaces).isEmpty; default: return uname.count >= 5 }
    }

    private var consent: some View {
        VStack(spacing: 14) {
            Image(systemName: "checkmark.shield.fill").font(.system(size: 34)).foregroundColor(Pal.primary).frame(width: 72, height: 72).background(Pal.primaryContainer).clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous)).padding(.top, 24)
            Text("Прежде чем начать").font(.system(size: 26, weight: .heavy)).foregroundColor(Pal.onSurface)
            Text("Для регистрации нужно согласиться с обработкой персональных данных и политикой конфиденциальности.").foregroundColor(Pal.onVariant).multilineTextAlignment(.center)
            ForEach([("Политика конфиденциальности", "/privacy.html"), ("Согласие на обработку персональных данных", "/terms.html")], id: \.1) { t, p in
                Link(destination: API.url(p) ?? API.base) {
                    HStack { Text(t).font(.system(size: 16, weight: .semibold)).foregroundColor(Pal.onSurface); Spacer(); Image(systemName: "chevron.right").foregroundColor(Pal.onVariant) }
                        .padding(16).background(Pal.container).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
            }
            Button { agree.toggle() } label: {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: agree ? "checkmark.square.fill" : "square").font(.system(size: 24)).foregroundColor(agree ? Pal.primary : Pal.onVariant)
                    Text("Я принимаю политику конфиденциальности и даю согласие на обработку персональных данных").font(.system(size: 14)).foregroundColor(Pal.onSurface).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }.padding(.vertical, 6)
            }.buttonStyle(.plain)
        }
    }

    private var nameStep: some View {
        VStack(spacing: 10) {
            Text("Как вас зовут?").font(.system(size: 26, weight: .heavy)).foregroundColor(Pal.onSurface).padding(.top, 40)
            Text("Так вас будут видеть друзья.").foregroundColor(Pal.onVariant)
            TextField("Ваше имя", text: $name).focused($focus).font(.system(size: 18)).padding(.horizontal, 18).frame(height: 56).background(Pal.container).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous)).padding(.top, 16)
                .onChange(of: name) { v in if v.count > 50 { name = String(v.prefix(50)) }; err = "" }
        }.onAppear { focus = true }
    }

    private var usernameStep: some View {
        VStack(spacing: 10) {
            Text("Придумайте username").font(.system(size: 26, weight: .heavy)).foregroundColor(Pal.onSurface).padding(.top, 40)
            Text("По нему вас смогут найти в hitchat. 5–24 латинские буквы, цифры или _").foregroundColor(Pal.onVariant).multilineTextAlignment(.center)
            HStack(spacing: 4) {
                Text("@").foregroundColor(Pal.onVariant)
                TextField("username", text: $uname).focused($focus).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.asciiCapable)
            }.font(.system(size: 18)).padding(.horizontal, 18).frame(height: 56).background(Pal.container).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous)).padding(.top, 16)
                .onChange(of: uname) { v in
                    let f = String(v.lowercased().filter { ($0 >= "a" && $0 <= "z") || ($0 >= "0" && $0 <= "9") || $0 == "_" }.prefix(24))
                    if f != v { uname = f }; err = ""
                }
            if !err.isEmpty { Text(err).foregroundColor(Pal.error).font(.footnote) }
            Button("Предложить вариант") { uname = slug(name.isEmpty ? "user" : name) }.font(.system(size: 15, weight: .semibold))
        }.onAppear { if uname.isEmpty { uname = slug(name.isEmpty ? "user" : name) }; focus = true }
    }

    private func next() {
        switch step {
        case 0: step = 1
        case 1:
            busy = true
            Task {
                do { _ = try await API.patch("/api/profile", ["name": name.trimmingCharacters(in: .whitespaces)]); step = 2; err = "" } catch { err = error.localizedDescription }
                busy = false
            }
        default:
            busy = true
            Task {
                do { _ = try await API.post("/api/profile/username", ["username": uname, "consent": true]); await st.refresh(); greeting = true }
                catch { err = error.localizedDescription }
                busy = false
            }
        }
    }
}

/// A calm "welcome" after sign-up: avatar with a check, the name, one line.
struct GreetingScreen: View {
    @EnvironmentObject var st: Store
    let name: String
    let onDone: () -> Void
    @State private var a = false
    @State private var t1 = false
    @State private var t2 = false
    @State private var t3 = false

    var body: some View {
        ZStack {
            PageBackground()
            RadialGradient(colors: [Pal.primary.opacity(0.30), .clear], center: .init(x: 0.5, y: 0.38), startRadius: 0, endRadius: 420).ignoresSafeArea()
            VStack(spacing: 8) {
                ZStack(alignment: .bottomTrailing) {
                    AvatarView(url: st.me.s("avatar"), initials: initialsOf(name), color: st.me.s("color"), size: 118)
                        .padding(4).background(Pal.primaryContainer, in: Circle()).overlay(Circle().stroke(Pal.primary, lineWidth: 3)).shadow(color: .black.opacity(0.15), radius: 12, y: 6)
                    Image(systemName: "checkmark").font(.system(size: 20, weight: .bold)).foregroundColor(.white).frame(width: 40, height: 40).background(Color(hex: "22C55E")).clipShape(Circle())
                }
                .scaleEffect(a ? 1 : 0.3).opacity(a ? 1 : 0).padding(.bottom, 14)
                Text("Добро пожаловать,").font(.system(size: 22, weight: .semibold)).foregroundColor(Pal.onSurface).opacity(t1 ? 1 : 0).offset(y: t1 ? 0 : 30)
                Text(name).font(.system(size: 44, weight: .black)).foregroundColor(Pal.primary).multilineTextAlignment(.center).minimumScaleFactor(0.4).lineLimit(4).fixedSize(horizontal: false, vertical: true)
                    .scaleEffect(t2 ? 1 : 0.6).opacity(t2 ? 1 : 0)
                Text("Всё готово. Приятного общения!").font(.system(size: 17)).foregroundColor(Pal.onVariant).opacity(t3 ? 1 : 0).offset(y: t3 ? 0 : 24).padding(.top, 4)
            }.padding(24)
        }
        .onAppear {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.5)) { a = true }
            withAnimation(.easeOut(duration: 0.6).delay(0.5)) { t1 = true }
            withAnimation(.spring(response: 0.5, dampingFraction: 0.6).delay(0.75)) { t2 = true }
            withAnimation(.easeOut(duration: 0.6).delay(1.25)) { t3 = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { onDone() }
        }
    }
}

// MARK: - language

private let languages: [(String, String)] = [("system", "Как в телефоне"), ("ru", "Русский"), ("en", "English")]

struct LanguagePage: View {
    @AppStorage("pref.lang") private var lang = "system"
    var body: some View {
        SubPage(title: "Язык") {
            SectionCard {
                ForEach(languages, id: \.0) { c, n in
                    Button { lang = c } label: {
                        HStack {
                            Text(n).font(.system(size: 17, weight: lang == c ? .bold : .regular)).foregroundColor(Pal.onSurface)
                            Spacer()
                            if lang == c { Image(systemName: "checkmark").foregroundColor(Pal.primary) }
                        }.padding(.horizontal, 18).padding(.vertical, 15).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
            Text("Язык интерфейса. По умолчанию используется язык телефона.").font(.footnote).foregroundColor(Pal.onVariant).padding(.horizontal, 24)
        }
    }
}

extension Locale {
    static var appChoice: Locale {
        let l = UserDefaults.standard.string(forKey: "pref.lang") ?? "system"
        return l == "system" ? .autoupdatingCurrent : Locale(identifier: l)
    }
}

// MARK: - sign-in methods

struct LoginMethodsPage: View {
    @State private var j: J? = nil
    var body: some View {
        SubPage(title: "Способы входа") {
            if let o = j {
                SectionCard {
                    row("Google", o.s("email").isEmpty ? (o.b("google") ? "Привязан" : "") : o.s("email"), "person.crop.circle")
                    row("Яндекс", o.s("yandex"), "globe")
                    row("Почта", o.s("emailLogin"), "envelope")
                }
                Text("Отвязать способ входа можно на сайте hitchat.fun → Настройки → Способы входа.").font(.footnote).foregroundColor(Pal.onVariant).padding(.horizontal, 24)
            } else { ProgressView().padding(40) }
        }.task { j = (try? await API.get("/api/account/links")) ?? [:] }
    }
    private func row(_ t: String, _ v: String, _ icon: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 22)).foregroundColor(v.isEmpty ? Pal.onVariant : Pal.primary).frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(t).font(.system(size: 17, weight: .semibold)).foregroundColor(Pal.onSurface)
                Text(v.isEmpty ? "Не привязан" : v).font(.system(size: 13)).foregroundColor(Pal.onVariant).lineLimit(1)
            }
            Spacer()
            if !v.isEmpty { Image(systemName: "checkmark.circle.fill").foregroundColor(Color(hex: "22C55E")) }
        }.padding(.horizontal, 16).padding(.vertical, 12)
    }
}

// MARK: - streak ("огонёк")

struct StreakRequestBar: View {
    let mine: Bool
    let name: String
    var onAccept: () -> Void
    var onDecline: () -> Void
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "flame.fill").font(.system(size: 26)).foregroundColor(Color(hex: "F59A23"))
            VStack(alignment: .leading, spacing: 2) {
                Text(mine ? "Запрос огонька отправлен" : "Начать огонёк с \(name)?").font(.system(size: 14, weight: .semibold)).foregroundColor(Pal.onSurface)
                Text(mine ? "Ждём ответа собеседника" : "Пишите друг другу каждый день и получайте награду").font(.system(size: 12)).foregroundColor(Pal.onVariant)
            }
            Spacer(minLength: 0)
            if mine { Button("Отменить") { onDecline() }.font(.system(size: 14, weight: .semibold)) }
            else {
                Button("Нет") { onDecline() }.font(.system(size: 14, weight: .bold)).foregroundColor(Pal.onVariant)
                Button { onAccept() } label: { Text("Да").font(.system(size: 14, weight: .bold)).foregroundColor(Pal.onPrimary).padding(.horizontal, 18).frame(height: 34).background(Pal.primary).clipShape(Capsule()) }
            }
        }.padding(.horizontal, 14).padding(.vertical, 10).glass(RoundedRectangle(cornerRadius: 22, style: .continuous)).padding(.horizontal, 10).padding(.vertical, 4)
    }
}
