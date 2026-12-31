import SwiftUI

enum QuackTheme {
    static let violet = Color(red: 0.62, green: 0.48, blue: 1.0)
    static let violetDeep = Color(red: 0.36, green: 0.22, blue: 0.72)
    static let mint = Color(red: 0.45, green: 0.92, blue: 0.83)
    static let ink = Color(red: 0.035, green: 0.03, blue: 0.075)
    static let panel = Color(red: 0.10, green: 0.075, blue: 0.20)
    static let text = Color(red: 0.96, green: 0.95, blue: 1.0)
    static let muted = Color.white.opacity(0.55)
}

struct QuackBackdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.10, green: 0.06, blue: 0.20), QuackTheme.ink, Color.black],
                startPoint: .top,
                endPoint: .bottom
            )
            RadialGradient(
                colors: [QuackTheme.violet.opacity(0.32), .clear],
                center: .top,
                startRadius: 10,
                endRadius: 420
            )
        }
        .ignoresSafeArea()
    }
}

struct GlassButton: ViewModifier {
    var tint: Color = QuackTheme.violet
    var active: Bool = false

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(active ? 0.30 : 0.14),
                                (active ? tint : Color.white).opacity(active ? 0.28 : 0.05)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.white.opacity(active ? 0.45 : 0.16), lineWidth: 1)
            )
    }
}

extension View {
    func glassButton(tint: Color = QuackTheme.violet, active: Bool = false) -> some View {
        modifier(GlassButton(tint: tint, active: active))
    }
}
