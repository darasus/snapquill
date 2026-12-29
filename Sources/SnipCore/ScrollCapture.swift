import CoreGraphics
import Foundation

/// Compare narrow grayscale strips along the scroll axis. Retain only the new pixels
/// from each frame, and refuse a jump if there is not enough shared content.
public struct ScrollCapture {
    public enum Step { case unchanged, appended, lost, limit }
    private let horizontal: Bool
    private let width: Int
    private let height: Int
    private let samples = 48
    private var previous: [UInt8] = []
    private var parts: [CGImage] = []
    public private(set) var length = 0
    public var count: Int { parts.count }

    public init(first: CGImage, horizontal: Bool) {
        width = first.width
        height = first.height
        self.horizontal = horizontal
        parts = [first]
        length = horizontal ? width : height
        previous = strip(first)
    }

    private func strip(_ image: CGImage) -> [UInt8] {
        let w = horizontal ? width : samples, h = horizontal ? samples : height
        var pixels = [UInt8](repeating: 0, count: w*h)
        pixels.withUnsafeMutableBytes { data in
            guard let c = CGContext(data: data.baseAddress, width: w, height: h, bitsPerComponent: 8,
                                    bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return }
            c.interpolationQuality = .low
            c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        guard horizontal else { return pixels }
        var result = pixels
        for y in 0..<h {
            for x in 0..<w { result[x*h+y] = pixels[y*w+x] }
        }
        return result
    }

    public mutating func append(_ image: CGImage) -> Step {
        guard width == image.width, height == image.height else { return .lost }
        let next = strip(image)
        let size = horizontal ? width : height
        let minOverlap = max(24, size / 5)
        guard size > minOverlap else { return .lost }
        func score(_ shift: Int, stride step: Int) -> Double {
            let shared = size - shift
            let skip = shared / 14
            var error = 0, n = 0
            for row in stride(from: skip, to: shared - skip, by: max(1, shared / step)) {
                let base = row * samples
                for j in stride(from: 3, to: samples-3, by: step == 24 ? 4 : 1) {
                    let i = base + j
                    error += abs(Int(previous[i + shift*samples]) - Int(next[i]))
                    n += 1
                }
            }
            return Double(error) / Double(max(n, 1))
        }
        if score(0, stride: 240) < 0.18 { return .unchanged }
        var best = Double.infinity, delta = 0
        for offset in 1...(size - minOverlap) {
            let value = score(offset, stride: 24)
            if value < best {
                let fine = score(offset, stride: 240)
                if fine < best { best = fine; delta = offset }
                if best == 0 { break }
            }
        }
        guard delta > 0, best < 3, best < score(0, stride: 240)*0.45 else { return .lost }
        guard length + delta <= 32768, (length + delta) * (horizontal ? height : width) <= 64_000_000 else { return .limit }
        let region = horizontal ? CGRect(x: width-delta, y: 0, width: delta, height: height)
                                : CGRect(x: 0, y: height-delta, width: width, height: delta)
        guard let crop = image.cropping(to: region), let piece = Self.copyPixels(crop) else { return .lost }
        previous = next
        parts.append(piece)
        length += delta
        return .appended
    }

    private static func context(_ width: Int, _ height: Int) -> CGContext? {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    private static func copyPixels(_ image: CGImage) -> CGImage? {
        guard let c = context(image.width, image.height) else { return nil }
        c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return c.makeImage()
    }

    public func render() -> CGImage? {
        guard let c = Self.context(horizontal ? length : width, horizontal ? height : length) else { return nil }
        var offset = 0
        for part in parts {
            c.draw(part, in: CGRect(x: horizontal ? offset : 0, y: horizontal ? 0 : length-offset-part.height,
                                    width: part.width, height: part.height))
            offset += horizontal ? part.width : part.height
        }
        return c.makeImage()
    }
}
