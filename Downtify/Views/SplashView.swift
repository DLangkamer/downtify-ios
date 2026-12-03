import SwiftUI

/// Animação de abertura: continua exatamente a tela de lançamento do sistema (fundo preto + logo no centro),
/// anima as barrinhas e some com um fade. Assim não existe "piscada" branca entre uma e outra.
struct SplashView: View {
    @State private var visible = true
    @State private var pulse = false
    @State private var leaving = false

    var body: some View {
        if visible {
            ZStack {
                Color.black.ignoresSafeArea()
                ZStack {
                    Image("LaunchLogo")
                        .resizable()
                        .frame(width: 120, height: 120)
                        .scaleEffect(leaving ? 1.35 : (pulse ? 1.04 : 1.0))
                        .shadow(color: Theme.accent.opacity(pulse ? 0.45 : 0.15), radius: pulse ? 26 : 8)
                    HStack(alignment: .bottom, spacing: 5) {
                        ForEach(0..<4, id: \.self) { i in
                            Capsule()
                                .fill(Theme.accent)
                                .frame(width: 5, height: pulse ? [22, 34, 16, 28][i] : [10, 14, 24, 12][i])
                                .animation(.easeInOut(duration: 0.45).repeatForever(autoreverses: true).delay(Double(i) * 0.09), value: pulse)
                        }
                    }
                    .frame(height: 36)
                    .offset(y: 110)          // fora do centro, para o logo ficar exatamente onde estava na tela de lançamento
                    .opacity(leaving ? 0 : 1)
                }
            }
            .opacity(leaving ? 0 : 1)
            .task {
                pulse = true
                try? await Task.sleep(nanoseconds: 1_100_000_000)
                withAnimation(.easeIn(duration: 0.45)) { leaving = true }
                try? await Task.sleep(nanoseconds: 500_000_000)
                visible = false
            }
        }
    }
}
