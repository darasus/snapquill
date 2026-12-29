import AVFoundation
import CoreImage

public struct VideoEdit: Equatable, Sendable {
    public var start: Double = 0
    public var end: Double = 0
    public var zoom = 1.0
    public var x = 0.5
    public var y = 0.5
    public var padding = 0.0
    public var backdrop = 0
    public var ratio = 0.0
    public var blur = 0.0

    public init() {}

    public func timeRange(duration: Double) throws -> CMTimeRange {
        let finish = end == 0 ? duration : min(duration, end)
        guard start >= 0, finish.isFinite, finish-start > 0.01 else { throw RecordingError.noFrames }
        return CMTimeRange(start: CMTime(seconds: start, preferredTimescale: 60000),
                           end: CMTime(seconds: finish, preferredTimescale: 60000))
    }

    public func outputSize(_ source: CGSize) -> CGSize {
        guard ratio > 0 else { return source }
        let edge = min(2160, max(source.width, source.height))
        return CGSize(width: max(2, floor(edge*min(1,ratio)/2)*2),
                      height: max(2, floor(edge*min(1,1/ratio)/2)*2))
    }

    public func composition(asset: AVAsset, size: CGSize, fps: Int = 30,
                            overlay: (@Sendable (CIImage, Double) -> CIImage)? = nil) -> AVVideoComposition {
        let target = CGRect(origin: .zero, size: outputSize(size))
        let video = AVMutableVideoComposition(asset: asset) { request in
            let time = request.compositionTime.seconds
            let input = overlay?(request.sourceImage, time) ?? request.sourceImage
            let bounds = input.extent
            let fit = min(target.width/bounds.width, target.height/bounds.height)*(1-padding)
            let amount = min(1, max(0, min(time-start, end-time)/0.38))
            let factor = 1+(zoom-1)*amount*amount*(3-2*amount)
            let scale = fit*factor
            let tx = target.midX - bounds.midX*fit - (bounds.width*x+bounds.minX)*(scale-fit)
            let ty = target.midY - bounds.midY*fit - (bounds.height*(1-y)+bounds.minY)*(scale-fit)
            let crop = CGRect(x: target.midX-bounds.width*fit/2, y: target.midY-bounds.height*fit/2,
                              width: bounds.width*fit, height: bounds.height*fit)
            var screen = input.transformed(by: .init(a: scale, b: 0, c: 0, d: scale, tx: tx, ty: ty))
            if blur > 0 && amount > 0 && amount < 1 {
                screen = screen.clampedToExtent().applyingFilter("CIMotionBlur", parameters: [kCIInputRadiusKey: blur])
            }
            let colors: [(CIColor, CIColor)] = [
                (.black,.black), (.white,.white),
                (CIColor(red: 0.16, green: 0.18, blue: 0.57), CIColor(red: 0.98, green: 0.4, blue: 0.47)),
                (CIColor(red: 0.02, green: 0.4, blue: 0.7), CIColor(red: 0.35, green: 0.95, blue: 0.77))
            ]
            let pair = colors[colors.indices.contains(backdrop) ? backdrop : 0]
            let bg = CIFilter(name: "CILinearGradient", parameters: [
                "inputPoint0": CIVector(x: 0, y: target.height), "inputPoint1": CIVector(x: target.width, y: 0),
                "inputColor0": pair.0, "inputColor1": pair.1
            ])!.outputImage!.cropped(to: target)
            request.finish(with: screen.cropped(to: crop).composited(over: bg).cropped(to: target), context: nil)
        }
        video.renderSize = target.size
        video.frameDuration = CMTime(value: 1, timescale: CMTimeScale(max(1, fps)))
        return video
    }

    public static func export(_ asset: AVAsset, composition: AVVideoComposition?, range: CMTimeRange, to url: URL) async throws {
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
            throw RecordingError.encoding
        }
        session.timeRange = range
        session.videoComposition = composition
        session.outputFileType = .mp4
        session.outputURL = url
        session.shouldOptimizeForNetworkUse = true
        await session.export()
        guard session.status == .completed else { throw session.error ?? RecordingError.encoding }
    }

    /// Keep the system audio track while mixing in the mic and compositing the camera.
    public static func combine(_ url: URL, microphone: URL?, camera: URL?, fps: Int, to output: URL) async throws {
        let base = AVURLAsset(url: url)
        let duration = try await base.load(.duration)
        let range = CMTimeRange(start: .zero, duration: duration)
        let result = AVMutableComposition()
        func add(_ asset: AVAsset, _ kind: AVMediaType, required: Bool) async throws -> AVMutableCompositionTrack? {
            guard let track = try await asset.loadTracks(withMediaType: kind).first else {
                if required { throw RecordingError.noFrames }
                return nil
            }
            let available = try await track.load(.timeRange)
            guard let next = result.addMutableTrack(withMediaType: kind, preferredTrackID: kCMPersistentTrackID_Invalid) else {
                throw RecordingError.encoding
            }
            try next.insertTimeRange(CMTimeRange(start: available.start, duration: min(duration, available.duration)),
                                     of: track, at: .zero)
            return next
        }
        guard let screen = try await add(base, .video, required: true) else { throw RecordingError.noFrames }
        _ = try await add(base, .audio, required: false)
        if let microphone { _ = try await add(AVURLAsset(url: microphone), .audio, required: true) }
        var layout: AVMutableVideoComposition?
        if let camera, let face = try await add(AVURLAsset(url: camera), .video, required: true) {
            let video = AVMutableVideoComposition()
            let size = try await screen.load(.naturalSize)
            let inset = try await face.load(.naturalSize)
            let scale = min(0.26*size.width/inset.width, 0.34*size.height/inset.height)
            let margin = min(size.width,size.height)*0.035
            video.renderSize = size
            video.frameDuration = CMTime(value: 1, timescale: CMTimeScale(fps))
            let position = AVMutableVideoCompositionLayerInstruction(assetTrack: face)
            position.setTransform(.init(a: scale, b: 0, c: 0, d: scale,
                                        tx: size.width-inset.width*scale-margin, ty: size.height-inset.height*scale-margin), at: .zero)
            let instruction = AVMutableVideoCompositionInstruction()
            instruction.timeRange = range
            instruction.layerInstructions = [position, AVMutableVideoCompositionLayerInstruction(assetTrack: screen)]
            video.instructions = [instruction]
            layout = video
        }
        try await export(result, composition: layout, range: range, to: output)
    }
}
