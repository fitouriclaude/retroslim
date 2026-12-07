import CryptoKit
import NaturalLanguage
import SwiftUI
#if canImport(Translation)
import Translation
#endif

/// Game descriptions are always shown in English: non-English text is translated on the Mac with Apple's
/// Translation framework (macOS 15+, offline after the language is downloaded once) and cached.
enum TranslationCache {
    private static var file: JSONFileStore<[String: String]> { .cache("translations-en.json") }
    @MainActor private static var store: [String: String] = {
        file.load() ?? [:]
    }()

    static func key(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    @MainActor static func get(_ text: String) -> String? { store[key(text)] }

    @MainActor static func set(_ text: String, _ english: String) {
        store[key(text)] = english
        file.save(store)
    }

    /// Dominant language code (“es”, “de” …) or nil when unsure.
    static func language(of text: String) -> String? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(String(text.prefix(1200)))
        guard let lang = recognizer.dominantLanguage, lang != .undetermined else { return nil }
        let confidence = recognizer.languageHypotheses(withMaximum: 1)[lang] ?? 0
        return confidence > 0.6 ? lang.rawValue : nil
    }
}

/// Wraps a view that shows `text`; hands it the English version as soon as there is one. While a foreign text is
/// being translated it is shown as a placeholder (no flash of Spanish); afterwards a small note names the source
/// language, or says that the original is shown when the Mac can't translate it.
struct InEnglish<Content: View>: View {
    let text: String
    @ViewBuilder let content: (String) -> Content
    @State private var english: String?
    @State private var status: TranslationStatus = .none

    init(_ text: String, @ViewBuilder content: @escaping (String) -> Content) {
        self.text = text
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            content(english ?? text)
                .redacted(reason: status == .pending ? .placeholder : [])
                .animation(.easeOut(duration: 0.2), value: status)
            if let note = status.note {
                Label(note, systemImage: "character.bubble")
                    .font(.caption).foregroundStyle(Theme.secondaryText)
            }
        }
        .modifier(EnglishTranslation(text: text, output: $english, status: $status))
    }
}

enum TranslationStatus: Equatable {
    case none, pending, translated(String), original(String)

    var note: String? {
        switch self {
        case .none, .pending: return nil
        case .translated(let lang): return "Translated from \(Self.name(lang))"
        case .original(let lang): return "Original text in \(Self.name(lang)) – no translation available on this Mac"
        }
    }

    static func name(_ code: String) -> String {
        Locale(identifier: "en").localizedString(forLanguageCode: code) ?? code
    }
}

struct EnglishTranslation: ViewModifier {
    let text: String
    @Binding var output: String?
    @Binding var status: TranslationStatus

    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.modifier(EnglishTranslation15(text: text, output: $output, status: $status))
        } else {
            content.task(id: text) {
                output = nil
                if let lang = TranslationCache.language(of: text), lang != "en" { status = .original(lang) } else { status = .none }
            }
        }
    }
}

@available(macOS 15.0, *)
private struct EnglishTranslation15: ViewModifier {
    let text: String
    @Binding var output: String?
    @Binding var status: TranslationStatus
    @State private var configuration: TranslationSession.Configuration?

    func body(content: Content) -> some View {
        content
            .task(id: text) {
                output = nil
                configuration = nil
                guard let lang = TranslationCache.language(of: text), lang != "en" else {
                    status = .none
                    return
                }
                if let cached = TranslationCache.get(text) {
                    output = cached
                    status = .translated(lang)
                    return
                }
                let availability = LanguageAvailability()
                let state = await availability.status(from: Locale.Language(identifier: lang), to: Locale.Language(identifier: "en"))
                guard state != .unsupported else {
                    status = .original(lang)
                    return
                }
                status = .pending
                configuration = TranslationSession.Configuration(source: Locale.Language(identifier: lang),
                                                                 target: Locale.Language(identifier: "en"))
            }
            .translationTask(configuration) { session in
                let source = text
                let lang = TranslationCache.language(of: source) ?? "?"
                do {
                    let response = try await session.translate(source)
                    let english = response.targetText
                    await MainActor.run {
                        TranslationCache.set(source, english)
                        output = english
                        status = .translated(lang)
                    }
                } catch {
                    await MainActor.run { status = .original(lang) }
                }
            }
    }
}
