import AppKit
import AVFoundation
import ScreenCaptureKit

/// Nimmt einen Bildschirmbereich als MP4 auf.
@MainActor
final class VideoRecorder: NSObject, SCStreamDelegate, SCRecordingOutputDelegate {
    private let url: URL
    private let onFinish: (Result<URL, Error>) -> Void
    private var stream: SCStream?
    private var border: NSPanel?
    private var isFinished = false
    private(set) var startDate: Date?

    init(url: URL, onFinish: @escaping (Result<URL, Error>) -> Void) {
        self.url = url
        self.onFinish = onFinish
    }

    /// H.264 läuft überall, reicht aber nur bis 4K. Darüber HEVC.
    nonisolated static func codec(width: Int, height: Int) -> AVVideoCodecType {
        width <= 4096 && height <= 2304 ? .h264 : .hevc
    }

    /// `frame` in Cocoa-Koordinaten auf `screen`.
    func start(frame: CGRect, screen: NSScreen, systemAudio: Bool, microphone: Bool, clicks: Bool = false) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == screen.displayID }) else { throw ScreenCapture.NoDisplay() }
        let config = SCStreamConfiguration()
        config.sourceRect = CGRect(x: frame.minX - screen.frame.minX, y: screen.frame.maxY - frame.maxY,
                                   width: frame.width, height: frame.height)
        // Videocodecs brauchen gerade Seitenlängen.
        config.width = max(2, Int(frame.width * screen.backingScaleFactor) / 2 * 2)
        config.height = max(2, Int(frame.height * screen.backingScaleFactor) / 2 * 2)
        config.minimumFrameInterval = CMTime(value: 1, timescale: 60)
        config.showsCursor = true
        config.showMouseClicks = clicks
        config.capturesAudio = systemAudio
        config.captureMicrophone = microphone

        let output = SCRecordingOutputConfiguration()
        output.outputURL = url
        output.outputFileType = .mp4
        output.videoCodecType = Self.codec(width: config.width, height: config.height)

        let stream = SCStream(filter: SCContentFilter(display: display, excludingWindows: []), configuration: config, delegate: self)
        try stream.addRecordingOutput(SCRecordingOutput(configuration: output, delegate: self))
        self.stream = stream
        try await stream.startCapture()
        startDate = Date()
        border = AreaBorder.show(around: frame, color: .systemRed)
    }

    func stop() {
        border?.orderOut(nil)
        guard let stream else { return }
        Task {
            do { try await stream.stopCapture() } catch { finish(error) }
        }
    }

    private func finish(_ error: Error?) {
        guard !isFinished else { return }
        isFinished = true
        border?.orderOut(nil)
        stream = nil
        if let error { onFinish(.failure(error)) } else { onFinish(.success(url)) }
    }

    nonisolated func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        Task { @MainActor in finish(nil) }
    }

    nonisolated func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
        Task { @MainActor in finish(error) }
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        // Beim Stoppen über die macOS-Menüleiste wird die Datei noch abgeschlossen; darauf kurz warten.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            finish(error)
        }
    }
}
