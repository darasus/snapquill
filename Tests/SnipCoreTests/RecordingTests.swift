import AVFoundation
import ImageIO
import XCTest
@testable import SnipCore

final class RecordingTests: XCTestCase {
    func testH264QualityAndFrameRateTargets() throws {
        let size = CGSize(width: 1920, height: 1080)
        let rates = [0.45, 0.75, 0.95].map { MovieWriter.bitRate(size: size, fps: 30, quality: $0) }
        XCTAssertLessThan(rates[0], rates[1])
        XCTAssertLessThan(rates[1], rates[2])
        XCTAssertEqual(MovieWriter.bitRate(size: size, fps: 60, quality: 0.75), rates[1]*2)
        for quality in [0.45, 0.75, 0.95] {
            let movie = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
            defer { try? FileManager.default.removeItem(at: movie) }
            let writer = try MovieWriter(url: movie, size: size, systemAudio: false, quality: quality)
            writer.cancel()
        }
    }

    func testRetinaAndPortraitSizes() {
        let size = CGSize(width: 2560, height: 1440)
        XCTAssertEqual(RecordingFormat.video.dimensions(for: size, scale: 2), CGSize(width: 4096, height: 2304))
        XCTAssertEqual(RecordingFormat.gif.dimensions(for: size, scale: 2), CGSize(width: 1280, height: 720))
        XCTAssertEqual(RecordingFormat.video.dimensions(for: CGSize(width: 1440, height: 2560), scale: 2),
                       CGSize(width: 2304, height: 4096))
        XCTAssertEqual(RecordingFormat.video.dimensions(for: CGSize(width: 501, height: 399), scale: 1),
                       CGSize(width: 500, height: 398))
    }

    private func frame(at time: CMTime, white: Bool) throws -> CMSampleBuffer {
        var buffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(nil, 160, 96, kCVPixelFormatType_32BGRA, nil, &buffer)
        XCTAssertEqual(status, kCVReturnSuccess)
        let pixels = try XCTUnwrap(buffer)
        CVPixelBufferLockBaseAddress(pixels, [])
        memset(CVPixelBufferGetBaseAddress(pixels), white ? 255 : 0, CVPixelBufferGetDataSize(pixels))
        CVPixelBufferUnlockBaseAddress(pixels, [])
        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: pixels, formatDescriptionOut: &format)
        return try CMSampleBuffer(imageBuffer: pixels, formatDescription: XCTUnwrap(format),
                                  sampleTiming: .init(duration: .invalid, presentationTimeStamp: time, decodeTimeStamp: .invalid))
    }

    private func finish(_ writer: MovieWriter, at time: CMTime) async throws -> Int {
        try await withCheckedThrowingContinuation { continuation in
            writer.finish(at: time) { continuation.resume(with: $0) }
        }
    }

    func testNoFrames() async throws {
        let movie = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        defer { try? FileManager.default.removeItem(at: movie) }
        let writer = try MovieWriter(url: movie, size: CGSize(width: 160, height: 96), systemAudio: false)
        do {
            _ = try await finish(writer, at: .zero)
            XCTFail("Accepted an empty recording")
        } catch RecordingError.noFrames {}
    }

    func testRecordingExportAndReplacement() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let source = dir.appendingPathComponent("source.mp4")
        let destination = dir.appendingPathComponent("saved.mp4")
        for value in [Data([1]), Data([2])] {
            try value.write(to: source)
            try await Files.exportRecording(source, to: destination)
            XCTAssertEqual(try Data(contentsOf: destination), value)
            XCTAssertEqual(try Data(contentsOf: source), value)
        }
        try FileManager.default.removeItem(at: source)
        do {
            try await Files.exportRecording(source, to: destination)
            XCTFail("Expected missing source to fail")
        } catch {
            XCTAssertEqual(try Data(contentsOf: destination), Data([2]))
        }
    }

    func testVideoWithAudio() async throws {
        let movie = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        defer { try? FileManager.default.removeItem(at: movie) }
        let writer = try MovieWriter(url: movie, size: CGSize(width: 160, height: 96), systemAudio: true)
        try writer.append(frame(at: .zero, white: true), isAudio: false)
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2))
        let pcm = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4800))
        pcm.frameLength = pcm.frameCapacity
        let channels = try XCTUnwrap(pcm.floatChannelData)
        for channel in 0..<2 {
            for i in 0..<4800 { channels[channel][i] = sin(Float(i) * 0.1) * 0.25 }
        }
        let timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 48000),
                                        presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
        let audio = try CMSampleBuffer(dataBuffer: nil, formatDescription: format.formatDescription,
                                       numSamples: 4800, sampleTimings: [timing], sampleSizes: [])
        try audio.setDataBuffer(fromAudioBufferList: pcm.audioBufferList)
        try writer.append(audio, isAudio: true)
        try writer.append(frame(at: CMTime(value: 1, timescale: 10), white: false), isAudio: false)
        _ = try await finish(writer, at: CMTime(value: 2, timescale: 10))
        let asset = AVURLAsset(url: movie)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        let descriptions = try await XCTUnwrap(tracks.first).load(.formatDescriptions)
        XCTAssertEqual(descriptions.first?.mediaSubType.rawValue, kAudioFormatMPEG4AAC)
        let mixed = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        defer { try? FileManager.default.removeItem(at: mixed) }
        try await VideoEdit.combine(movie, microphone: movie, camera: nil, fps: 30, to: mixed)
        let mixedTracks = try await AVURLAsset(url: mixed).loadTracks(withMediaType: .audio)
        XCTAssertFalse(mixedTracks.isEmpty)
    }

    func testRecordingHistoryKeepsIndependentPlayableCopiesAndThumbnails() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let movie = dir.appendingPathComponent("clip.mp4")
        let gif = dir.appendingPathComponent("clip.gif")
        let writer = try MovieWriter(url: movie, size: CGSize(width: 160, height: 96), systemAudio: false)
        try writer.append(frame(at: .zero, white: true), isAudio: false)
        try writer.append(frame(at: CMTime(value: 1, timescale: 10), white: false), isAudio: false)
        let frames = try await finish(writer, at: CMTime(value: 2, timescale: 10))
        try await GIFEncoder.convert(movie: movie, to: gif, frameCount: frames)
        let root = dir.appendingPathComponent("History")
        let store = HistoryStore(directory: root)
        let now = Date()
        let video = try await store.addRecording(movie, date: now)
        let loop = try await store.addRecording(gif, date: now.addingTimeInterval(1))
        XCTAssertEqual(video.kind, .video)
        XCTAssertEqual(loop.kind, .gif)
        let restored = try await HistoryStore(directory: root).load()
        XCTAssertEqual(restored.map(\.id), [loop.id, video.id])
        for item in restored {
            XCTAssertEqual(item.dimensions, "160 × 96")
            let preview = await store.loadThumbnail(for: item)
            XCTAssertNotNil(preview)
            let shot = await store.loadScreenshot(for: item)
            XCTAssertNil(shot)
        }
        let original = try Data(contentsOf: movie)
        try FileManager.default.removeItem(at: movie)
        XCTAssertEqual(try Data(contentsOf: store.file(for: video)), original)
        let exported = try Data(contentsOf: gif)
        XCTAssertEqual(try Data(contentsOf: store.file(for: loop)), exported)
        try await store.clear()
        XCTAssertEqual(try Data(contentsOf: gif), exported)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
    }

    func testMovieAndLoopingGIFPreserveIdleTime() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let movie = dir.appendingPathComponent("clip.mp4")
        let gif = dir.appendingPathComponent("clip.gif")
        let writer = try MovieWriter(url: movie, size: CGSize(width: 160, height: 96), systemAudio: false)
        for t in [100, 101, 101, 106] {
            try writer.append(frame(at: CMTime(value: Int64(t), timescale: 10), white: t == 101), isAudio: false)
        }
        let count = try await finish(writer, at: CMTime(value: 112, timescale: 10))
        XCTAssertEqual(count, 3)
        let asset = AVURLAsset(url: movie)
        let duration = try await asset.load(.duration)
        XCTAssertEqual(duration.seconds, 1.2, accuracy: 0.02)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let size = try await XCTUnwrap(tracks.first).load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 160, height: 96))
        try await GIFEncoder.convert(movie: movie, to: gif, frameCount: count)
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(gif as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetCount(source), 3)
        let properties = try XCTUnwrap(CGImageSourceCopyProperties(source, nil) as? [String: Any])
        let animation = try XCTUnwrap(properties[kCGImagePropertyGIFDictionary as String] as? [String: Any])
        XCTAssertEqual(animation[kCGImagePropertyGIFLoopCount as String] as? Int, 0)
        for (index, seconds) in [0.1, 0.5, 0.6].enumerated() {
            let frame = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [String: Any])
            let info = try XCTUnwrap(frame[kCGImagePropertyGIFDictionary as String] as? [String: Any])
            XCTAssertEqual(try XCTUnwrap(info[kCGImagePropertyGIFDelayTime as String] as? Double), seconds, accuracy: 0.01)
        }
    }
}

extension RecordingTests {
    func testVideoEditAndCameraComposition() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let src = dir.appendingPathComponent("source.mp4")
        let writer = try MovieWriter(url: src, size: CGSize(width: 160,height: 96), systemAudio: false)
        for i in 0..<30 {
            try writer.append(frame(at: .init(value: Int64(i),timescale: 30),white: i>14),isAudio: false)
            try await Task.sleep(for:.milliseconds(4))
        }
        _ = try await finish(writer, at: CMTime(seconds: 1,preferredTimescale: 30))
        let movie = AVURLAsset(url: src)
        var edit = VideoEdit()
        edit.ratio = 1
        edit.padding = 0.2
        edit.zoom = 1.4
        edit.blur = 3
        edit.backdrop = 2
        edit.start = 0.2
        edit.end = 0.9
        let comp = edit.composition(asset: movie, size: CGSize(width: 160,height: 96))
        let out = dir.appendingPathComponent("edited.mp4")
        try await VideoEdit.export(movie, composition: comp, range: edit.timeRange(duration: 1), to: out)
        let exported = AVURLAsset(url: out)
        let duration = try await exported.load(.duration)
        XCTAssertEqual(duration.seconds,0.7,accuracy: 0.06)
        let tracks = try await exported.loadTracks(withMediaType: .video)
        let size = try await XCTUnwrap(tracks.first).load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 160,height: 160))
        let combined = dir.appendingPathComponent("camera.mp4")
        try await VideoEdit.combine(src, microphone: nil, camera: out, fps: 30, to: combined)
        let combinedTracks = try await AVURLAsset(url: combined).loadTracks(withMediaType: .video)
        XCTAssertEqual(combinedTracks.count,1)
        edit.start = 1
        XCTAssertThrowsError(try edit.timeRange(duration: 1))
    }
}
