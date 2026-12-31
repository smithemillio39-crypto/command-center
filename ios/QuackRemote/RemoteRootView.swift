import SwiftUI
import UIKit

// MARK: - Connect screen

struct RemoteRootView: View {
    @AppStorage("quackremote.url") private var savedURL = ""
    @AppStorage("quackremote.token") private var savedToken = ""

    @State private var address = ""
    @State private var token = ""
    @State private var client: RemoteClient?
    @State private var formError: String?
    @State private var loaded = false

    var body: some View {
        ZStack {
            if let client {
                LiveDesktopView(client: client) {
                    client.stop()
                    self.client = nil
                }
            } else {
                connectScreen
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            address = savedURL.isEmpty
                ? "https://desktop-ej8ldgc.tail94b24c.ts.net:8443"
                : savedURL
            token = savedToken
        }
    }

    private var connectScreen: some View {
        ZStack {
            QuackBackdrop()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 10) {
                        Image(systemName: "bird.fill")
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(QuackTheme.mint)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Professor Quack")
                                .font(.system(size: 24, weight: .bold))
                                .foregroundStyle(QuackTheme.text)
                            Text("Remote Desktop")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(QuackTheme.violet)
                        }
                    }
                    .padding(.top, 24)

                    Text("See and use your PC from this phone. It works on any Wi-Fi when Tailscale is on for both devices.")
                        .font(.system(size: 14))
                        .foregroundStyle(QuackTheme.muted)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Tailscale HTTPS address")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(QuackTheme.text)
                        TextField("https://my-pc.my-tailnet.ts.net:8443", text: $address)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .textContentType(.URL)
                            .padding(12)
                            .glassButton()
                            .foregroundStyle(QuackTheme.text)

                        Text("Pairing token")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(QuackTheme.text)
                            .padding(.top, 4)
                        TextField("Token from the PC agent", text: $token)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(12)
                            .glassButton()
                            .foregroundStyle(QuackTheme.text)

                        if let formError {
                            Text(formError)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(Color.red.opacity(0.95))
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Button(action: connect) {
                            Text("Connect")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                        }
                        .glassButton(tint: QuackTheme.violet, active: true)
                        .padding(.top, 6)
                    }
                    .padding(14)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(QuackTheme.panel.opacity(0.75))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(QuackTheme.violet.opacity(0.25), lineWidth: 1)
                    )

                    VStack(alignment: .leading, spacing: 6) {
                        Label("Tailscale on for the PC and the iPhone", systemImage: "checkmark.shield")
                        Label("The PC agent running on the laptop", systemImage: "desktopcomputer")
                        Label("Address and token saved on this phone", systemImage: "key")
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(QuackTheme.muted)
                    .padding(.horizontal, 4)
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
        }
    }

    private func connect() {
        let raw = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: raw),
              url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(),
              host.hasSuffix(".ts.net"),
              url.user == nil, url.password == nil else {
            formError = "Enter the HTTPS .ts.net address from Tailscale."
            return
        }
        let cleanToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanToken.isEmpty else {
            formError = "Enter the pairing token from the PC agent."
            return
        }
        formError = nil
        savedURL = raw
        savedToken = cleanToken
        client = RemoteClient(baseURL: url, token: cleanToken)
    }
}

// MARK: - Live Desktop

enum ControlMode: String, CaseIterable {
    case keyboard = "Keyboard"
    case pad = "Pad"
    case keys = "Keys"
}

struct LiveDesktopView: View {
    @ObservedObject var client: RemoteClient
    var onDisconnect: () -> Void

    @State private var mode: ControlMode = .pad
    @State private var typed = ""
    @State private var scrollSpeed = 1.0
    @State private var sendPercent = 100.0
    @State private var heldVks: Set<Int> = []
    @State private var fullscreen = false
    @FocusState private var typing: Bool

    private var sensitivity: Double { 0.6 + 1.1 * (sendPercent / 100.0) }

    var body: some View {
        GeometryReader { proxy in
            let landscape = proxy.size.width > proxy.size.height
            ZStack {
                QuackTheme.ink.ignoresSafeArea()

                if fullscreen {
                    screenArea
                        .ignoresSafeArea()

                    VStack {
                        HStack {
                            Spacer()
                            Button(action: exitFullscreen) {
                                Image(systemName: "arrow.down.right.and.arrow.up.left")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(QuackTheme.text)
                                    .frame(width: 38, height: 38)
                                    .glassButton()
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Exit full screen")
                        }
                        Spacer()
                    }
                    .padding(12)
                } else {
                    VStack(spacing: 0) {
                        topBar
                            .padding(.horizontal, 10)
                            .padding(.top, 6)
                            .padding(.bottom, 4)

                        if landscape {
                            HStack(spacing: 8) {
                                screenArea
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                                controlPanel(compact: true)
                                    .frame(width: 290)
                            }
                            .padding(.horizontal, 10)
                            .padding(.bottom, 6)
                        } else {
                            screenArea
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .padding(.horizontal, 10)
                            controlPanel(compact: false)
                                .padding(.horizontal, 10)
                                .padding(.top, 6)
                                .padding(.bottom, 8)
                        }
                    }
                }

                HardwareKeyCapture(onDown: keyDown, onUp: keyUp)
                    .frame(width: 1, height: 1)
                    .opacity(0.02)
                    .allowsHitTesting(false)
            }
        }
        .statusBarHidden(true)
        .persistentSystemOverlays(.hidden)
        .preferredColorScheme(.dark)
        .onAppear {
            let hardware = HardwareInput.shared
            hardware.sensitivity = sensitivity
            hardware.onMoveRel = { dx, dy in client.sendMoveRel(dx: dx, dy: dy) }
            hardware.onMouseButton = { button, down in
                if down {
                    client.sendDown(button: button)
                } else {
                    client.sendUp(button: button)
                }
            }
            hardware.onKeyDown = { usage in keyDown(usage, nil) }
            hardware.onKeyUp = { usage in keyUp(usage) }
            hardware.start()
            client.start()
        }
        .onDisappear {
            HardwareInput.shared.stop()
            client.stop()
        }
        .onChange(of: scrollSpeed) { _, value in client.scrollSpeed = value }
        .onChange(of: sendPercent) { _, value in
            client.sendPercent = value
            HardwareInput.shared.sensitivity = sensitivity
        }
    }

    // MARK: top toolbar

    private var topBar: some View {
        HStack(spacing: 8) {
            Button(action: onDisconnect) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(QuackTheme.text)
                    .frame(width: 32, height: 32)
                    .glassButton()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close Live Desktop")

            HStack(spacing: 6) {
                Circle()
                    .fill(client.isStreaming ? QuackTheme.mint : Color.red.opacity(0.9))
                    .frame(width: 7, height: 7)
                Text(client.statusText.isEmpty ? "Live Desktop" : "Live Desktop \u{00B7} \(client.statusText)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(QuackTheme.text.opacity(0.85))
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Capsule().fill(QuackTheme.violetDeep.opacity(0.45)))
            .overlay(Capsule().strokeBorder(QuackTheme.violet.opacity(0.35), lineWidth: 1))

            Spacer()

            if let error = client.errorText {
                Text(error)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.red.opacity(0.8)))
            }

            Button(action: enterFullscreen) {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(QuackTheme.text)
                    .frame(width: 32, height: 32)
                    .glassButton()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Full screen")

            Button {
                NotificationCenter.default.post(name: .quackRefocusKeys, object: nil)
                client.start()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(QuackTheme.text)
                    .frame(width: 32, height: 32)
                    .glassButton()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Reconnect stream")

            Menu {
                Button("Turn screen off") { client.sendCommand("system.displayOff") }
                Button("Lock PC") { client.sendCommand("system.lock") }
                Button("Shut down in 60s") { client.sendCommand("system.shutdown") }
                Button("Restart in 60s") { client.sendCommand("system.restart") }
                Divider()
                Button("Cancel pending shutdown") { client.sendCommand("system.cancelShutdown") }
            } label: {
                Image(systemName: "power")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(QuackTheme.text)
                    .frame(width: 32, height: 32)
                    .glassButton(tint: Color.red.opacity(0.8))
            }
            .accessibilityLabel("PC power")
        }
    }

    // MARK: live screen

    private func enterFullscreen() {
        fullscreen = true
        forceOrientation(.landscape)
        NotificationCenter.default.post(name: .quackRefocusKeys, object: nil)
    }

    private func exitFullscreen() {
        fullscreen = false
        forceOrientation(.allButUpsideDown)
        NotificationCenter.default.post(name: .quackRefocusKeys, object: nil)
    }

    private func forceOrientation(_ mask: UIInterfaceOrientationMask) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        guard let scene else { return }
        if #available(iOS 16.0, *) {
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: mask)) { _ in }
        }
    }

    private var screenRadius: CGFloat { fullscreen ? 0 : 14 }

    private var screenArea: some View {
        GeometryReader { geo in
            ZStack {
                RoundedRectangle(cornerRadius: screenRadius, style: .continuous)
                    .fill(Color.black)

                if let image = client.frame {
                    let iw = max(image.size.width, 1)
                    let ih = max(image.size.height, 1)
                    let scale = min(geo.size.width / iw, geo.size.height / ih)
                    let w = iw * scale
                    let h = ih * scale

                    Image(uiImage: image)
                        .resizable()
                        .interpolation(.medium)
                        .frame(width: w, height: h)

                    ScreenSurface(
                        onMoveTo: { x, y in client.sendMove(x: x, y: y) },
                        onClick: { button, x, y in client.sendClick(button: button, x: x, y: y) },
                        onScroll: { notches in client.sendScroll(notches: Double(notches)) }
                    )
                    .frame(width: w, height: h)
                } else {
                    VStack(spacing: 10) {
                        ProgressView().tint(QuackTheme.violet)
                        Text(client.errorText ?? "Connecting to your PC\u{2026}")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(QuackTheme.muted)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipShape(RoundedRectangle(cornerRadius: screenRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: screenRadius, style: .continuous)
                    .strokeBorder(QuackTheme.violet.opacity(fullscreen ? 0 : 0.35), lineWidth: 1)
            )
        }
        .frame(minHeight: 120)
    }

    // MARK: purple control panel

    private func controlPanel(compact: Bool) -> some View {
        VStack(spacing: compact ? 6 : 9) {
            inputZone(compact: compact)
                .frame(height: compact ? 108 : 150)

            modeRow(compact: compact)
            mouseRow(compact: compact)
            sliderRows(compact: compact)
        }
        .padding(compact ? 8 : 10)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            QuackTheme.violetDeep.opacity(0.75),
                            Color(red: 0.16, green: 0.09, blue: 0.34),
                            QuackTheme.panel
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(QuackTheme.violet.opacity(0.45), lineWidth: 1)
        )
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func inputZone(compact: Bool) -> some View {
        switch mode {
        case .pad:
            padZone(compact: compact)
        case .keyboard:
            keyboardZone(compact: compact)
        case .keys:
            keysZone(compact: compact)
        }
    }

    private func padZone(compact: Bool) -> some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.black.opacity(0.30))
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(QuackTheme.violet.opacity(0.35), lineWidth: 1)

                TrackpadSurface(
                    sensitivity: sensitivity,
                    onMoveRel: { dx, dy in client.sendMoveRel(dx: dx, dy: dy) },
                    onClick: { button in client.sendClick(button: button) },
                    onScroll: { notches in client.sendScroll(notches: Double(notches)) }
                )
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                Text("Drag to move \u{00B7} tap = click \u{00B7} 2 fingers = scroll")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(QuackTheme.muted)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.black.opacity(0.35)))
                    .allowsHitTesting(false)
            }

            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.black.opacity(0.30))
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(QuackTheme.violet.opacity(0.35), lineWidth: 1)

                ScrollStrip { notches in
                    client.sendScroll(notches: Double(notches) * 2.0)
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                VStack(spacing: 2) {
                    Image(systemName: "chevron.up")
                    Image(systemName: "chevron.down")
                }
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(QuackTheme.text.opacity(0.5))
                .allowsHitTesting(false)
            }
            .frame(width: 42)
        }
    }

    private func keyboardZone(compact: Bool) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                TextField("Type on the PC", text: $typed)
                    .focused($typing)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.send)
                    .onSubmit { sendTyped() }
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(QuackTheme.text)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .glassButton()

                Button {
                    sendTyped()
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(QuackTheme.mint)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Send text")
            }

            HStack(spacing: 6) {
                quickKey("esc", 27)
                quickKey("tab", 9)
                quickKey("enter", 13)
                quickKey("delete.left", 8)
            }
        }
        .padding(.horizontal, 2)
        .frame(maxHeight: .infinity)
    }

    private func keysZone(compact: Bool) -> some View {
        let keys: [(String, Int)] = [
            ("Esc", 27), ("Tab", 9), ("Enter", 13), ("\u{232B}", 8),
            ("Del", 46), ("Win", 91), ("\u{2191}", 38), ("\u{2193}", 40),
            ("\u{2190}", 37), ("\u{2192}", 39), ("F5", 116), ("F11", 122)
        ]
        let columns = [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5),
                       GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)]
        return LazyVGrid(columns: columns, spacing: 5) {
            ForEach(keys, id: \.1) { item in
                keyLabel(item.0) {
                    client.sendKeyTap(item.1)
                }
            }
            keyLabel("Copy") { combo([0xA2], 0x43) }
            keyLabel("Paste") { combo([0xA2], 0x56) }
            keyLabel("Alt+Tab") { combo([0xA4], 0x09) }
            keyLabel("Close") { combo([0xA4], 0x73) }
        }
        .padding(.horizontal, 2)
    }

    private func keyLabel(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(QuackTheme.text)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .glassButton()
        }
        .buttonStyle(.plain)
    }

    private func quickKey(_ symbol: String, _ vk: Int) -> some View {
        Button {
            client.sendKeyTap(vk)
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(QuackTheme.text)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .glassButton()
        }
        .buttonStyle(.plain)
    }

    // MARK: buttons

    private func modeRow(compact: Bool) -> some View {
        HStack(spacing: 5) {
            ForEach(ControlMode.allCases, id: \.self) { item in
                Button {
                    mode = item
                    if item != .keyboard {
                        typing = false
                    }
                    NotificationCenter.default.post(name: .quackRefocusKeys, object: nil)
                } label: {
                    Text(item.rawValue)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(QuackTheme.text)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .glassButton(tint: QuackTheme.violet, active: mode == item)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func mouseRow(compact: Bool) -> some View {
        HStack(spacing: 5) {
            mouseButton("Left") { client.sendClick(button: 1) }
            mouseButton("Right") { client.sendClick(button: 2) }
            mouseButton("Double") {
                client.sendClick(button: 1)
                client.sendClick(button: 1)
            }
            mouseButton("Esc") { client.sendKeyTap(27) }
        }
    }

    private func mouseButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(QuackTheme.text)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .glassButton()
        }
        .buttonStyle(.plain)
    }

    private func sliderRows(compact: Bool) -> some View {
        VStack(spacing: compact ? 2 : 4) {
            HStack(spacing: 8) {
                Text("Scroll speed")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(QuackTheme.muted)
                    .frame(width: 74, alignment: .leading)
                Slider(value: $scrollSpeed, in: 0.25...3.0, step: 0.25)
                    .tint(QuackTheme.mint)
                Text(String(format: "%.2gx", scrollSpeed))
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(QuackTheme.text)
                    .frame(width: 34, alignment: .trailing)
            }
            HStack(spacing: 8) {
                Text("Send %")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(QuackTheme.muted)
                    .frame(width: 74, alignment: .leading)
                Slider(value: $sendPercent, in: 10...100, step: 5)
                    .tint(QuackTheme.violet)
                Text("\(Int(sendPercent))%")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(QuackTheme.text)
                    .frame(width: 34, alignment: .trailing)
            }
        }
    }

    // MARK: actions

    private func sendTyped() {
        let text = typed
        guard !text.isEmpty else { return }
        typed = ""
        client.sendText(text)
    }

    private func combo(_ modifiers: [Int], _ vk: Int) {
        for key in modifiers { client.sendKeyDown(key) }
        client.sendKeyTap(vk)
        for key in modifiers.reversed() { client.sendKeyUp(key) }
    }

    private func keyDown(_ usage: UIKeyboardHIDUsage, _ characters: String?) {
        let mapped = KeyMap.modifierVk(usage) ?? KeyMap.vk(usage)
        // A keyboard handled by GameController already sent this key. Skip the duplicate.
        if mapped != nil && HardwareInput.shared.keyboardConnected { return }
        if let vk = mapped {
            if heldVks.contains(vk) {
                // A repeat while the key is held: tap it again so the PC repeats.
                client.sendKeyTap(vk)
            } else {
                heldVks.insert(vk)
                client.sendKeyDown(vk)
            }
        } else if let characters, !characters.isEmpty {
            client.sendText(characters)
        }
    }

    private func keyUp(_ usage: UIKeyboardHIDUsage) {
        let mapped = KeyMap.modifierVk(usage) ?? KeyMap.vk(usage)
        if mapped != nil && HardwareInput.shared.keyboardConnected { return }
        guard let vk = mapped else { return }
        heldVks.remove(vk)
        client.sendKeyUp(vk)
    }
}
