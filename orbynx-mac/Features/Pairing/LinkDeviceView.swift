import SwiftUI

/// "Link New Device": starts the pairing listener and a pairing session,
/// and shows the session's QR code.
///
/// The QR code appears only once `PairingListener` accepts connections, so
/// the endpoint it carries is reachable. Talks to `PairingService` for the
/// session. Leaving the screen cancels the session and stops the listener,
/// so a QR code is never valid after it is off screen.
struct LinkDeviceView: View {
    let service: PairingService
    let listener: PairingListener
    var onClose: () -> Void

    private struct Code: Equatable {
        let sessionId: UUID
        let payload: String
        let matrix: QRCodeMatrix
    }

    @State private var code: Code?
    @State private var setupError: String?
    @State private var appeared = false
    @State private var startTask: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ScrollView {
                HStack(alignment: .center, spacing: 44) {
                    instructions
                        .frame(maxWidth: 380, alignment: .leading)
                        .entrance(appeared, delay: 0.05)
                    codePanel
                        .entrance(appeared, delay: 0.15)
                }
                .padding(.horizontal, 32)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.never)
        }
        .onAppear {
            appeared = true
            if code == nil { startSession() }
        }
        .onDisappear {
            startTask?.cancel()
            startTask = nil
            service.cancelPairing()
            listener.stop()
        }
    }

    // MARK: - Top bar

    private var topBar: some View {
        HStack {
            Button {
                service.cancelPairing()
                listener.stop()
                onClose()
            } label: {
                Label("Back", systemImage: "chevron.left")
            }
            .buttonStyle(SecondaryButtonStyle())
            .keyboardShortcut(.cancelAction)
            Spacer()
        }
        .padding(.horizontal, 32)
        .padding(.top, 20)
    }

    // MARK: - Instructions

    private var instructions: some View {
        VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 12) {
                Text("LINK A NEW DEVICE")
                    .font(.system(size: 11, weight: .bold))
                    .tracking(1.4)
                    .foregroundStyle(Theme.accent)
                Text("Scan to link your\nAndroid device")
                    .font(Theme.display(30))
                    .foregroundStyle(Theme.ink)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Keep both devices on the same Wi-Fi network. Your phone connects to this Mac directly.")
                    .font(Theme.body)
                    .foregroundStyle(Theme.secondaryInk)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 16) {
                Step(number: 1, title: "Open Orbynx on your phone", detail: "Install it from Google Play if you haven't yet.")
                Step(number: 2, title: "Tap Link to Mac", detail: "Your camera opens inside the app.")
                Step(number: 3, title: "Scan this code", detail: "Then check that both devices show the same digits.")
            }

            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 22)
                Text("This code works once and expires in two minutes. It carries no secrets: private keys never leave your devices.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondaryInk)
                    .lineSpacing(2)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.subtleSurface))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.hairline))
        }
    }

    // MARK: - QR panel

    private var codePanel: some View {
        VStack(spacing: 16) {
            VStack(spacing: 18) {
                ZStack {
                    if let session = service.currentSession, let phone = session.remoteDetails, session.state != .expired, session.state != .failed {
                        // The code is used up: compare the digits instead.
                        if session.state == .paired {
                            linked(phone)
                        } else if let digits = session.verificationCode {
                            confirmation(session, phone: phone, digits: digits)
                        }
                    } else if let code {
                        QRCodeView(matrix: code.matrix)
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .blur(radius: isLive ? 0 : 10)
                            // It is white, and the message over it is light in dark palettes.
                            .opacity(isLive ? 1 : Theme.isDark ? 0.08 : 0.35)
                            .transition(.opacity.combined(with: .scale(scale: 0.96)))
                            .id(code.sessionId)
                    } else {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Theme.subtleSurface)
                    }

                    if let message = overlayMessage {
                        overlay(message)
                            .transition(.opacity.combined(with: .scale(scale: 0.95)))
                    }
                }
                .frame(width: 272, height: 272)
                .animation(.spring(response: 0.5, dampingFraction: 0.85), value: code)
                .animation(.easeInOut(duration: 0.35), value: isLive)

                statusRow
            }
            .padding(24)
            .background(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(Theme.raised)
                    .shadow(color: Theme.primary.opacity(Theme.isDark ? 0.18 : 0.10), radius: 40, y: Theme.isDark ? 0 : 18)
                    .shadow(color: Theme.shadow(0.04), radius: 2, y: 1)
            )
            .overlay(AnimatedBorder(cornerRadius: 26, active: isLive))

            sessionDetails
        }
        .frame(width: 320)
    }

    private func confirmation(_ session: PairingSession, phone: DeviceDetails, digits: String) -> some View {
        VStack(spacing: 12) {
            VStack(spacing: 3) {
                Image(systemName: phone.kind.symbol)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(Theme.accent)
                Text(phone.name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Text("\(digits.prefix(3)) \(digits.suffix(3))")
                .font(.system(size: 38, weight: .bold, design: .monospaced))
                .foregroundStyle(Theme.ink)
                .accessibilityLabel("Code: \(digits.map(String.init).joined(separator: " "))")
            if session.state == .approved {
                Text("Now confirm the code on your phone.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondaryInk)
            } else {
                Text("Does your phone show the same code?")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondaryInk)
                // An error ends the session, and the panel then shows why.
                Button("Codes Match") { _ = try? service.approvePairing(sessionId: session.sessionId) }
                    .buttonStyle(PrimaryButtonStyle())
                Button("They Don't Match") { _ = try? service.rejectPairing(sessionId: session.sessionId) }
                    .buttonStyle(SecondaryButtonStyle())
            }
        }
        .multilineTextAlignment(.center)
        .transition(.opacity)
    }

    private func linked(_ phone: DeviceDetails) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 34, weight: .medium))
                .foregroundStyle(Theme.accent)
            Text("\(phone.name) is linked")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .lineLimit(2)
            Button("Done", action: onClose)
                .buttonStyle(PrimaryButtonStyle())
                .padding(.top, 6)
        }
        .multilineTextAlignment(.center)
        .transition(.opacity)
    }

    private struct OverlayMessage: Equatable {
        let symbol: String
        let title: String
        let detail: String
        let action: String
    }

    private var overlayMessage: OverlayMessage? {
        if let setupError {
            return OverlayMessage(symbol: "wifi.exclamationmark", title: "Can't create a code", detail: setupError, action: "Try Again")
        }
        guard let session = service.currentSession, code != nil else { return nil }
        if case .failed(let error) = listener.status, !session.state.isCompleted {
            return OverlayMessage(symbol: "wifi.exclamationmark", title: "Can't receive connections", detail: error.localizedDescription, action: "Try Again")
        }
        switch session.state {
        case .expired:
            return OverlayMessage(symbol: "clock.arrow.circlepath", title: "Code expired", detail: "Codes last two minutes.", action: "New Code")
        case .failed:
            return OverlayMessage(symbol: "xmark.octagon", title: "Pairing stopped", detail: session.failure?.localizedDescription ?? "Something went wrong.", action: "New Code")
        default:
            return nil
        }
    }

    private func overlay(_ message: OverlayMessage) -> some View {
        VStack(spacing: 10) {
            Image(systemName: message.symbol)
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(Theme.accent)
            Text(message.title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.ink)
            Text(message.detail)
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondaryInk)
                .multilineTextAlignment(.center)
            Button(message.action, action: startSession)
                .buttonStyle(PrimaryButtonStyle())
                .padding(.top, 6)
        }
        .padding(20)
    }

    @ViewBuilder
    private var statusRow: some View {
        if let session = service.currentSession, code != nil, setupError == nil {
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                let remaining = max(0, session.expiresAt.timeIntervalSince(timeline.date))
                let total = session.expiresAt.timeIntervalSince(session.createdAt)
                VStack(spacing: 12) {
                    HStack {
                        WaitingIndicator(active: isLive)
                        Text(statusText(for: session))
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(Theme.ink)
                        Spacer()
                        Text(Duration.seconds(remaining.rounded(.up)).formatted(.time(pattern: .minuteSecond)))
                            .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(remaining < 20 && isLive ? Theme.warning : Theme.secondaryInk)
                            .contentTransition(.numericText(countsDown: true))
                            .opacity(isLive ? 1 : 0)
                    }
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.hairline)
                            Capsule()
                                .fill(Theme.accent)
                                .frame(width: proxy.size.width * (total > 0 ? remaining / total : 0))
                        }
                    }
                    .frame(height: 4)
                    .animation(.linear(duration: 1), value: remaining)
                    .opacity(isLive ? 1 : 0)
                }
            }
        } else {
            Color.clear.frame(height: 40)
        }
    }

    private var sessionDetails: some View {
        Group {
            if let session = service.currentSession, code != nil {
                HStack(spacing: 14) {
                    Label(String(session.sessionId.uuidString.lowercased().prefix(8)), systemImage: "number")
                    Label("\(session.endpoint.host):\(String(session.endpoint.port))", systemImage: "network")
                }
                .font(Theme.mono)
                .foregroundStyle(Theme.tertiaryInk)
                .labelStyle(CompactLabelStyle())
            }
        }
        .frame(height: 16)
    }

    // MARK: - Logic

    private var isLive: Bool {
        guard setupError == nil, let state = service.currentSession?.state else { return false }
        return !state.isCompleted
    }

    private func statusText(for session: PairingSession) -> String {
        switch session.state {
        case .waitingForDevice: listener.connectedPeer == nil ? "Waiting for your device…" : "Device connected"
        case .exchangingKeys: "Securing the connection…"
        case .verifying: session.phoneConfirmed ? "Confirmed on your phone" : "Compare the codes"
        case .approved: "Waiting for your phone…"
        case .paired: "Linked"
        case .expired: "Expired"
        case .failed: "Stopped"
        }
    }

    private func startSession() {
        startTask?.cancel()
        startTask = Task { await beginSession() }
    }

    /// Starts the listener first, then the session whose QR code points at it.
    private func beginSession() async {
        do {
            guard let host = LocalNetworkAddress.primaryIPv4() else {
                service.cancelPairing()
                code = nil
                setupError = "Connect this Mac to Wi-Fi or Ethernet, then try again."
                return
            }
            let port = try await listener.start()
            // The screen closed, or Try Again was pressed, while waiting.
            guard !Task.isCancelled else { return }
            let endpoint = try PairingEndpoint(host: host, port: port)
            let session = try service.startPairing(endpoint: endpoint)
            let payload = PairingPayload(session: session).encoded()
            let matrix = try QRCodeMatrix(content: payload)
            setupError = nil
            code = Code(sessionId: session.sessionId, payload: payload, matrix: matrix)
        } catch {
            guard !Task.isCancelled else { return }
            service.cancelPairing()
            code = nil
            setupError = error.localizedDescription
        }
    }
}

// MARK: - Pieces

private struct Step: View {
    let number: Int
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Text("\(number)")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.onAccent)
                .frame(width: 24, height: 24)
                .background(Circle().fill(Theme.accent))
                .shadow(color: Theme.primary.opacity(0.25), radius: 5, y: 2)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Theme.ink)
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.secondaryInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Three dots that ripple while the code is live.
private struct WaitingIndicator: View {
    let active: Bool

    var body: some View {
        TimelineView(.animation(paused: !active)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            HStack(spacing: 3) {
                ForEach(0..<3) { index in
                    let wave = active ? (sin(t * 5 - Double(index) * 0.8) + 1) / 2 : 0
                    Circle()
                        .fill(Theme.accent)
                        .frame(width: 5, height: 5)
                        .opacity(0.35 + 0.65 * wave)
                        .offset(y: -2 * wave)
                }
            }
        }
        .frame(width: 22)
    }
}

/// A slowly rotating gradient sheen around the QR card while it is live.
private struct AnimatedBorder: View {
    let cornerRadius: CGFloat
    let active: Bool
    @State private var angle = 0.0

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 1)
            GeometryReader { proxy in
                let side = max(proxy.size.width, proxy.size.height) * 1.5
                AngularGradient(
                    colors: [.clear, Theme.primary.opacity(0.9), Theme.secondary.opacity(0.9), Theme.highlight.opacity(0.6), .clear, .clear],
                    center: .center
                )
                .frame(width: side, height: side)
                .rotationEffect(.degrees(angle))
                .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
            }
            .mask(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(lineWidth: 1.5)
            )
            .opacity(active ? 1 : 0)
            .animation(.easeInOut(duration: 0.4), value: active)
        }
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.linear(duration: 5).repeatForever(autoreverses: false)) { angle = 360 }
        }
    }
}

private struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.font(.system(size: 10, weight: .semibold))
            configuration.title
        }
    }
}

#Preview {
    LinkDeviceView(
        service: PairingService(
            deviceStore: try! TrustedDeviceStore(container: TrustedDeviceStore.makeContainer(inMemory: true)),
            localPublicKey: DeviceIdentity.generate().publicKeyData
        ),
        listener: PairingListener { _ in },
        onClose: {}
    )
        .frame(width: 1000, height: 660)
        .background(.white)
}
