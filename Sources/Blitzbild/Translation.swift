import AppKit
import NaturalLanguage
import SwiftUI
import Translation

/// Übersetzt erkannten Text mit den Sprachpaketen von macOS, also auf dem Gerät.
@MainActor
enum TranslationPanel {
    private static var window: NSWindow?

    static func show(_ text: String) {
        window?.close()
        window = AppWindow.show(title: "Übersetzung", size: CGSize(width: 520, height: 420), TranslationView(text: text))
    }

    nonisolated static func sourceLanguage(of text: String) -> String? {
        NLLanguageRecognizer.dominantLanguage(for: text)?.rawValue
    }

    /// Fremdes ins Deutsche, Deutsches ins Englische.
    nonisolated static func defaultTarget(for source: String?) -> String { source == "de" ? "en" : "de" }
}

private struct TranslationView: View {
    let text: String
    private let source: String?
    private static let targets = ["de", "en", "fr", "it", "es", "pt", "nl", "pl", "uk", "ru", "tr", "zh", "ja", "ko", "ar"]
    @State private var target: String
    @State private var configuration: TranslationSession.Configuration?
    @State private var result = ""
    @State private var problem: String?
    @State private var isWorking = true

    init(text: String) {
        self.text = text
        source = TranslationPanel.sourceLanguage(of: text)
        _target = State(initialValue: TranslationPanel.defaultTarget(for: source))
    }

    private func name(_ code: String) -> String { Locale(identifier: "de").localizedString(forIdentifier: code) ?? code }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(source.map { "Original (\(name($0)))" } ?? "Original").font(.headline)
            ScrollView { Text(text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                .frame(maxHeight: 130)
            Divider()
            HStack {
                Picker("Übersetzen nach", selection: $target) {
                    ForEach(Self.targets.filter { $0 != source }, id: \.self) { Text(name($0)).tag($0) }
                }
                .fixedSize()
                if isWorking { ProgressView().controlSize(.small) }
                Spacer()
                Button("Kopieren") { Toast.show(Output.copy(result) ? "Übersetzung kopiert" : "Kopieren fehlgeschlagen") }
                    .disabled(result.isEmpty)
            }
            ScrollView {
                Text(problem ?? result).foregroundStyle(problem == nil ? .primary : .secondary)
                    .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(16)
        .frame(minWidth: 420, minHeight: 320)
        .onAppear(perform: translate)
        .onChange(of: target) { translate() }
        .translationTask(configuration) { session in
            do {
                result = try await session.translate(text).targetText
                problem = nil
            } catch is CancellationError {
                return
            } catch {
                problem = "Übersetzen nicht möglich: \(error.localizedDescription)"
            }
            isWorking = false
        }
    }

    private func translate() {
        result = ""
        problem = nil
        isWorking = true
        configuration = .init(source: source.map { Locale.Language(identifier: $0) }, target: Locale.Language(identifier: target))
    }
}

/// Normales Fenster für die Menüleisten-App.
@MainActor
enum AppWindow {
    static func show<Content: View>(title: String, size: CGSize, _ content: Content) -> NSWindow {
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled, .closable, .resizable],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = title
        window.contentView = NSHostingView(rootView: content)
        window.setContentSize(size)
        window.center()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless() // Auch wenn gerade eine andere App aktiv ist.
        return window
    }
}
