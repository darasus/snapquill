import AppKit
import SwiftUI
import AVFoundation
import SnipCore
import ApplicationServices

/// The auxiliary camera and microphone are opened only after Record is pressed.
/// Both stop before the Save dialog or any post-processing begins.
@MainActor
final class RecordingExtras {
    let choice: RecordingSelection
    let desktop: DesktopCover
    let directory: URL
    private var mic: AVAudioRecorder?
    private var micFailed = false
    private var shutdown: Task<Void, Error>?
    private var camera: CameraTake?
    private var focusEnabled = false
    private var covered = false
    private var tracking: PointerMonitor?
    private var micURL: URL { directory.appendingPathComponent("voice.m4a") }
    private var cameraURL: URL { directory.appendingPathComponent("camera.mov") }
    private var options: RecordingOptions { choice.options }
    var drawsPointer: Bool {
        choice.format == .video && choice.cursor && choice.windowID == nil && (options.smooth || options.zoom || options.review)
    }

    init(choice: RecordingSelection, desktop: DesktopCover, directory: URL) {
        self.choice = choice
        self.desktop = desktop
        self.directory = directory
    }

    func prepare() async throws {
        if choice.format == .video {
            if options.shortcuts && !AXIsProcessTrusted() {
                throw AppIssue("Allow Snapquill under Privacy & Security → Accessibility to show command shortcuts, or turn off Show shortcuts.")
            }
            if options.mic {
                guard await AVCaptureDevice.requestAccess(for: .audio) else { throw AppIssue("Microphone access was denied.") }
                mic = try AVAudioRecorder(url: micURL, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVSampleRateKey: 48000, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 96000])
                guard mic?.prepareToRecord() == true else { throw AppIssue("Couldn’t open the microphone.") }
            }
            if options.camera {
                guard await AVCaptureDevice.requestAccess(for: .video) else { throw AppIssue("Camera access was denied.") }
                let device = CameraTake()
                camera = device
                try await device.prepare()
            }
            if drawsPointer || options.shortcuts || (options.clicks && choice.cursor && choice.windowID == nil) {
                tracking = PointerMonitor(choice: choice, draw: drawsPointer)
            }
        }
        if options.focus {
            try await runShortcut("Snapquill Focus On")
            focusEnabled = true
        }
        if options.clean && !desktop.hidden { desktop.toggle(); covered = true }
    }

    func start() {
        camera?.start(cameraURL)
        if let mic { micFailed = !mic.record() }
        tracking?.start()
    }

    // Stop input on the first stop signal, before the screen writer flushes to disk.
    // The delegate may call us again when macOS ends the stream independently.
    func endCapture() {
        guard shutdown == nil else { return }
        tracking?.stop()
        mic?.stop()
        camera?.endCapture()
        shutdown = Task { try await self.finish() }
    }

    func stop() async throws {
        endCapture()
        try await shutdown?.value
    }

    private func finish() async throws {
        if covered { desktop.toggle(); covered = false }
        let cameraResult = await camera?.finish()
        if focusEnabled {
            focusEnabled = false
            do { try await runShortcut("Snapquill Focus Off") }
            catch { NSAlert(error: error).runModal() }
        }
        try cameraResult?.get()
        if micFailed { throw AppIssue("The microphone failed to start.") }
    }

    func render(_ original: URL) async throws -> URL {
        var video = original
        if var timeline = tracking?.timeline() {
            let asset = AVURLAsset(url: original)
            guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw RecordingError.noFrames }
            let size = try await track.load(.naturalSize)
            let duration = try await asset.load(.duration)
            if options.review && drawsPointer {
                timeline = review(timeline, asset: asset, size: size)
            }
            let composition = timeline.composition(asset: asset, size: size, fps: options.fps)
            video = directory.appendingPathComponent("effects.mp4")
            try await VideoEdit.export(asset, composition: composition, range: .init(start: .zero, duration: duration), to: video)
        }
        if mic == nil && camera == nil { return video }
        let dest = directory.appendingPathComponent("composite.mp4")
        try await VideoEdit.combine(video, microphone: mic == nil ? nil : micURL, camera: camera == nil ? nil : cameraURL,
                                    fps: options.fps, to: dest)
        return dest
    }

    private func review(_ initial: PointerTimeline, asset: AVAsset, size: CGSize) -> PointerTimeline {
        let alert = NSAlert()
        alert.messageText = "Pointer effects"
        alert.informativeText = "Preview the screen track. Camera and microphone will be added on export."
        alert.addButton(withTitle: "Continue")
        let inspector = PointerInspector(initial, asset: asset, size: size, fps: options.fps)
        let view = NSHostingView(rootView: PointerControls(inspector: inspector))
        view.frame = CGRect(x: 0, y: 0, width: 520, height: 355)
        alert.accessoryView = view
        NSApp.activate()
        alert.runModal()
        inspector.player.pause()
        return inspector.result
    }

    private func runShortcut(_ name: String) async throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
        process.arguments = ["run", name]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let code: Int32 = try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { continuation.resume(returning: $0.terminationStatus) }
            do { try process.run() } catch { continuation.resume(throwing: error) }
        }
        guard code == 0 else {
            throw AppIssue("Couldn’t run “\(name)”. Check Do Not Disturb and set up both Focus shortcuts in Shortcuts.")
        }
    }
}

private final class CameraTake: NSObject, AVCaptureFileOutputRecordingDelegate, @unchecked Sendable {
    private let session = AVCaptureSession()
    private let output = AVCaptureMovieFileOutput()
    private let completion = AsyncStream<Result<Void,Error>>.makeStream()
    private var started = false

    override init() { super.init() }

    func prepare() async throws {
        guard let device = AVCaptureDevice.default(for: .video) else { throw AppIssue("No available camera.") }
        let input = try AVCaptureDeviceInput(device: device)
        session.sessionPreset = .medium
        guard session.canAddInput(input) else { throw AppIssue("Couldn’t select the camera.") }
        session.addInput(input)
        guard session.canAddOutput(output) else { throw AppIssue("Couldn’t configure camera recording.") }
        session.addOutput(output)
        await Task.detached { [self] in session.startRunning() }.value
        if !session.isRunning { throw AppIssue("Couldn’t start the camera.") }
    }

    func start(_ url: URL) {
        started = true
        output.startRecording(to: url, recordingDelegate: self)
    }

    func endCapture() {
        if started { output.stopRecording() }
    }

    func finish() async -> Result<Void,Error> {
        defer { session.stopRunning() }
        guard started else { return .success(()) }
        started = false
        var iterator = completion.stream.makeAsyncIterator()
        return await iterator.next() ?? .failure(RecordingError.noFrames)
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo outputFileURL: URL,
                    from connections: [AVCaptureConnection], error: Error?) {
        if let error { completion.continuation.yield(.failure(error)) }
        else { completion.continuation.yield(.success(())) }
        completion.continuation.finish()
    }
}
