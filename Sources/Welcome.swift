import SwiftUI

private let welcomeWords = ["Добро пожаловать", "Welcome", "Willkommen", "Bienvenue", "Bienvenido", "Benvenuto", "Bem-vindo", "欢迎", "ようこそ", "환영합니다", "Ласкаво просимо", "Witamy", "Hoş geldiniz", "مرحبا"]

/// Messenger-style first screen: logo, "Welcome" in many languages, a big "Начать общение" at the bottom (like Android).
struct WelcomeScreen: View {
    var onStart: () -> Void
    @State private var idx = 0
    @State private var logo = false
    @State private var sub = false
    @State private var btn = false
    @State private var pulse = false
    @State private var bob = false

    var body: some View {
        ZStack {
            PageBackground()
            VStack(spacing: 0) {
                Spacer()
                ZStack {
                    Circle().stroke(Pal.primary.opacity(0.35), lineWidth: 3).frame(width: 150, height: 150)
                        .scaleEffect(pulse ? 1.6 : 0.85).opacity(pulse ? 0 : 1)
                    LogoView(size: 128)
                }
                .offset(y: bob ? -9 : 9)
                .scaleEffect(logo ? 1 : 0.4).rotationEffect(.degrees(logo ? 0 : -14)).opacity(logo ? 1 : 0)
                Spacer().frame(height: 32)
                ZStack {
                    Text(welcomeWords[idx]).font(.system(size: 34, weight: .heavy)).foregroundColor(Pal.onSurface).multilineTextAlignment(.center)
                        .id(idx).transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .move(edge: .top).combined(with: .opacity)))
                }.frame(height: 44).clipped().opacity(sub ? 1 : 0)
                Text("Быстрый и красивый мессенджер: чаты, звонки, стикеры и подарки")
                    .font(.system(size: 16)).foregroundColor(Pal.onVariant).multilineTextAlignment(.center).padding(.horizontal, 12).padding(.top, 12)
                    .opacity(sub ? 1 : 0).offset(y: sub ? 0 : 40)
                Spacer()
                Button(action: onStart) {
                    HStack(spacing: 10) {
                        Text("Начать общение").font(.system(size: 17, weight: .bold))
                        Image(systemName: "arrow.right").font(.system(size: 17, weight: .bold))
                    }.foregroundColor(Pal.onPrimary).frame(maxWidth: .infinity).frame(height: 58).background(Pal.primary).clipShape(Capsule())
                }.buttonStyle(BounceStyle())
                .offset(y: btn ? 0 : 160).opacity(btn ? 1 : 0)
            }.padding(.horizontal, 24).padding(.vertical, 20)
        }
        .onAppear {
            withAnimation(.spring(response: 0.7, dampingFraction: 0.5)) { logo = true }
            withAnimation(.easeOut(duration: 0.7).delay(0.55)) { sub = true }
            withAnimation(.spring(response: 0.5, dampingFraction: 0.7).delay(0.95)) { btn = true }
            withAnimation(.easeOut(duration: 2.8).repeatForever(autoreverses: false)) { pulse = true }
            withAnimation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true)) { bob = true }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_300_000_000)
                withAnimation(.easeInOut(duration: 0.45)) { idx = (idx + 1) % welcomeWords.count }
            }
        }
    }
}
