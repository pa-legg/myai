import SwiftUI

enum YouAITheme {
    static let accent = Color(red: 0.35, green: 0.62, blue: 0.98)
    static let accentSecondary = Color(red: 0.55, green: 0.38, blue: 0.95)
    static let surface = Color(uiColor: .secondarySystemGroupedBackground)
    static let elevated = Color(uiColor: .tertiarySystemGroupedBackground)

    static var heroGradient: LinearGradient {
        LinearGradient(
            colors: [accent, accentSecondary],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static var subtleBackground: some View {
        LinearGradient(
            colors: [
                Color(uiColor: .systemBackground),
                accent.opacity(0.06),
                accentSecondary.opacity(0.04)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
    }
}

struct YouAICardStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(YouAITheme.elevated, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
            )
    }
}

extension View {
    func youAICard() -> some View { modifier(YouAICardStyle()) }
}

// App display name branding
enum YouAIBranding {
    static let name = "My AI"
    static let websiteURL = URL(string: "https://pa-legg.github.io")!
    static let authorName = "Phil Legg"
}
