import SwiftUI

struct LoginView: View {
    @EnvironmentObject var st: Store
    @State private var email = ""
    @State private var code = ""
    @State private var sent = false
    @State private var busy = false
    @State private var error = ""

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            ZStack {
                RoundedRectangle(cornerRadius: 26).fill(Color.brand).frame(width: 92, height: 92)
                Text("h").font(.system(size: 54, weight: .heavy)).foregroundColor(.white)
            }
            Text("hitchat").font(.largeTitle.bold())
            Text(sent ? "Введите код из письма" : "Войдите по почте").foregroundColor(.secondary)

            VStack(spacing: 12) {
                TextField("Почта", text: $email)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .keyboardType(.emailAddress).textContentType(.emailAddress)
                    .padding(14).background(Color(.secondarySystemBackground)).cornerRadius(14)
                    .disabled(sent)
                if sent {
                    TextField("Код", text: $code)
                        .keyboardType(.numberPad).textContentType(.oneTimeCode)
                        .padding(14).background(Color(.secondarySystemBackground)).cornerRadius(14)
                }
            }.padding(.horizontal, 28)

            if !error.isEmpty { Text(error).foregroundColor(.red).font(.footnote).multilineTextAlignment(.center).padding(.horizontal, 28) }

            Button(action: go) {
                Text(busy ? "Подождите…" : (sent ? "Войти" : "Получить код"))
                    .font(.headline).frame(maxWidth: .infinity).padding(14)
                    .background(Color.brand).foregroundColor(.white).cornerRadius(16)
            }
            .disabled(busy || email.isEmpty || (sent && code.isEmpty))
            .padding(.horizontal, 28)

            if sent {
                Button("Другая почта") { sent = false; code = ""; error = "" }.font(.footnote)
            }
            Spacer()
            Spacer()
        }
    }

    private func go() {
        busy = true; error = ""
        Task {
            do {
                if !sent {
                    _ = try await API.post("/api/auth/email/send", ["email": email.trimmingCharacters(in: .whitespaces)])
                    sent = true
                } else {
                    _ = try await API.post("/api/auth/email/verify", ["email": email.trimmingCharacters(in: .whitespaces), "code": code])
                    await st.refresh()
                    if st.loggedIn == true { st.start() } else { error = "Не удалось войти, попробуйте ещё раз" }
                }
            } catch { self.error = error.localizedDescription }
            busy = false
        }
    }
}
