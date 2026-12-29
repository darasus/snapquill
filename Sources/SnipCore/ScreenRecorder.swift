import AVFoundation
import ScreenCaptureKit

/// One stream per recording. Both tracks and writer shutdown run on the sample queue.
public final class ScreenRecorder: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "org.snapquill.recording", qos: .userInitiated)
    private var writer: MovieWriter?
    private let stopRequest = AsyncStream<CMTime>.makeStream(bufferingPolicy: .bufferingOldest(1))
    private var failure: Error?
    private var stopping = false

    public func stop() {
        let time = CMClockGetTime(CMClockGetHostTimeClock())
        queue.async { [self] in
            guard !stopping else { return }
            stopping = true
            stopRequest.continuation.yield(time)
        }
    }

    public func record(displayID: CGDirectDisplayID, rect: CGRect, format: RecordingFormat,
                       cursor: Bool, systemAudio: Bool, movie: URL, excluding controlsID: CGWindowID,
                       windowID: CGWindowID? = nil, fps: Int = 30, longestEdge: Int = 4096,
                       quality: Double = 0.75, clicks: Bool = false,
                       content suppliedContent: SCShareableContent? = nil,
                       started: @MainActor () -> Void, finishing: @MainActor () -> Void) async throws -> Int {
        let content: SCShareableContent
        if let suppliedContent { content = suppliedContent }
        else { content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true) }
        guard let display = content.displays.first(where: { $0.displayID == displayID }),
              CGRect(x: 0, y: 0, width: display.width, height: display.height).contains(rect) else {
            throw RecordingError.display
        }
        let controls = content.windows.filter { $0.windowID == controlsID }
        let filter: SCContentFilter
        let config = SCStreamConfiguration()
        let input: CGSize
        if let windowID {
            guard let window = content.windows.first(where: { $0.windowID == windowID }) else { throw RecordingError.display }
            filter = SCContentFilter(desktopIndependentWindow: window)
            input = window.frame.size
            config.ignoreShadowsSingleWindow = true
        } else {
            filter = SCContentFilter(display: display, excludingWindows: controls)
            input = rect.size
            config.sourceRect = rect
        }
        let scale = min(CGFloat(filter.pointPixelScale), CGFloat(longestEdge)/max(input.width,input.height))
        let size = format.dimensions(for: input, scale: scale)
        if #available(macOS 15, *) { config.showMouseClicks = clicks && cursor }
        config.width = Int(size.width)
        config.height = Int(size.height)
        config.minimumFrameInterval = CMTime(value: 1, timescale: format == .gif ? format.frameRate : CMTimeScale(fps))
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = cursor
        config.capturesAudio = systemAudio && format == .video
        config.sampleRate = 48000
        config.channelCount = 2
        config.queueDepth = 5

        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        if config.capturesAudio {
            try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
        }
        try queue.sync {
            writer = try MovieWriter(url: movie, size: size, systemAudio: config.capturesAudio,
                                     quality: quality, fps: Int(config.minimumFrameInterval.timescale))
        }
        do {
            try await stream.startCapture()
        } catch {
            queue.sync { writer?.cancel(); writer = nil }
            throw error
        }
        await started()
        var iterator = stopRequest.stream.makeAsyncIterator()
        let end = await iterator.next() ?? CMClockGetTime(CMClockGetHostTimeClock())
        // The system can also end a stream from its own screen-sharing menu.
        try? await stream.stopCapture()
        await finishing()
        return try await withCheckedThrowingContinuation { continuation in
            queue.async { [self] in
                guard let writer else {
                    continuation.resume(throwing: RecordingError.noFrames)
                    return
                }
                self.writer = nil
                if let failure {
                    writer.cancel()
                    continuation.resume(throwing: failure)
                } else {
                    writer.finish(at: end) { continuation.resume(with: $0) }
                }
            }
        }
    }

    public func stream(_ stream: SCStream, didStopWithError error: Error) {
        queue.async { [self] in
            // Preserve a partial recording when macOS or a disconnected display ends it.
            if writer?.frameCount == 0 { failure = error }
            stop()
        }
    }

    public func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer,
                       of type: SCStreamOutputType) {
        guard let writer, !stopping, failure == nil, sample.isValid, sample.dataReadiness == .ready else { return }
        if type == .screen {
            guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                    as? [[SCStreamFrameInfo: Any]],
                  let status = attachments.first?[.status] as? Int,
                  SCFrameStatus(rawValue: status) == .complete, sample.imageBuffer != nil else { return }
        }
        do {
            try writer.append(sample, isAudio: type == .audio)
        } catch {
            failure = error
            stop()
        }
    }

    public static func exportGIF(movie: URL, to url: URL, frameCount: Int) async throws {
        try await GIFEncoder.convert(movie: movie, to: url, frameCount: frameCount)
    }
}
