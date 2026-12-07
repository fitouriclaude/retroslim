import AppKit
import SwiftUI

// Parts of the game page for free games that aren't on the Mac yet (opened from the Free games portal):
// same page as every other game, with “Get” instead of “Play” and the source's own details.

/// Play bar of a free game: Get (with progress), source, licence, size.
struct OfferBar: View {
    @Environment(ConfigStore.self) private var store
    @Environment(LibraryStore.self) private var library
    @Environment(HomebrewService.self) private var homebrew
    @Environment(EmulatorInstaller.self) private var installer
    let item: FreeItem

    var body: some View {
        let ops = FreeOps(store: store, library: library, homebrew: homebrew, installer: installer)
        let state: FreeState = ops.state(item)
        HStack(spacing: 30) {
            FreeGetButton(item: item, large: true)
            if case .failed(let message) = state {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(Theme.font(13, .medium))
                    .foregroundStyle(.orange)
                    .lineLimit(2)
                    .frame(maxWidth: 320, alignment: .leading)
            } else {
                stat("LICENCE", item.licence)
                if let size = ops.size(item) { stat("SIZE", size) }
            }
            Spacer()
            Label("Free & legal", systemImage: "checkmark.seal.fill")
                .font(Theme.font(12.5, .semibold))
                .foregroundStyle(FreeCategory.homebrew.tint)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(FreeCategory.homebrew.tint.opacity(0.14), in: Capsule())
                .legalInfo()
        }
        .task { if item.adventure != nil { FreeAdventures.shared.loadSizesIfNeeded() } }
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(Theme.font(11, .bold)).tracking(0.6).foregroundStyle(Theme.secondaryText)
            Text(value).font(Theme.font(14, .semibold)).lineLimit(1)
        }
    }
}

/// Description, adventure options and screenshots from the source.
struct OfferOverview: View {
    let item: FreeItem
    let game: Game
    /// Installed: fall back to the title screen / in-game pictures of the normal sources
    var showsGameScreens = false

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            if let summary = item.summary, !summary.isEmpty {
                InEnglish(summary) { FoldingText(text: $0, lines: 6) }.id(item.id + "-" + String(summary.count))
            } else {
                Text("The makers were too busy making the game to describe it. The screenshots and the source page tell more.")
                    .foregroundStyle(Theme.secondaryText)
            }
            if let adventure = item.adventure { AdventureOptions(adventure: adventure) }
            if !item.screenshots.isEmpty {
                OfferScreens(urls: item.screenshots)
            } else if showsGameScreens {
                GameScreens(game: game)
            }
        }
    }
}

/// Language choice, note and age hint of a free adventure.
private struct AdventureOptions: View {
    let adventure: FreeAdventure
    private var service: FreeAdventures { FreeAdventures.shared }

    var body: some View {
        let _ = service.revision
        let chosen: String = service.language(for: adventure)
        HStack(alignment: .center, spacing: 14) {
            if adventure.languages.count > 1 {
                Menu {
                    ForEach(adventure.languages, id: \.self) { code in
                        Button {
                            service.setLanguage(code, for: adventure)
                        } label: {
                            if code == chosen {
                                Label(Self.name(code), systemImage: "checkmark")
                            } else {
                                Text(Self.name(code))
                            }
                        }
                    }
                } label: {
                    Label("Language: " + Self.name(chosen), systemImage: "globe")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Which version to download")
            } else {
                Label(Self.name(chosen), systemImage: "globe")
                    .font(Theme.font(13, .semibold))
                    .foregroundStyle(Theme.secondaryText)
            }
            if adventure.mature {
                Text("18+")
                    .font(Theme.font(11.5, .heavy))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Color.red.opacity(0.18), in: Capsule())
                    .foregroundStyle(.red)
                    .help("Adult themes")
            }
            Spacer(minLength: 0)
        }
        if let note = adventure.note {
            Label(note, systemImage: "info.circle")
                .font(Theme.font(13))
                .foregroundStyle(Theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    static func name(_ code: String) -> String { FreeAdventure.languageNames[code] ?? code.uppercased() }
}

/// The source's screenshots, side by side (pixel-sharp, never cropped).
struct OfferScreens: View {
    let urls: [URL]
    @State private var images: [Int: NSImage] = [:]

    var body: some View {
        let shown: [URL] = Array(urls.prefix(3))
        HStack(alignment: .top, spacing: 18) {
            ForEach(shown.indices, id: \.self) { i in
                ZStack {
                    Color.black
                    if let image = images[i] {
                        Image(nsImage: image).resizable().interpolation(.none).aspectRatio(contentMode: .fit)
                            .transition(.opacity)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                }
                .aspectRatio(4.0 / 3.0, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1) }
                // minWidth 0: a fitted picture would otherwise report its pixel size as its smallest width
                .frame(minWidth: 0, maxWidth: .infinity)
            }
            if shown.count == 1 { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
        }
        .animation(.easeOut(duration: 0.25), value: images.count)
        .task(id: urls) {
            images = [:]
            for (i, url) in shown.enumerated() {
                if let reply = try? await CoverService.get(url), reply.1 == 200, let image = NSImage(data: reply.0) {
                    images[i] = image
                }
            }
        }
    }
}

/// Right column: what the source tells about the release.
struct OfferFacts: View {
    @Environment(ConfigStore.self) private var store
    let item: FreeItem

    var body: some View {
        var rows: [(String, String)] = []
        if let maker = item.maker { rows.append(("Made by", maker)) }
        if let year = item.year { rows.append(("Released", year)) }
        if let genre = item.adventure?.genre { rows.append(("Genre", genre)) }
        rows.append(("System", store.system(item.systemId)?.name ?? item.badge))
        if let adventure = item.adventure, adventure.languages.count > 1 {
            let names: [String] = adventure.languages.map { FreeAdventure.languageNames[$0] ?? $0.uppercased() }
            rows.append(("Languages", names.joined(separator: ", ")))
        }
        rows.append(("Licence", item.licence))
        rows.append(("Price", "Free"))
        return InfoTable(rows: rows)
    }
}

/// The source's pages – and, once the game is on the Mac, “Remove”.
struct OfferLinks: View {
    @Environment(ConfigStore.self) private var store
    @Environment(LibraryStore.self) private var library
    @Environment(HomebrewService.self) private var homebrew
    @Environment(EmulatorInstaller.self) private var installer
    let item: FreeItem
    let removable: Bool
    @State private var confirm = false

    var body: some View {
        HStack(spacing: 12) {
            ForEach(item.links, id: \.self) { link in
                Link(destination: link.url) { Label(link.label, systemImage: link.icon) }
                    .buttonStyle(PillButtonStyle(prominent: false))
                    .help(link.url.absoluteString)
            }
            if removable {
                Button { confirm = true } label: { Label("Remove", systemImage: "trash") }
                    .buttonStyle(PillButtonStyle(prominent: false))
                    .help("Move the game file to the Trash – you can get it again any time")
                    .confirmationDialog("Remove “\(item.title)”?", isPresented: $confirm) {
                        Button("Move to Trash", role: .destructive) {
                            FreeOps(store: store, library: library, homebrew: homebrew, installer: installer).remove(item)
                        }
                    } message: {
                        Text("Save states and settings stay. You can get the game again from Free games.")
                    }
            }
            if !removable { Spacer() }
        }
    }
}
