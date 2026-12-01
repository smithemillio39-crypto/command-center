import SwiftUI

enum RemoteInputMode: String, Hashable {
    case mouse
    case keyboard
}

/// A permanent, compact remote toolbar. The panels stay hidden until requested,
/// so the command cards keep the screen instead of becoming a remote desktop.
struct InputDock: View {
    @ObservedObject var model: AppModel
    @Binding var mode: RemoteInputMode?

    var body: some View {
        VStack(spacing: 0) {
            if let mode {
                switch mode {
                case .mouse:
                    MousePad(model: model)
                        .padding(.horizontal, 12)
                        .padding(.top, 10)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                case .keyboard:
                    KeyboardPad(model: model)
                        .padding(.horizontal, 12)
                        .padding(.top, 10)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }

            HStack(spacing: 8) {
                dockButton(.mouse, title: "Mouse", symbol: "computermouse")
                dockButton(.keyboard, title: "Keyboard", symbol: "keyboard")

                Spacer(minLength: 2)

                if mode != nil {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { mode = nil }
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white.opacity(0.65))
                            .frame(width: 34, height: 34)
                            .glassSurface(Circle(), strength: 0.09, gloss: 0.14)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Hide input panel")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .background {
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(Color.black.opacity(0.24))
                .ignoresSafeArea(edges: .bottom)
        }
        .overlay(alignment: .top) {
            Rectangle()
                .fill(.white.opacity(0.12))
                .frame(height: 1)
        }
        .animation(.easeInOut(duration: 0.2), value: mode)
    }

    private func dockButton(_ target: RemoteInputMode, title: String, symbol: String) -> some View {
        let active = mode == target
        return Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                mode = active ? nil : target
            }
        } label: {
            Label(title, systemImage: symbol)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(active ? Color.white : Color.white.opacity(0.72))
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .glassSurface(
                    Capsule(),
                    tint: .ccViolet,
                    strength: active ? 0.25 : 0.08,
                    gloss: active ? 0.22 : 0.14
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title) controls")
        .accessibilityAddTraits(active ? .isSelected : AccessibilityTraits())
    }
}

// MARK: - Mouse

private struct MousePad: View {
    @ObservedObject var model: AppModel
    @State private var down = false
    @State private var lastMoveSent = Date.distantPast

    var body: some View {
        VStack(spacing: 8) {
            GeometryReader { geo in
                ZStack {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(.white.opacity(0.06))
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(.white.opacity(0.10), lineWidth: 1)

                    VStack(spacing: 6) {
                        Image(systemName: "cursorarrow")
                            .font(.system(size: 21, weight: .medium))
                            .foregroundStyle(Color.ccViolet)
                        Text("Drag to move · tap to click")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.42))
                    }
                    .allowsHitTesting(false)
                }
                .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let width = max(geo.size.width, 1)
                            let height = max(geo.size.height, 1)
                            let x = Double(min(1, max(0, value.location.x / width)))
                            let y = Double(min(1, max(0, value.location.y / height)))

                            if !down {
                                down = true
                                lastMoveSent = Date()
                                model.sendInputs([
                                    ["t": "move", "x": x, "y": y],
                                    ["t": "down", "b": 1],
                                ])
                                return
                            }

                            let now = Date()
                            guard now.timeIntervalSince(lastMoveSent) > 0.035 else { return }
                            lastMoveSent = now
                            model.sendInput(["t": "move", "x": x, "y": y])
                        }
                        .onEnded { _ in
                            guard down else { return }
                            down = false
                            model.sendInput(["t": "up", "b": 1])
                        }
                )
            }
            .frame(height: 168)
            .accessibilityLabel("Mouse pad")

            HStack(spacing: 7) {
                compactButton("Left", action: { model.sendInput(["t": "click", "b": 1]) })
                compactButton("Right", action: { model.sendInput(["t": "click", "b": 2]) })
                compactButton("Scroll ↑", action: { model.sendInput(["t": "scroll", "d": 3]) })
                compactButton("Scroll ↓", action: { model.sendInput(["t": "scroll", "d": -3]) })
            }
        }
        .padding(.bottom, 2)
    }

    private func compactButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.76))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .glassSurface(
                    RoundedRectangle(cornerRadius: 11, style: .continuous),
                    strength: 0.08,
                    gloss: 0.14
                )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Keyboard

private struct KeyboardPad: View {
    @ObservedObject var model: AppModel
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                TextField("Type on the PC", text: $text)
                    .font(.system(size: 13, weight: .medium))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.send)
                    .focused($focused)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(.white.opacity(0.08))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(.white.opacity(0.10), lineWidth: 1)
                    )
                    .onSubmit(sendText)

                Button(action: sendText) {
                    Image(systemName: "paperplane.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(width: 38, height: 38)
                        .glassSurface(Capsule(), tint: .ccBlue, strength: 0.25, gloss: 0.20)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Send text to the PC")
            }

            HStack(spacing: 6) {
                key("esc", vk: 27)
                key("tab", vk: 9)
                key("enter", vk: 13)
                key("⌫", vk: 8)
                key("win", vk: 91)
                Spacer(minLength: 0)
            }
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) {
                focused = true
            }
        }
    }

    private func sendText() {
        guard !text.isEmpty else { return }
        model.sendInput(["t": "type", "text": text])
        text = ""
        focused = true
    }

    private func key(_ title: String, vk: Int) -> some View {
        Button {
            model.sendInput(["t": "key", "vk": vk])
        } label: {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.76))
                .frame(minWidth: 40)
                .padding(.vertical, 8)
                .padding(.horizontal, 7)
                .glassSurface(
                    RoundedRectangle(cornerRadius: 10, style: .continuous),
                    strength: 0.08,
                    gloss: 0.14
                )
        }
        .buttonStyle(.plain)
    }
}
