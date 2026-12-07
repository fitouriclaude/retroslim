import SwiftUI

/// Home header of themes with `heroStage: "box"` (LayLow v2): one full-width band from the window top –
/// greeting, "Your games." and the featured game on the left, its 3D box large on the right.
/// Background: the game's screenshot in greyscale, soft light at 60 % over a dark band.
struct BoxHero: View {
    @Environment(ConfigStore.self) private var store
    @Environment(LibraryStore.self) private var library
    @Environment(\.gameActions) private var actions
    @Environment(\.pageWidth) private var pageWidth
    @Environment(\.windowTopInset) private var topInset
    let games: [Game]
    let eyebrow: String
    let greeting: String
    let title: String
    let subtitle: String
    @State private var index = 0
    @State private var pointerInside = false
    @Environment(\.pageCovered) private var covered
    /// The header waits while you point at it, while a game page / Bonus Round covers it and while nobody looks
    private var pagerPaused: Bool { pointerInside || covered || !AppActivity.shared.live }
    @State private var art: BoxArtwork?
    @State private var backdrop: CGImage?
    @State private var backdropID = ""
    @State private var spinToken = 0
    @State private var farewellToken = 0
    /// Top 100 aura of the current box (once per game and session)
    @State private var aura: (rank: Int, start: Date, gameID: String)?

    /// Band height below the window's title strip (the band itself reaches up to the window top).
    static let bandHeight: CGFloat = 530
    /// Grows with the window (full screen): taller band → larger box and title, same proportions.
    static func bandHeight(for width: CGFloat) -> CGFloat { min(max(width * 0.31, bandHeight), 640) }
    static let bandColor = Color(red: 0.118, green: 0.058, blue: 0.157)
    /// The band runs on below the header and fades out softly into the window backdrop.
    static let fadeExtra: CGFloat = 170
    static let fade = LinearGradient(stops: [
        .init(color: .black, location: 0),
        .init(color: .black, location: 0.42),
        .init(color: .black.opacity(0.93), location: 0.52),
        .init(color: .black.opacity(0.78), location: 0.62),
        .init(color: .black.opacity(0.58), location: 0.71),
        .init(color: .black.opacity(0.38), location: 0.79),
        .init(color: .black.opacity(0.2), location: 0.87),
        .init(color: .black.opacity(0.07), location: 0.94),
        .init(color: .black.opacity(0), location: 1)
    ], startPoint: .top, endPoint: .bottom)

    private var game: Game? { games.isEmpty ? nil : games[min(index, games.count - 1)] }
    private var loadKey: String { "\(game?.id ?? "")#\(library.coverReloadToken)" }

    var body: some View {
        GeometryReader { geo in
            let width: CGFloat = geo.size.width
            let lead: CGFloat = 32 + PageMetrics(width: pageWidth).extraPadding
            // Text and box form one group of at most 1400 pt – in full screen the box no longer drifts off to the right edge
            let group: CGFloat = min(width - lead * 2, 1400)
            let textWidth: CGFloat = max(min(group * 0.52, 700), 320)
            let scale: CGFloat = geo.size.height / Self.bandHeight
            ZStack(alignment: .topLeading) {
                if let game { stage(game, lead: lead, group: group, height: geo.size.height) }
                header
                    .padding(.leading, lead)
                    .padding(.top, 26)
                if let game {
                    // Centred to the box
                    heroText(game, scale: scale)
                        .frame(width: textWidth, alignment: .leading)
                        .frame(maxHeight: .infinity, alignment: .center)
                        .padding(.leading, lead)
                        .padding(.top, 20)
                }
            }
            .frame(width: width, height: geo.size.height, alignment: .topLeading)
        }
        // While the library is still loading the band keeps its full height (no jump, nothing flashes below)
        .frame(height: games.isEmpty && library.hasScanned ? 90 : Self.bandHeight(for: pageWidth))
        .padding(.top, topInset)
        .background {
            // The band is drawn behind the scroll view (HeroBackdrop) so its picture can span the whole window
            GeometryReader { g in
                Color.clear.preference(key: HeroBandKey.self,
                                       value: HeroBand(minY: g.frame(in: .named(HeroBand.space)).minY, height: g.size.height,
                                                       image: backdrop, imageID: backdropID))
            }
        }
        // The whole band counts, not just what's drawn: over the title, the buttons or the empty space between them
        // the slider waits too (the box keeps moving)
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            switch phase {
            case .active: if !pointerInside { pointerInside = true }
            case .ended: pointerInside = false
            }
        }
        .task(id: loadKey) { await load() }
        .onChange(of: games.map(\.id)) { index = 0 }
    }

    // MARK: Box

    private func stage(_ game: Game, lead: CGFloat, group: CGFloat, height: CGFloat) -> some View {
        let stageWidth: CGFloat = group * 0.44
        let centerX: CGFloat = lead + group * 0.76
        let glow = aura.flatMap { $0.gameID == game.id ? $0 : nil }
        return BoxSceneView(art: art, style: .hero, spinToken: spinToken, farewellToken: farewellToken, suspended: covered,
                            onTap: { actions.details(game) },
                            onEntered: { id in presentTop(game, artID: id) })
            .frame(width: stageWidth, height: height)
            .background {
                if let glow { TopAura(rank: glow.rank, start: glow.start).id(glow.start) }
            }
            .overlay {
                if let glow { TopAura(rank: glow.rank, start: glow.start, plate: true).id(glow.start) }
            }
            .offset(x: centerX - stageWidth / 2)
            .help("Open \(game.title) – drag to turn")
    }

    /// After its first turn a Top 100 game flares up once – not again this session.
    private func presentTop(_ game: Game, artID: String) {
        guard artID == art?.id, !covered, !TopAura.shown.contains(game.id),
              let rank = TopRank.rank(of: game, in: library) else { return }
        TopAura.shown.insert(game.id)
        let start = Date()
        aura = (rank, start, game.id)
        DispatchQueue.main.asyncAfter(deadline: .now() + TopAura.duration + 0.1) {
            if aura?.start == start { aura = nil }
        }
    }

    // MARK: Text

    /// One quiet line instead of a page title: greeting · collection.
    private var header: some View {
        Text("\(greeting) · \(subtitle)".uppercased())
            .font(Theme.eyebrow)
            .tracking(1.6)
            .foregroundStyle(Theme.secondaryText)
            .lineLimit(1)
    }

    private func heroText(_ game: Game, scale: CGFloat) -> some View {
        let system = store.system(game.systemId)
        return VStack(alignment: .leading, spacing: 14) {
            Text(eyebrow.uppercased())
                .font(Theme.eyebrow)
                .tracking(2.6)
                .foregroundStyle(Theme.accent)
            Text(game.title)
                .font(Theme.hero(62 * min(scale, 1.16)))
                .tracking(-1.2)
                .lineSpacing(-6)
                .foregroundStyle(Theme.text)
                .lineLimit(2)
                .minimumScaleFactor(0.55)
                .fixedSize(horizontal: false, vertical: true)
            Text(meta(game, system))
                .font(Theme.font(17 * min(scale, 1.1), .medium))
                .foregroundStyle(Theme.secondaryText)
                .lineLimit(1)
            HStack(spacing: 12) {
                Button {
                    spinToken += 1
                    actions.play(game)
                } label: { Label("Play", systemImage: "play.fill") }
                    .buttonStyle(PillButtonStyle(large: true))
                Button {
                    spinToken += 1
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { actions.details(game) }
                } label: { Text("Learn more") }
                    .buttonStyle(WhitePillStyle())
            }
            .padding(.top, 8)
            if games.count > 1 {
                HeroPager(index: $index, paused: pagerPaused, count: games.count, onFarewell: { farewellToken += 1 })
                    .padding(.top, 22)
            }
        }
        .id("text-\(game.id)")
        .transition(.opacity.combined(with: .offset(y: 10)))
    }

    private func meta(_ game: Game, _ system: SystemConfig?) -> String {
        var parts: [String] = [system?.name ?? ""]
        if let info = MetadataService.stored(for: game) {
            if let year = info.year { parts.append(year) }
            if let genre = info.genre { parts.append(genre) }
        }
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    // MARK: Loading

    private func load() async {
        guard let current = game, let system = store.system(current.systemId) else { return }
        let key = loadKey
        let loaded: BoxArtwork? = await BoxArtLoader.load(game: current, system: system, covers: store.config.covers, key: key, extras: true)
        guard !Task.isCancelled, current.id == game?.id else { return }
        if let loaded { art = loaded }
        let snapURL: URL? = await CoverService.shared.artURL(for: current, system: system, kind: .snap)
        let shot: CGImage? = await Task.detached(priority: .userInitiated) {
            snapURL.flatMap { BoxTextures.load($0, maxPixel: 1280) }
        }.value
        guard !Task.isCancelled, current.id == game?.id else { return }
        withAnimation(.easeInOut(duration: 0.6)) {
            backdrop = shot
            backdropID = key
        }
    }
}

// MARK: - Band behind the page

struct HeroBand: Equatable {
    static let space = "homeScroll"
    var minY: CGFloat
    var height: CGFloat
    var image: CGImage?
    var imageID: String
    static func == (a: HeroBand, b: HeroBand) -> Bool { a.minY == b.minY && a.height == b.height && a.imageID == b.imageID }
}

struct HeroBandKey: PreferenceKey {
    static let defaultValue: HeroBand? = nil
    static func reduce(value: inout HeroBand?, nextValue: () -> HeroBand?) { value = nextValue() ?? value }
}

/// Dark band of the home header (content column) with the game's screenshot across the whole window width
/// (greyscale, soft light 50 %), fading out softly at the bottom; follows the scrolling.
struct HeroBandBackdrop: View {
    @Environment(\.windowLeadingInset) private var lead
    let band: HeroBand?

    var body: some View {
        GeometryReader { geo in
            if let band {
                let width: CGFloat = geo.size.width + lead
                let height: CGFloat = band.height + BoxHero.fadeExtra
                ZStack(alignment: .topLeading) {
                    BoxHero.bandColor
                    if let image = band.image {
                        Image(decorative: image, scale: 1)
                            .resizable()
                            .interpolation(.medium)
                            .aspectRatio(contentMode: .fill)
                            .frame(width: width, height: height)
                            .clipped()
                            .grayscale(1)
                            .blendMode(.softLight)
                            .opacity(0.4)
                            .id(band.imageID)
                            .transition(.opacity)
                    }
                }
                .frame(width: width, height: height, alignment: .topLeading)
                .mask(BoxHero.fade)
                .offset(x: -lead, y: band.minY)
            }
        }
        .allowsHitTesting(false)
        .animation(.easeInOut(duration: 0.6), value: band?.imageID)
    }
}
