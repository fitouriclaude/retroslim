import AppKit
import Combine
import SwiftUI

@main @MainActor
enum EntryPoint {
    static func main() {
        if CommandLine.arguments.contains("--selftest") { exit(SelfTest.run()) }
        RetroSlimApp.main()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        MainActor.assumeIsolated { FirstMouse.install() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

struct RetroSlimApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var configStore = ConfigStore()
    @State private var library = LibraryStore()
    @State private var launcher = EmulatorLauncher()
    @State private var controller = ControllerManager()
    @State private var textures = TextureService()
    @State private var installer = EmulatorInstaller()
    @State private var userData = UserDataStore()
    @State private var enrichment = EnrichmentService()
    @State private var skins = SkinManager()
    @State private var news = NewsService()
    @State private var homebrew = HomebrewService()

    var body: some Scene {
        WindowGroup("RetroSlim") {
            RootView()
                .frame(minWidth: 1000, minHeight: 680)
                .preferredColorScheme(colorScheme)
                .tint(Theme.accent)
                .modifier(dependencies)
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    configStore.reloadIfChangedOnDisk()
                }
        }
        .defaultSize(width: 1320, height: 860)
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            CommandGroup(after: .newItem) {
                Button("Bibliothek neu scannen") { library.scan(config: configStore.config) }
                    .keyboardShortcut("r", modifiers: .command)
                Button("Konfiguration öffnen") { configStore.openInEditor() }
                    .keyboardShortcut(",", modifiers: [.command, .option])
                Button("Laufendes Spiel beenden") { launcher.stop() }
                    .keyboardShortcut(".", modifiers: .command)
                Button("Spielleiste zurück nach unten") { launcher.gameBar.resetPosition() }
            }
        }

        Settings {
            SettingsView()
                .preferredColorScheme(colorScheme)
                .tint(Theme.accent)
                .id(skins.revision)
                .modifier(dependencies)
        }
    }

    private var colorScheme: ColorScheme? {
        // Ein Skin kann hell oder dunkel vorgeben, sonst gilt die Einstellung
        if let forced = skins.current.colorScheme { return forced }
        switch configStore.config.appearance {
        case "dark": return .dark
        case "light": return .light
        default: return nil
        }
    }

    private var dependencies: Dependencies {
        Dependencies(config: configStore, library: library, launcher: launcher, controller: controller, textures: textures,
                     installer: installer, userData: userData, enrichment: enrichment, skins: skins, news: news, homebrew: homebrew)
    }
}

/// Alle gemeinsamen Objekte in die Umgebung geben.
struct Dependencies: ViewModifier {
    let config: ConfigStore
    let library: LibraryStore
    let launcher: EmulatorLauncher
    let controller: ControllerManager
    let textures: TextureService
    let installer: EmulatorInstaller
    let userData: UserDataStore
    let enrichment: EnrichmentService
    let skins: SkinManager
    let news: NewsService
    let homebrew: HomebrewService

    func body(content: Content) -> some View {
        content
            .environment(config)
            .environment(library)
            .environment(launcher)
            .environment(controller)
            .environment(textures)
            .environment(installer)
            .environment(userData)
            .environment(enrichment)
            .environment(skins)
            .environment(news)
            .environment(homebrew)
    }
}
