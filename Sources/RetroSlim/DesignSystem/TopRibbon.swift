import SwiftUI

/// Place of a game from the collection in the Top 100 – looked up once per library change.
@MainActor
enum TopRank {
    private static var cache: (version: Int, ranks: [String: Int])?

    static func rank(of game: Game, in library: LibraryStore) -> Int? {
        if cache?.version != library.version {
            let owned: [Int: Game] = TopGames.owned(in: library.games)
            var ranks: [String: Int] = [:]
            for (rank, game) in owned { ranks[game.id] = min(rank, ranks[game.id] ?? rank) }
            cache = (library.version, ranks)
        }
        return cache?.ranks[game.id]
    }
}

/// Top 100 mark as a bookmark ribbon hanging from the top edge of a cover or card: the place, small “/100”
/// below; purple with a fine champagne-gold hairline. Understatement – reads like a plaque, not a sticker.
struct TopRibbon: View {
    let rank: Int
    /// Band width – about 15 % of a tile
    var width: CGFloat = 26

    static let gold = Color(red: 0.91, green: 0.82, blue: 0.63)

    var body: some View {
        let shape = RibbonShape()
        VStack(spacing: max(1, width * 0.06)) {
            Text("\(rank)")
                .font(.system(size: max(10, width * 0.42), weight: .heavy).monospacedDigit())
                .minimumScaleFactor(0.6)
            Text("/100")
                .font(.system(size: max(6, width * 0.22), weight: .bold).monospacedDigit())
                .opacity(0.8)
        }
        .lineLimit(1)
        .foregroundStyle(.white)
        .padding(.top, width * 0.3)
        .padding(.bottom, width * 0.55)
        .frame(width: width)
        .background(shape.fill(LinearGradient(colors: [Color(red: 0.42, green: 0.35, blue: 0.88), Color(red: 0.54, green: 0.49, blue: 0.96)],
                                              startPoint: .top, endPoint: .bottom)))
        .overlay(shape.stroke(Self.gold.opacity(0.6), lineWidth: 0.75))
        .shadow(color: .black.opacity(0.35), radius: 3, y: 2)
        .help("Top 100 · No. \(rank) of the 100 best games of all time")
        .accessibilityLabel("Top 100, number \(rank)")
    }
}

/// Band with a V notch at the bottom (bookmark).
struct RibbonShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - rect.width * 0.36))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// The same mark on the game page, next to the system line: “Top 100 · No. 5”.
struct TopRankTag: View {
    let rank: Int

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "bookmark.fill").font(.system(size: 9.5, weight: .bold))
            Text("TOP 100 · NO. \(rank)").font(.system(size: 11, weight: .heavy).monospacedDigit()).tracking(0.6)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 9).padding(.vertical, 4)
        .background(Capsule().fill(LinearGradient(colors: [Color(red: 0.42, green: 0.35, blue: 0.88), Color(red: 0.54, green: 0.49, blue: 0.96)],
                                                  startPoint: .leading, endPoint: .trailing)))
        .overlay(Capsule().strokeBorder(TopRibbon.gold.opacity(0.6), lineWidth: 0.75))
        .help("No. \(rank) of the 100 best games of all time")
    }
}
