import AppKit
import SwiftUI

/// `RetroSlim --snapshot <folder> <cover>…` – renders style samples (launch curtain) to PNG
/// without opening a window. Covers are image files; their names (without extension) become the titles.
@MainActor
enum StyleSnapshot {
    static func run(_ args: [String]) -> Int32 {
        _ = NSApplication.shared
        guard let i = args.firstIndex(of: "--snapshot"), args.count > i + 1 else { return 2 }
        let folder = URL(fileURLWithPath: args[i + 1], isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // `--snapshot <folder> --page news [width …]`: a real page, laid out in a window that is never shown
        if let p = args.firstIndex(of: "--page"), args.count > p + 1 {
            let widths: [CGFloat] = args.dropFirst(p + 2).compactMap { Double($0).map { CGFloat($0) } }
            return page(args[p + 1], widths: widths.isEmpty ? [1000, 1500] : widths, folder: folder)
        }
        let files: [URL] = args.dropFirst(i + 2).map { URL(fileURLWithPath: $0) }
        let games: [(title: String, cover: NSImage?)] = files.map { url in
            let title = url.deletingPathExtension().lastPathComponent
                .replacingOccurrences(of: #" \(.*\)"#, with: "", options: .regularExpression)
            return (title, (try? Data(contentsOf: url)).flatMap { NSImage(data: $0) })
        }
        let skins = SkinManager()
        // the app's chosen theme (the snapshot may run outside the app bundle)
        let appDefaults: UserDefaults? = Bundle.main.bundleIdentifier == "local.retrolauncher.app"
            ? UserDefaults.standard : UserDefaults(suiteName: "local.retrolauncher.app")
        if let id = appDefaults?.string(forKey: "skinID"),
           let skin = skins.skins.first(where: { $0.id == id }) { skins.select(skin) }
        let model = LaunchCurtainModel()
        model.title = games.first?.title ?? "Super Mario World"
        model.system = "Super Nintendo"
        model.year = "1994"
        model.emulator = "RetroArch"
        model.cover = games.first?.cover
        model.backdrop = games.first?.cover
        model.shown = true
        model.line = "Blowing on the cartridge …"
        write(AnyView(LaunchCurtainView(model: model).frame(width: 1280, height: 800)), to: folder.appendingPathComponent("curtain.png"))
        return 0
    }

    /// Lays a page out at the given window widths (sidebar not included) and saves what it shows. The window
    /// stays offscreen and is never ordered in; images get a few seconds to load.
    private static func page(_ name: String, widths: [CGFloat], folder: URL) -> Int32 {
        let deps = Dependencies(config: ConfigStore(), library: LibraryStore(), launcher: EmulatorLauncher(), controller: ControllerManager(),
                                textures: TextureService(), installer: EmulatorInstaller(), userData: UserDataStore(),
                                enrichment: EnrichmentService(), skins: SkinManager(), news: NewsService(), homebrew: HomebrewService())
        if let id = UserDefaults.standard.string(forKey: "skinID"), let skin = deps.skins.skins.first(where: { $0.id == id }) {
            deps.skins.select(skin)
        }
        for width in widths {
            let content: AnyView
            switch name {
            case "news":
                content = AnyView(NewsPage(openArticle: .constant(nil), category: .constant(.all)))
            case "home":
                content = AnyView(HomeView())
            case "bar":
                guard let game = deps.library.allGames.first, let system = deps.config.config.systems.first(where: { $0.id == game.systemId }) else { return 3 }
                let session = GameSession(game: game, system: system, emulatorName: "RetroArch", link: RetroArchLink(port: 55399),
                                          shaderID: "", factor: 2, fpsVisible: false)
                session.states = [0: StateThumb(image: nil, date: Date().addingTimeInterval(-600)), 2: StateThumb(image: nil, date: Date().addingTimeInterval(-86400))]
                session.shelf = .save
                content = AnyView(ZStack { Color(red: 0.2, green: 0.3, blue: 0.5); GameBarView(session: session) })
            case "splash":
                content = AnyView(SlotSplash())
            case "all":
                let games = deps.library.allGames.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
                content = AnyView(AllGamesPage(games: games, filter: .constant(""), selection: .constant(nil),
                                               columns: .constant(6), sort: .constant(.title)))
            case "setup-welcome", "setup-running", "setup-done", "setup-empty":
                let phase: FirstRunSetup.Phase = name == "setup-welcome" ? .welcome : (name == "setup-running" ? .running : .done)
                let model = FirstRunSetup.demo(phase, games: deps.library.allGames)
                model.noGames = name == "setup-empty"
                content = AnyView(OnboardingView(model: model) { _ in })
            default:
                return 2
            }
            let height: CGFloat = name.hasPrefix("setup") ? 820 : 2200
            let host = NSHostingView(rootView: content.modifier(deps).environment(PopupCenter()).environment(DetailNav())
                .environment(\.pageWidth, width).frame(width: width, height: height).background(Theme.page).preferredColorScheme(.dark))
            let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: width, height: height),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(6))
            host.layoutSubtreeIfNeeded()
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { continue }
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name)-\(Int(width)).png"))
            window.close()
        }
        return 0
    }

    private static func write(_ view: AnyView, to url: URL) {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.cgImage else { return }
        let rep = NSBitmapImageRep(cgImage: image)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
