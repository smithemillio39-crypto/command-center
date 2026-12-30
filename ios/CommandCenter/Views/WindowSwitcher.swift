import SwiftUI

/// The PC's open windows. Tap a row to raise it; the menu next to it minimizes,
/// maximizes, restores or asks the app to close normally. This is a command
/// surface, not a mirrored desktop.
struct WindowSwitcherCard: View {
    @ObservedObject var model: AppModel
    @State private var showAll = false
    @State private var pendingClose: PCWindow?

    private var visible: [PCWindow] {
        guard !showAll, model.windows.count > collapsedCount else { return model.windows }
        return Array(model.windows.prefix(collapsedCount))
    }

    private let collapsedCount = 6

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("RUNNING")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(1.4)
                    .foregroundStyle(.white.opacity(0.55))
                Spacer()
                if model.windowsLoading {
                    ProgressView().scaleEffect(0.6)
                }
                Text("\(model.windows.count)")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.45))
                Button {
                    Task { await model.loadWindows() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(.white.opacity(0.10)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Refresh running windows")
            }

            if model.windows.isEmpty {
                Text(model.isOnline ? "No open windows on the PC." : "Not connected to the PC.")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.5))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
            } else {
                VStack(spacing: 6) {
                    ForEach(visible) { window in
                        row(for: window)
                    }
                }

                if model.windows.count > collapsedCount {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { showAll.toggle() }
                    } label: {
                        Text(showAll ? "Show fewer" : "Show all \(model.windows.count)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Color.ccViolet)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(tint: .ccViolet, strength: 0.10)
        .task {
            await model.loadWindows()
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                if Task.isCancelled { break }
                await model.loadWindows(showingSpinner: false)
            }
        }
        .confirmationDialog(
            pendingClose.map { "Close \($0.title)?" } ?? "Close window?",
            isPresented: Binding(
                get: { pendingClose != nil },
                set: { if !$0 { pendingClose = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let window = pendingClose {
                Button("Close window", role: .destructive) {
                    model.performWindowAction(window, .close)
                    pendingClose = nil
                }
                Button("Cancel", role: .cancel) { pendingClose = nil }
            }
        } message: {
            Text("The app receives a normal close request and can ask to save first.")
        }
    }

    private func row(for window: PCWindow) -> some View {
        HStack(spacing: 6) {
            Button {
                model.activate(window)
            } label: {
                rowContent(for: window)
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .leading)

            Menu {
                windowMenu(for: window)
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.42))
                    .frame(width: 30, height: 34)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Actions for \(window.title)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(
            RoundedRectangle(cornerRadius: 14, style: .continuous),
            strength: 0.06,
            gloss: 0.12
        )
    }

    private func rowContent(for window: PCWindow) -> some View {
        HStack(spacing: 11) {
            Image(systemName: symbol(for: window.process))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.ccViolet)
                .frame(width: 32, height: 32)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.white.opacity(0.08))
                )

            VStack(alignment: .leading, spacing: 1) {
                Text(window.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.94))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(subtitle(for: window))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.42))
                    .lineLimit(1)
            }

            Spacer(minLength: 6)

            Image(systemName: "arrow.up.forward.app")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.28))
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func windowMenu(for window: PCWindow) -> some View {
        Button {
            model.performWindowAction(window, .focus)
        } label: {
            Label(WindowAction.focus.label, systemImage: WindowAction.focus.symbol)
        }

        if window.minimized == true || window.state == "maximized" {
            Button {
                model.performWindowAction(window, .restore)
            } label: {
                Label(WindowAction.restore.label, systemImage: WindowAction.restore.symbol)
            }
        } else {
            Button {
                model.performWindowAction(window, .minimize)
            } label: {
                Label(WindowAction.minimize.label, systemImage: WindowAction.minimize.symbol)
            }
            Button {
                model.performWindowAction(window, .maximize)
            } label: {
                Label(WindowAction.maximize.label, systemImage: WindowAction.maximize.symbol)
            }
        }

        Divider()

        Button(role: .destructive) {
            pendingClose = window
        } label: {
            Label(WindowAction.close.label, systemImage: WindowAction.close.symbol)
        }
    }

    private func subtitle(for window: PCWindow) -> String {
        let name = window.process.isEmpty ? "app" : window.process
        if window.minimized == true { return "\(name) · minimized" }
        if window.state == "maximized" { return "\(name) · maximized" }
        return name
    }

    private func symbol(for process: String) -> String {
        switch process.lowercased() {
        case "chrome", "msedge", "firefox", "brave", "opera", "vivaldi", "arc":
            return "globe"
        case "explorer":
            return "folder.fill"
        case "steam", "steamwebhelper":
            return "gamecontroller.fill"
        case "discord":
            return "bubble.left.and.bubble.right.fill"
        case "spotify":
            return "music.note"
        case "code", "cursor", "devenv":
            return "chevron.left.forwardslash.chevron.right"
        case "windowsterminal", "wt", "powershell", "cmd", "conhost":
            return "terminal"
        case "notepad", "notepad++":
            return "doc.text"
        case "photos", "mspaint", "paint":
            return "photo"
        case "pythonw", "python", "lyra":
            return "sparkles"
        case "taskmgr":
            return "chart.bar.xaxis"
        case "sideloadly":
            return "arrow.down.app"
        case "vlc", "mpc-hc64":
            return "play.rectangle.fill"
        case "winword", "excel", "powerpnt":
            return "doc.richtext"
        default:
            return "macwindow"
        }
    }
}
