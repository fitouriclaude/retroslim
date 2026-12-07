import SwiftUI

/// Game page: what an eXo collection brings for this game – manual, documents, trailer, soundtrack. Opens in the Mac's
/// own apps (Preview, QuickTime). Nothing shows for games outside an eXo collection.
struct ExoExtrasRow: View {
    let game: Game
    @State private var extras: [ExoMedia.Extra] = []

    var body: some View {
        Group {
            if !extras.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text(Theme.title("From the collection"))
                        .font(Theme.eyebrow)
                        .foregroundStyle(Theme.secondaryText)
                    FlowLayout(spacing: 8) {
                        ForEach(extras.prefix(8)) { extra in
                            Button {
                                NSWorkspace.shared.open(extra.url)
                            } label: {
                                Label(label(extra), systemImage: symbol(extra.kind))
                            }
                            .buttonStyle(PillButtonStyle(prominent: false))
                            .help(extra.url.lastPathComponent)
                        }
                    }
                }
            }
        }
        .task(id: game.id) {
            let g = game
            extras = await Task.detached(priority: .utility) { ExoMedia.extras(for: g) }.value
        }
    }

    private func label(_ extra: ExoMedia.Extra) -> String {
        let sameKind = extras.filter { $0.kind == extra.kind }.count > 1
        switch extra.kind {
        case .manual: return sameKind ? extra.name : "Manual"
        case .video: return sameKind ? extra.name : "Trailer"
        case .music: return sameKind ? extra.name : "Soundtrack"
        case .document: return extra.name
        }
    }

    private func symbol(_ kind: ExoMedia.Extra.Kind) -> String {
        switch kind {
        case .manual: return "book.closed"
        case .video: return "play.rectangle"
        case .music: return "music.note"
        case .document: return "doc.text"
        }
    }
}
