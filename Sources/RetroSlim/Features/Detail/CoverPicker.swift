import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// “Cover” button on the game page: pick an own image, pick a variant from the sources, or go back to the automatic cover.
/// A cover chosen here always wins and survives “Reload everything”.
struct CoverPickerButton: View {
    @Environment(ConfigStore.self) private var store
    @Environment(LibraryStore.self) private var library
    let game: Game

    @State private var open = false
    @State private var loading = false
    @State private var variants: [ArtworkCandidate] = []
    @State private var hasManual = false
    @State private var message = ""

    var body: some View {
        Button { open.toggle() } label: { Label("Cover", systemImage: "photo") }
            .buttonStyle(PillButtonStyle(prominent: false))
            .popover(isPresented: $open, arrowEdge: .top) { panel }
            .task(id: game.id) { hasManual = ManualCover.url(for: game) != nil }
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Button { chooseFile() } label: { Label("Choose image file …", systemImage: "folder") }
                    .buttonStyle(.bordered)
                if hasManual {
                    Button { useAutomatic() } label: { Label("Use automatic cover", systemImage: "arrow.uturn.backward") }
                        .buttonStyle(.bordered)
                }
            }
            Text("From your sources").font(.caption).foregroundStyle(.secondary)
            if loading {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Searching…").font(.caption) }
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else if variants.isEmpty {
                Text("No other images found. This one’s camera-shy.").font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 60)
            } else {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(104), spacing: 10), count: 4), spacing: 12) {
                        ForEach(variants) { candidate in
                            Button { pick(candidate) } label: { tile(candidate) }
                                .buttonStyle(.plain)
                        }
                    }
                }
                .frame(height: 300)
            }
            if !message.isEmpty { Text(message).font(.caption).foregroundStyle(.orange) }
        }
        .padding(16)
        .frame(width: 490)
        .task(id: open) {
            guard open else { return }
            message = ""
            hasManual = ManualCover.url(for: game) != nil
            guard variants.isEmpty, let system = store.system(game.systemId) else { return }
            loading = true
            variants = await CoverService.shared.variants(for: game, system: system, covers: store.config.covers)
            loading = false
        }
    }

    private func tile(_ candidate: ArtworkCandidate) -> some View {
        VStack(spacing: 4) {
            AsyncImage(url: candidate.url) { phase in
                switch phase {
                case .success(let image): image.resizable().aspectRatio(contentMode: .fit)
                case .failure: Image(systemName: "photo").foregroundStyle(.secondary)
                default: ProgressView().controlSize(.small)
                }
            }
            .frame(width: 104, height: 140)
            .background(Color.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 6))
            Text(ArtworkRegistry.label(candidate.source)).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
    }

    // MARK: Actions

    private func chooseFile() {
        open = false
        DispatchQueue.main.async {
            let panel = NSOpenPanel()
            panel.allowedContentTypes = [.image]
            panel.allowsMultipleSelection = false
            panel.message = "Choose a cover image for \(game.title)"
            guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else { return }
            save(data)
        }
    }

    private func pick(_ candidate: ArtworkCandidate) {
        Task {
            var data = candidate.data
            if data == nil, let loaded = try? await CoverService.get(candidate.url), loaded.1 == 200 { data = loaded.0 }
            guard let data, CoverService.isImage(data) else { message = "Could not load that image."; return }
            save(data)
            open = false
        }
    }

    private func save(_ data: Data) {
        guard CoverService.isImage(data) else { message = "That file is not an image."; return }
        do {
            try ManualCover.set(data, for: game)
            hasManual = true
            refresh()
        } catch {
            message = "Saving failed: \(error.localizedDescription)"
        }
    }

    private func useAutomatic() {
        ManualCover.remove(for: game)
        hasManual = false
        open = false
        refresh()
    }

    private func refresh() {
        ImageLoader.shared.removeAll()
        library.coverReloadToken += 1
    }
}
