import AppKit
import AVKit
import ImageIO
import UniformTypeIdentifiers

/// Kürzt fertige Videos und wandelt sie in GIFs um. Das Original bleibt immer erhalten.
@MainActor
final class VideoEditor: NSObject, NSWindowDelegate {
    private static var editors: [VideoEditor] = []
    private let url: URL
    private let window: NSWindow
    private let playerView = AVPlayerView()
    private let status = NSTextField(labelWithString: "")
    private var buttons: [NSButton] = []
    private var range: CMTimeRange?
    private var isWorking = false { didSet { updateButtons() } }

    static func show(_ url: URL) {
        if let open = editors.first(where: { $0.url == url }) {
            NSApp.activate()
            return open.window.makeKeyAndOrderFront(nil)
        }
        editors.append(VideoEditor(url: url))
    }

    private init(url: URL) {
        self.url = url
        window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 800, height: 560), styleMask: [.titled, .closable, .resizable],
                          backing: .buffered, defer: false)
        super.init()
        playerView.player = AVPlayer(url: url)
        playerView.controlsStyle = .inline
        buttons = [NSButton(title: "Anfang und Ende wählen …", target: self, action: #selector(trim)),
                   NSButton(title: "Gekürzt speichern", target: self, action: #selector(saveTrimmed)),
                   NSButton(title: "Als GIF speichern", target: self, action: #selector(saveGIF)),
                   NSButton(title: "Im Finder zeigen", target: self, action: #selector(reveal))]
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingTail
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let bar = NSStackView(views: buttons + [status])
        bar.edgeInsets = NSEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)
        let stack = NSStackView(views: [playerView, bar])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0
        playerView.setContentHuggingPriority(.defaultLow, for: .vertical)
        window.contentView = stack
        playerView.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        window.contentMinSize = CGSize(width: 680, height: 360)
        window.isReleasedWhenClosed = false
        window.title = url.lastPathComponent
        window.delegate = self
        updateButtons()
        window.center()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless() // Auch wenn gerade eine andere App aktiv ist.
    }

    func windowWillClose(_ notification: Notification) {
        playerView.player?.pause()
        Self.editors.removeAll { $0 === self }
    }

    private func updateButtons() {
        buttons.forEach { $0.isEnabled = !isWorking }
        if range == nil { buttons[1].isEnabled = false }
    }

    @objc private func reveal() { NSWorkspace.shared.activateFileViewerSelecting([url]) }

    @objc private func trim() {
        guard playerView.canBeginTrimming else { return status.stringValue = "Das Video lädt noch" }
        isWorking = true
        playerView.beginTrimming { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                if result == .okButton, let item = self.playerView.player?.currentItem {
                    let start = item.reversePlaybackEndTime.isNumeric ? item.reversePlaybackEndTime : .zero
                    let end = item.forwardPlaybackEndTime.isNumeric ? item.forwardPlaybackEndTime : item.duration
                    self.range = CMTimeRange(start: start, end: end)
                    self.status.stringValue = String(format: "Auswahl: %.1f Sekunden", end.seconds - start.seconds)
                }
                self.isWorking = false
            }
        }
    }

    @objc private func saveTrimmed() {
        guard let range else { return }
        work("Wird gekürzt …") { [url] in try await Self.trim(url, to: range, output: Output.newFile("Video gekürzt", "mp4")) }
    }

    @objc private func saveGIF() {
        work("GIF wird erstellt …") { [url, range] in try await Self.gif(url, range: range, output: Output.newFile("Video", "gif")) }
    }

    private func work(_ message: String, _ job: @escaping () async throws -> URL) {
        playerView.player?.pause()
        isWorking = true
        status.stringValue = message
        Task {
            do {
                let file = try await job()
                let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                status.stringValue = "Gespeichert (\(Int64(size).formatted(.byteCount(style: .file))))"
                Toast.show("Gespeichert – klicken zum Anzeigen", duration: 4) { NSWorkspace.shared.activateFileViewerSelecting([file]) }
            } catch {
                status.stringValue = "Fehlgeschlagen: \(error.localizedDescription)"
            }
            isWorking = false
        }
    }

    nonisolated static func trim(_ url: URL, to range: CMTimeRange, output: URL) async throws -> URL {
        // Neu kodieren, damit der Schnitt genau sitzt und nicht erst beim nächsten Schlüsselbild.
        guard let session = AVAssetExportSession(asset: AVURLAsset(url: url), presetName: AVAssetExportPresetHighestQuality) else {
            throw CocoaError(.fileWriteUnknown)
        }
        session.timeRange = range
        try await session.export(to: output, as: .mp4)
        return output
    }

    /// Höchstens 800 Pixel breit, 12 Bilder pro Sekunde und 300 Bilder, damit GIFs handlich bleiben.
    nonisolated static func gif(_ url: URL, range: CMTimeRange?, output: URL) async throws -> URL {
        let asset = AVURLAsset(url: url)
        let whole = CMTimeRange(start: .zero, duration: try await asset.load(.duration))
        let range = range ?? whole
        let seconds = range.duration.seconds
        guard seconds > 0 else { throw CocoaError(.fileReadCorruptFile) }
        let count = max(1, min(300, Int(seconds * 12)))
        let delay = seconds / Double(count)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 800, height: 0)
        generator.requestedTimeToleranceBefore = CMTime(seconds: delay / 2, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: delay / 2, preferredTimescale: 600)
        guard let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.gif.identifier as CFString, count, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        do {
            CGImageDestinationSetProperties(destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
            let properties = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]] as CFDictionary
            for index in 0..<count {
                let time = CMTime(seconds: range.start.seconds + Double(index) * delay, preferredTimescale: 600)
                CGImageDestinationAddImage(destination, try await generator.image(at: time).image, properties)
            }
            guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        } catch {
            try? FileManager.default.removeItem(at: output)
            throw error
        }
        return output
    }
}
