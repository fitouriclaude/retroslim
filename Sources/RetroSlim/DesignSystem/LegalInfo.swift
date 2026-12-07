import SwiftUI

/// Hover over a “Free & legal” badge: a short, friendly explanation in a popover.
struct LegalInfoHover: ViewModifier {
    /// Where this game comes from (offer page) – nil on overviews
    var source: String?
    @State private var hovering = false
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onHover { inside in
                hovering = inside
                if inside {
                    Task {
                        try? await Task.sleep(for: .milliseconds(320))
                        if hovering { shown = true }
                    }
                } else {
                    shown = false
                }
            }
            .popover(isPresented: $shown, arrowEdge: .bottom) { LegalInfoCard(source: source) }
            .accessibilityHint("Free and legal: given away by the people who made it.")
    }
}

struct LegalInfoCard: View {
    var source: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Label("Yes, it’s actually legal.", systemImage: "checkmark.seal.fill")
                .font(Theme.font(14, .bold))
                .foregroundStyle(FreeCategory.homebrew.tint)
            Text("Every game here was given away on purpose – by homebrew devs, fan studios or the original makers. No shady ROM sites, no grey zones, no guilty conscience.")
                .font(Theme.font(13, .regular))
                .fixedSize(horizontal: false, vertical: true)
            Text(source.map { "This one comes straight from \($0). If you like it, tell the makers – they rarely hear it." }
                 ?? "Download, play, keep. And if one of them makes your evening, tell the makers – they rarely hear it.")
                .font(Theme.font(12.5, .regular))
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(width: 320, alignment: .leading)
    }
}

extension View {
    func legalInfo(source: String? = nil) -> some View { modifier(LegalInfoHover(source: source)) }
}
