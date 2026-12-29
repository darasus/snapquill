import AVFoundation
import CoreImage
import ImageIO
import UniformTypeIdentifiers

public enum RecordingFormat: String, CaseIterable {
    case video = "Video"
    case gif = "GIF"

    var frameRate: Int32 { self == .video ? 30 : 10 }

    /// Keep the entire selection, including on Retina and portrait displays.
    public func dimensions(for size: CGSize, scale: CGFloat) -> CGSize {
        let longest = max(size.width, size.height)
        let shortest = min(size.width, size.height)
        let factor = min(scale, (self == .video ? 4096 : 1280) / longest,
                         (self == .video ? 2304 : 1280) / shortest)
        func even(_ value: CGFloat) -> CGFloat { max(2, floor(value * factor / 2) * 2) }
        return CGSize(width: even(size.width), height: even(size.height))
    }
}

public enum RecordingError: LocalizedError {
    case noFrames, encoding, gif, display

    public var errorDescription: String? {
        switch self {
        case .noFrames: return "No frames were recorded. Try recording for a little longer."
        case .encoding: return "Couldn’t write the recording. Check the available disk space and try again."
        case .gif: return "Couldn’t convert the recording to a GIF."
        case .display: return "The selected display is no longer available."
        }
    }
}

/// Append and finish on the same serial queue. Keep only the compressed movie on disk,
/// even for GIFs, so recording never accumulates a screenful of pixels per frame.
final class MovieWriter {
    private let writer: AVAssetWriter
    private let video: AVAssetWriterInput
    private let audio: AVAssetWriterInput?
    private var start: CMTime?
    private var lastVideoTime: CMTime?
    private(set) var frameCount = 0

    // H.264 accepts a target bitrate on both Intel and Apple silicon. The generic
    // AVVideoQualityKey raises an Objective-C exception on some AVC encoders.
    static func bitRate(size: CGSize, fps: Int, quality: Double) -> Int {
        let bitsPerPixel = quality >= 0.95 ? 0.22 : quality >= 0.75 ? 0.13 : 0.065
        let target = size.width * size.height * Double(fps) * bitsPerPixel
        return Int(min(80_000_000, max(256_000, target.rounded())))
    }

    init(url: URL, size: CGSize, systemAudio: Bool, quality: Double = 0.75, fps: Int = 30) throws {
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height),
            AVVideoCompressionPropertiesKey: [
                AVVideoAllowFrameReorderingKey: false,
                AVVideoAverageBitRateKey: Self.bitRate(size: size, fps: fps, quality: quality)
            ]
        ])
        audio = systemAudio ? AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48000,
            AVNumberOfChannelsKey: 2, AVEncoderBitRateKey: 160000
        ]) : nil
        for input in [video, audio].compactMap({ $0 }) {
            input.expectsMediaDataInRealTime = true
            guard writer.canAdd(input) else { throw RecordingError.encoding }
            writer.add(input)
        }
        guard writer.startWriting() else { throw writer.error ?? RecordingError.encoding }
    }

    func append(_ sample: CMSampleBuffer, isAudio: Bool) throws {
        guard writer.status == .writing else { throw writer.error ?? RecordingError.encoding }
        let time = sample.presentationTimeStamp
        guard time.isNumeric else { return }
        if isAudio {
            guard let start, time >= start, let audio, audio.isReadyForMoreMediaData else { return }
            guard audio.append(sample) else { throw writer.error ?? RecordingError.encoding }
        } else {
            guard video.isReadyForMoreMediaData, time > (lastVideoTime ?? .negativeInfinity) else { return }
            if start == nil {
                start = time
                writer.startSession(atSourceTime: time)
            }
            guard video.append(sample) else { throw writer.error ?? RecordingError.encoding }
            lastVideoTime = time
            frameCount += 1
        }
    }

    func finish(at time: CMTime, completion: @escaping (Result<Int, Error>) -> Void) {
        guard let lastVideoTime else {
            writer.cancelWriting()
            completion(.failure(RecordingError.noFrames))
            return
        }
        // ScreenCaptureKit can stop delivering frames when the display is idle.
        writer.endSession(atSourceTime: max(time, lastVideoTime + CMTime(value: 1, timescale: 30)))
        video.markAsFinished()
        audio?.markAsFinished()
        writer.finishWriting { [writer, frameCount] in
            if writer.status == .completed { completion(.success(frameCount)) }
            else { completion(.failure(writer.error ?? RecordingError.encoding)) }
        }
    }

    func cancel() {
        if writer.status == .writing { writer.cancelWriting() }
    }
}

enum GIFEncoder {
    static func convert(movie: URL, to url: URL, frameCount: Int) async throws {
        let asset = AVURLAsset(url: movie)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw RecordingError.noFrames
        }
        let duration = try await asset.load(.duration)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output),
              let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString,
                                                                 frameCount, nil) else { throw RecordingError.gif }
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? RecordingError.gif }
        CGImageDestinationSetProperties(destination, [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]
        ] as CFDictionary)
        let context = CIContext(options: [.cacheIntermediates: false])
        var current = output.copyNextSampleBuffer()
        for _ in 0..<frameCount {
            try Task.checkCancellation()
            try autoreleasepool {
                guard let frame = current, let buffer = frame.imageBuffer else {
                    throw reader.error ?? RecordingError.gif
                }
                let image = CIImage(cvPixelBuffer: buffer)
                guard let pixels = context.createCGImage(image, from: image.extent) else { throw RecordingError.gif }
                current = output.copyNextSampleBuffer()
                let next = current?.presentationTimeStamp ?? duration
                let seconds = max(0.02, (next - frame.presentationTimeStamp).seconds)
                CGImageDestinationAddImage(destination, pixels, [
                    kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: seconds]
                ] as CFDictionary)
            }
        }
        guard reader.status == .completed, CGImageDestinationFinalize(destination) else {
            throw reader.error ?? RecordingError.gif
        }
    }
}

extension Files {
    /// Stage the entire file on the destination volume before replacing an existing movie.
    /// A failed copy leaves both the previous file and the recording available for retry.
    public static func exportRecording(_ source: URL, to url: URL) async throws {
        let manager = FileManager.default
        let temp = try manager.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                   appropriateFor: url, create: true)
        defer { try? manager.removeItem(at: temp) }
        let staged = temp.appendingPathComponent(source.lastPathComponent)
        try manager.copyItem(at: source, to: staged)
        if manager.fileExists(atPath: url.path) {
            _ = try manager.replaceItemAt(url, withItemAt: staged)
        } else {
            try manager.moveItem(at: staged, to: url)
        }
    }
}
