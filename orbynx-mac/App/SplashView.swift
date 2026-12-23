import SwiftUI

/// The launch animation: the core grows in, the orbits draw themselves,
/// then the wordmark settles. Calls `onFinished` when it is done.
struct SplashView: View {
    var onFinished: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var coreScale: CGFloat = 0.3
    @State private var coreOpacity = 0.0
    @State private var orbitProgress: CGFloat = 0
    @State private var wordmarkVisible = false
    @State private var taglineVisible = false
    @State private var auraPulse = false

    var body: some View {
        ZStack {
            Backdrop()

            // Soft colored aura behind the mark.
            Circle()
                .fill(RadialGradient(
                    colors: [Theme.primary.opacity(Theme.isDark ? 0.2 : 0.10), Theme.secondary.opacity(Theme.isDark ? 0.08 : 0.04), .clear],
                    center: .center,
                    startRadius: 0,
                    endRadius: 260
                ))
                .frame(width: 520, height: 520)
                .scaleEffect(auraPulse ? 1.08 : 0.92)
                .opacity(coreOpacity)
                .offset(y: -40)

            VStack(spacing: 34) {
                OrbitMark(size: 176, orbitProgress: orbitProgress, coreScale: coreScale)
                    .opacity(coreOpacity)

                VStack(spacing: 10) {
                    Text("Orbynx")
                        .font(.system(size: 40, weight: .semibold))
                        .tracking(wordmarkVisible ? 0.5 : 10)
                        .foregroundStyle(Theme.ink)
                        .opacity(wordmarkVisible ? 1 : 0)
                        .offset(y: wordmarkVisible ? 0 : 14)
                        .blur(radius: wordmarkVisible ? 0 : 6)

                    Text("Your devices, in one orbit.")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.secondaryInk)
                        .opacity(taglineVisible ? 1 : 0)
                        .offset(y: taglineVisible ? 0 : 8)
                }
            }
        }
        .ignoresSafeArea()
        .task { await run() }
    }

    private func run() async {
        if reduceMotion {
            coreScale = 1; coreOpacity = 1; orbitProgress = 1
            wordmarkVisible = true; taglineVisible = true
            try? await Task.sleep(for: .milliseconds(700))
            onFinished()
            return
        }

        withAnimation(.spring(response: 0.7, dampingFraction: 0.62)) {
            coreScale = 1
            coreOpacity = 1
        }
        withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true)) {
            auraPulse = true
        }
        try? await Task.sleep(for: .milliseconds(150))
        withAnimation(.easeInOut(duration: 1.0)) { orbitProgress = 1 }
        try? await Task.sleep(for: .milliseconds(450))
        withAnimation(.spring(response: 0.8, dampingFraction: 0.85)) { wordmarkVisible = true }
        try? await Task.sleep(for: .milliseconds(300))
        withAnimation(.easeOut(duration: 0.6)) { taglineVisible = true }
        try? await Task.sleep(for: .milliseconds(1300))
        onFinished()
    }
}

#Preview {
    SplashView(onFinished: {})
        .frame(width: 900, height: 620)
}
