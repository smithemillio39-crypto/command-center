import SwiftUI
import UIKit

/// The real shortcuts on the PC's Desktop, with their original names and shell
/// icons. Search is local; nothing on the phone ever learns a shortcut's path.
struct DesktopAppsCard: View {
    @ObservedObject var model: AppModel
    @State private var query = ""
    @State private var showAll = false

    private let collapsedCount = 8

    private var filtered: [DesktopShortcut] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return model.desktopApps }
        return model.desktopApps.filter {
            $0.title.range(of: trimmed, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }

    private var visible: [DesktopShortcut] {
        if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || showAll {
            return filtered
        }
        return Array(filtered.prefix(collapsedCount))
    }

    private var canExpand: Bool {
        query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && filtered.count > collapsedCount
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            searchField

            if visible.isEmpty {
                emptyState
            } else {
                VStack(spacing: 6) {
                    ForEach(visible) { shortcut in
                        shortcutRow(shortcut)
                    }
                }

                if canExpand {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { showAll.toggle() }
                    } label: {
                        Text(showAll ? "Show fewer" : "Show all \(filtered.count)")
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
        .glassCard(tint: .ccViolet, strength: 0.09)
        .task { await model.loadDesktopApps() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("MY DESKTOP")
                .font(.system(size: 11, weight: .semibold))
                .tracking(1.4)
                .foregroundStyle(.white.opacity(0.55))

            Spacer()

            if model.desktopLoading {
                ProgressView().scaleEffect(0.6)
            }

            Text("\(model.desktopApps.count)")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.45))

            Button {
                Task { await model.loadDesktopApps() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(.white.opacity(0.10)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Refresh desktop shortcuts")
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.42))

            TextField("Find a shortcut", text: $query)
                .font(.system(size: 12.5, weight: .medium))
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .foregroundStyle(.white)

            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.35))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear shortcut search")
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(.white.opacity(0.07))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(.white.opacity(0.10), lineWidth: 1)
        )
    }

    private var emptyState: some View {
        Text(emptyMessage)
            .font(.system(size: 13))
            .foregroundStyle(.white.opacity(0.5))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 6)
    }

    private var emptyMessage: String {
        if !model.isConfigured {
            return "Pair with the PC in Settings to see its desktop."
        }
        if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "No shortcut matches that search."
        }
        return model.isOnline ? "No desktop shortcuts found." : "Not connected to the PC."
    }

    private func shortcutRow(_ shortcut: DesktopShortcut) -> some View {
        Button {
            Task { await model.launchDesktopApp(shortcut) }
        } label: {
            HStack(spacing: 11) {
                icon(for: shortcut)

                Text(shortcut.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.94))
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer(minLength: 6)

                if model.launchingAppID == shortcut.id {
                    ProgressView()
                        .scaleEffect(0.65)
                        .frame(width: 15, height: 15)
                } else {
                    Image(systemName: "arrow.up.forward.app")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.28))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassSurface(
                RoundedRectangle(cornerRadius: 14, style: .continuous),
                strength: 0.06,
                gloss: 0.12
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(model.launchingAppID != nil)
        .accessibilityLabel("Open \(shortcut.title) on the PC")
    }

    @ViewBuilder
    private func icon(for shortcut: DesktopShortcut) -> some View {
        if let image = model.icon(for: shortcut) {
            Image(uiImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: 34, height: 34)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        } else {
            Image(systemName: "app.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.ccViolet)
                .frame(width: 34, height: 34)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color.white.opacity(0.08))
                )
        }
    }
}
