import SwiftUI
import AuthenticationServices

/// Opens the site's Yandex sign-in in a system browser sheet and returns the one-time code from hitchat://auth?code=...
@MainActor
final class WebAuth: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }.first { $0.isKeyWindow } ?? ASPresentationAnchor()
    }

    func yandex() async throws -> String { try await web("https://hitchat.fun/api/auth/yandex/start?app=1") }
    func google() async throws -> String { try await web("https://hitchat.fun/app-google.html") }

    private func web(_ address: String) async throws -> String {
        guard let url = URL(string: address) else { throw API.Err(msg: "Ошибка адреса") }
        return try await withCheckedThrowingContinuation { cont in
            let s = ASWebAuthenticationSession(url: url, callbackURLScheme: "hitchat") { cb, err in
                if let cb = cb {
                    let items = URLComponents(url: cb, resolvingAgainstBaseURL: false)?.queryItems ?? []
                    if let c = items.first(where: { $0.name == "code" })?.value, !c.isEmpty {
                        cont.resume(returning: c)
                    } else {
                        cont.resume(throwing: API.Err(msg: items.first(where: { $0.name == "error" })?.value ?? "Не удалось войти через Яндекс"))
                    }
                } else {
                    cont.resume(throwing: err ?? API.Err(msg: "Вход отменён"))
                }
            }
            s.presentationContextProvider = self
            s.prefersEphemeralWebBrowserSession = false
            self.session = s
            if !s.start() { cont.resume(throwing: API.Err(msg: "Не удалось открыть окно входа")) }
        }
    }
}

struct LoginView: View {
    @EnvironmentObject var st: Store
    @State private var email = ""
    @State private var code = ""
    @State private var step = 0
    @State private var busy = false
    @State private var error = ""
    @State private var wait = 0
    @State private var yandex = true
    @State private var webAuth = WebAuth()
    @FocusState private var focus: Bool
    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Spacer().frame(height: 48)
                LogoView(size: 92)
                Text("Войти в hitchat").font(.system(size: 30, weight: .bold)).foregroundColor(Pal.onSurface).padding(.top, 22)
                Text(step == 0 ? "Введите почту — пришлём код" : "Мы отправили код на \(email.trimmingCharacters(in: .whitespaces))")
                    .font(.system(size: 16)).foregroundColor(Pal.onVariant).multilineTextAlignment(.center).padding(.top, 6).padding(.horizontal, 24)
                Spacer().frame(height: 26)

                if step == 0 {
                    field("Электронная почта", text: $email, kb: .emailAddress)
                    primary(busy ? "Отправляем…" : "Продолжить", enabled: !busy) { send() }
                    Text("или").foregroundColor(Pal.onVariant).padding(.vertical, 16)
                    outlined("Войти через Google") { webLogin(google: true) }
                    if yandex { outlined("Войти через Яндекс") { webLogin(google: false) }.padding(.top, 10) }
                } else {
                    field("Код из письма", text: $code, kb: .numberPad)
                        .onChange(of: code) { v in
                            let d = String(v.filter { $0.isNumber }.prefix(6)); if d != v { code = d }
                            if d.count == 6 && !busy { verify(d) }
                        }
                    primary(busy ? "Проверяем…" : "Подтвердить", enabled: code.count == 6 && !busy) { verify(code) }
                    Button(wait > 0 ? "Отправить ещё раз через \(wait) с" : "Отправить код ещё раз") { send() }
                        .disabled(wait > 0 || busy).padding(.top, 10)
                    Button("Изменить адрес") { step = 0; code = ""; error = "" }.padding(.top, 2)
                }

                if !error.isEmpty {
                    Text(error).foregroundColor(Pal.error).multilineTextAlignment(.center).padding(.top, 14).padding(.horizontal, 24)
                }
                Spacer().frame(height: 24)
                Text("Продолжая, вы принимаете").font(.system(size: 12)).foregroundColor(Pal.onVariant)
                Link("Политику конфиденциальности", destination: URL(string: "https://hitchat.fun/privacy.html")!).font(.system(size: 12)).padding(.top, 2)
                Link("Согласие на обработку данных", destination: URL(string: "https://hitchat.fun/terms.html")!).font(.system(size: 12)).padding(.top, 2)
            }
            .padding(.horizontal, 24).padding(.bottom, 30)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(ZStack { Pal.surface; RadialGradient(colors: [Pal.primary.opacity(0.14), .clear], center: .init(x: 0.5, y: 0.2), startRadius: 0, endRadius: 420) }.ignoresSafeArea())
        .onReceive(tick) { _ in if wait > 0 { wait -= 1 } }
        .task { if let c = try? await API.get("/api/config") { yandex = c.b("yandex") } }
    }

    private func field(_ title: String, text: Binding<String>, kb: UIKeyboardType) -> some View {
        TextField(title, text: text)
            .keyboardType(kb).textInputAutocapitalization(.never).autocorrectionDisabled()
            .focused($focus).font(.system(size: 17))
            .padding(.horizontal, 16).frame(height: 56)
            .background(RoundedRectangle(cornerRadius: 14).stroke(error.isEmpty ? Pal.outline : Pal.error, lineWidth: 1.5))
            .padding(.bottom, 12)
    }

    private func primary(_ t: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(t).font(.system(size: 17, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 52)
                .background(enabled ? Pal.primary : Pal.primary.opacity(0.4)).foregroundColor(Pal.onPrimary).clipShape(Capsule())
        }.disabled(!enabled).buttonStyle(BounceStyle())
    }

    private func outlined(_ t: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(t).font(.system(size: 17, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 52)
                .overlay(Capsule().stroke(Pal.outline, lineWidth: 1.5)).foregroundColor(Pal.primary)
        }.disabled(busy).buttonStyle(BounceStyle())
    }

    private func send() {
        let e = email.trimmingCharacters(in: .whitespaces)
        guard e.range(of: "^[^\\s@]+@[^\\s@]+\\.[^\\s@]{2,}$", options: .regularExpression) != nil else { error = "Введите корректный адрес почты"; return }
        busy = true; error = ""
        Task {
            do { _ = try await API.post("/api/auth/email/send", ["email": e]); step = 1; wait = 60 }
            catch let x as API.Err where x.status == 429 { step = 1; wait = 30 }
            catch let x as API.Err where x.status == 502 { error = "Сервер сейчас не может отправить письмо. Войдите через Яндекс" }
            catch { self.error = error.localizedDescription }
            busy = false
        }
    }

    private func verify(_ c: String) {
        busy = true; error = ""
        Task {
            do {
                _ = try await API.post("/api/auth/email/verify", ["email": email.trimmingCharacters(in: .whitespaces), "code": c])
                await finish()
            } catch { self.error = error.localizedDescription; code = "" }
            busy = false
        }
    }

    private func webLogin(google: Bool) {
        busy = true; error = ""
        Task {
            do {
                let c = google ? try await webAuth.google() : try await webAuth.yandex()
                _ = try await API.post("/api/auth/app-exchange", ["code": c])
                await finish()
            } catch let e as ASWebAuthenticationSessionError where e.code == .canceledLogin {
            } catch { self.error = error.localizedDescription }
            busy = false
        }
    }

    private func finish() async {
        await st.refresh()
        if st.loggedIn == true { st.start() } else { error = "Не удалось войти, попробуйте ещё раз" }
    }
}
