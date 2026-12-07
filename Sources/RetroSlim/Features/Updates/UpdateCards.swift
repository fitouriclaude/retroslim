import AppKit
import SwiftUI

/// “New version” – shown once in the main window when a scheduled check finds an update (style draft A).
/// Never over a running game: RootView waits until the game is closed.
struct AppUpdateCard: View {
    let offer: AppUpdater.Offer
    @Environment(\.closePopup) private var close
    private var updater: AppUpdater { AppUpdater.shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 16) {
                AppIconTile(size: 56)
                VStack(alignment: .leading, spacing: 4) {
                    Text("New version")
                        .font(.system(size: 11, weight: .bold))
                        .tracking(0.8)
                        .textCase(.uppercase)
                        .foregroundStyle(Theme.accent)
                    Text("RetroSlim \(offer.version)")
                        .font(Theme.hero(26))
                        .tracking(-0.4)
                        .foregroundStyle(Theme.text)
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.secondaryText)
                }
            }
            if !offer.notes.isEmpty {
                NotesList(notes: Array(offer.notes.prefix(5)))
                    .padding(.top, 20)
            }
            UpdateProgressLine()
                .padding(.top, 16)
            HStack(spacing: 10) {
                Button("Skip this one") { updater.skip(); close() }
                    .buttonStyle(.borderless)
                    .foregroundStyle(Theme.secondaryText)
                Spacer()
                Button("Later") { updater.later(); close() }
                    .controlSize(.large)
                if offer.informationOnly, let url = offer.infoURL {
                    Button("Open download page") { NSWorkspace.shared.open(url); updater.later(); close() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                } else {
                    Button(busy ? "Updating …" : "Update & restart") { updater.install() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .keyboardShortcut(.defaultAction)
                        .disabled(busy)
                }
            }
            .padding(.top, 22)
        }
        .padding(28)
        .frame(width: 500)
        .themePage()
    }

    private var subtitle: String {
        let size = offer.size > 0 ? " · \(Bytes.text(offer.size))" : ""
        return "You’re on \(updater.currentVersion)\(size). Your games and settings stay put."
    }

    private var busy: Bool {
        switch updater.phase {
        case .downloading, .extracting, .installing: return true
        default: return false
        }
    }
}

/// “What’s new” – once after an update (style draft C).
struct WhatsNewCard: View {
    let entry: WhatsNew
    @Environment(\.closePopup) private var close

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Updated to \(EmulatorVersion.display(entry.version))")
                .font(.system(size: 11, weight: .bold))
                .tracking(0.8)
                .textCase(.uppercase)
                .foregroundStyle(Theme.accent)
            Text(entry.headline)
                .font(Theme.hero(30))
                .tracking(-0.5)
                .foregroundStyle(Theme.text)
                .padding(.top, 6)
            VStack(alignment: .leading, spacing: 16) {
                ForEach(entry.items.indices, id: \.self) { index in
                    WhatsNewRow(item: entry.items[index])
                }
            }
            .padding(.top, 22)
            HStack {
                Spacer()
                Button("Nice, let me play") { close() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 26)
        }
        .padding(30)
        .frame(width: 520)
        .themePage()
    }
}

private struct WhatsNewRow: View {
    let item: WhatsNew.Item

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: item.symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 36, height: 36)
                .background(Theme.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Theme.text)
                Text(item.text)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Bulleted release notes.
struct NotesList: View {
    let notes: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(notes.indices, id: \.self) { index in
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    Circle().fill(Theme.accent).frame(width: 5, height: 5).offset(y: -2)
                    Text(notes[index])
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.text.opacity(0.88))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

/// Download → install as one quiet line (only while it runs).
struct UpdateProgressLine: View {
    private var updater: AppUpdater { AppUpdater.shared }

    var body: some View {
        switch updater.phase {
        case .downloading(let done, let total):
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: total > 0 ? Double(done) / Double(total) : 0)
                    .progressViewStyle(.linear)
                Text("Downloading · \(Bytes.progress(done, total))")
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(Theme.secondaryText)
            }
        case .extracting(let fraction):
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: fraction).progressViewStyle(.linear)
                Text("Unpacking …").font(.system(size: 12)).foregroundStyle(Theme.secondaryText)
            }
        case .installing:
            Label("Installing – RetroSlim restarts in a moment.", systemImage: "arrow.triangle.2.circlepath")
                .font(.system(size: 12))
                .foregroundStyle(Theme.secondaryText)
        case .failed(let text):
            Label(text, systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 12))
                .foregroundStyle(.orange)
        default:
            EmptyView()
        }
    }
}

/// The app icon on a soft tile.
struct AppIconTile: View {
    let size: CGFloat

    var body: some View {
        Image(nsImage: NSApp.applicationIconImage ?? NSImage())
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.18), radius: 6, y: 3)
    }
}

/// Shows “New version” (a scheduled check found one) and “What’s new” (first start after an update) as popups –
/// only while no game runs; a card that arrives during a game waits until it's closed.
struct UpdatePrompts: ViewModifier {
    let popup: PopupCenter
    let gameRunning: Bool
    @State private var whatsNew: WhatsNew?
    @State private var checkedWhatsNew = false
    private var updater: AppUpdater { AppUpdater.shared }

    func body(content: Content) -> some View {
        content
            .onChange(of: updater.prompt) { show() }
            .onChange(of: gameRunning) { show() }
            .onChange(of: popup.isOpen) { show() }
            .task {
                guard !checkedWhatsNew else { return }
                checkedWhatsNew = true
                try? await Task.sleep(for: .seconds(1.2))
                whatsNew = updater.pendingWhatsNew()
                // Style check without a release: RETROSLIM_UPDATE_DEMO=whatsnew | offer
                switch ProcessInfo.processInfo.environment["RETROSLIM_UPDATE_DEMO"] {
                case "whatsnew": whatsNew = WhatsNew.entry(for: updater.currentVersion)
                case "offer":
                    let notes = (WhatsNew.entry(for: updater.currentVersion)?.items ?? []).map(\.title)
                    popup.present(AnyView(AppUpdateCard(offer: .init(version: "6.22.0", size: 14_800_000, notes: notes,
                                                                     informationOnly: false, infoURL: nil))))
                    return
                default: break
                }
                show()
            }
    }

    private func show() {
        guard !gameRunning, !popup.isOpen else { return }
        if let entry = whatsNew {
            whatsNew = nil
            popup.present(AnyView(WhatsNewCard(entry: entry)))
        } else if let offer = updater.prompt {
            popup.present(AnyView(AppUpdateCard(offer: offer)), onClose: { AppUpdater.shared.later() })
        }
    }
}
