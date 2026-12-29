import AppKit
import SwiftUI
import AVFoundation
import SnipCore
import CoreImage

/// Effects exist only for the current export. No raw text, event objects or event log is saved.
@MainActor
final class PointerMonitor {
    let choice: RecordingSelection
    let draw: Bool
    private var origin = 0.0
    private var timer: Timer?
    private var keyboard: Any?
    private var lastDown = false
    private var points: [PointerTimeline.Point] = []
    private var keys: [PointerTimeline.Badge] = []
    private var lastKey = -1.0

    init(choice: RecordingSelection, draw: Bool) {
        self.choice = choice
        self.draw = draw
    }

    func start() {
        origin = ProcessInfo.processInfo.systemUptime
        if draw || (choice.options.clicks && choice.windowID == nil) {
            sample()
            timer = Timer.scheduledTimer(withTimeInterval: 1.0/60, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.sample() }
            }
        }
        if choice.options.shortcuts {
            keyboard = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard !event.isARepeat, event.modifierFlags.contains(.command) else { return }
                let flags = event.modifierFlags
                // Only known command key codes. Never read arbitrary typed characters.
                let names: [UInt16:String] = [0:"A",1:"S",2:"D",3:"F",6:"Z",7:"X",8:"C",9:"V",12:"Q",
                    13:"W",14:"E",15:"R",16:"Y",17:"T",31:"O",35:"P",37:"L",40:"K",45:"N",
                    46:"M",36:"↩",48:"⇥",49:"Space",123:"←",124:"→",125:"↓",126:"↑"]
                guard let name = names[event.keyCode] else { return }
                let label = (flags.contains(.control) ? "⌃" : "") + (flags.contains(.option) ? "⌥" : "")
                    + (flags.contains(.shift) ? "⇧" : "") + "⌘" + name
                self?.badge(label)
            }
        }
    }

    private var elapsed: Double { ProcessInfo.processInfo.systemUptime - origin }
    private var location: CGPoint? {
        let m = NSEvent.mouseLocation
        let rect = choice.rect
        let p = CGPoint(x: m.x-choice.screen.frame.minX, y: choice.screen.frame.maxY-m.y)
        guard rect.contains(p) else { return nil }
        return CGPoint(x: (p.x-rect.minX)/rect.width, y: 1-(p.y-rect.minY)/rect.height)
    }

    private func sample() {
        guard timer != nil || points.isEmpty else { return }
        let down = NSEvent.pressedMouseButtons & 3 != 0
        defer { lastDown = down }
        let click = down && !lastDown
        guard let p = location else {
            if points.last?.visible == true { points.append(.init(time: elapsed, position: .zero, click: false, visible: false)) }
            return
        }
        if !click && points.last?.visible == true && points.last?.position == p,
           let previous = points.last, elapsed-previous.time < 0.1 { return }
        points.append(.init(time: elapsed, position: p, click: click, visible: true))
    }

    private func badge(_ label: String) {
        guard location != nil, elapsed - lastKey > 0.05 else { return }
        lastKey = elapsed
        let attrs: [NSAttributedString.Key:Any] = [.font: NSFont.systemFont(ofSize: 36, weight: .semibold),
                                                  .foregroundColor: NSColor.white]
        let image = NSImage(size: .init(width: 280, height: 74), flipped: false) { rect in
            NSColor.black.withAlphaComponent(0.78).setFill()
            NSBezierPath(roundedRect: rect, xRadius: 18, yRadius: 18).fill()
            let size = label.size(withAttributes: attrs)
            label.draw(at: CGPoint(x: rect.midX-size.width/2, y: rect.midY-size.height/2), withAttributes: attrs)
            return true
        }
        if let pixels = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            keys.append(.init(time: elapsed, image: CIImage(cgImage: pixels)))
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let keyboard { NSEvent.removeMonitor(keyboard); self.keyboard = nil }
    }

    func timeline() -> PointerTimeline? {
        guard !points.isEmpty || !keys.isEmpty else { return nil }
        let arrow = NSCursor.arrow.image.cgImage(forProposedRect: nil, context: nil, hints: nil)
        return PointerTimeline(points: points, keys: keys, cursor: draw ? arrow.map { CIImage(cgImage: $0) } : nil,
                               zoom: choice.options.zoom, clicks: choice.options.clicks, smooth: choice.options.smooth)
    }
}

struct PointerTimeline: @unchecked Sendable {
    struct Point { let time: Double; let position: CGPoint; let click, visible: Bool }
    struct Badge { let time: Double; let image: CIImage }
    let points: [Point]
    let keys: [Badge]
    let cursor: CIImage?
    var zoom, clicks, smooth: Bool
    var pointerSize = 1.0

    func composition(asset: AVAsset, size: CGSize, fps: Int) -> AVVideoComposition {
        VideoEdit().composition(asset: asset, size: size, fps: fps) { image, time in
            draw(on: image, at: time)
        }
    }

    private func cursorPoint(at i: Int, time: Double) -> CGPoint {
        let p = points[i].position
        guard smooth, !points[i].click else { return p }
        var x = p.x, y = p.y, weight = 1.0
        for index in max(0,i-5)...min(i+5,points.count-1) where index != i && points[index].visible {
            let w = max(0, 1-abs(points[index].time-time)*10)
            x += points[index].position.x*w
            y += points[index].position.y*w
            weight += w
        }
        return CGPoint(x: x/weight, y: y/weight)
    }

    private func index<T>(_ items: [T], time: Double, _ key: KeyPath<T,Double>) -> Int? {
        var low = 0, high = items.count
        while low < high {
            let mid = (low+high)/2
            if items[mid][keyPath: key] <= time { low = mid+1 } else { high = mid }
        }
        return low == 0 ? nil : low-1
    }

    func draw(on input: CIImage, at time: Double) -> CIImage {
        var image = input
        let rect = image.extent
        func position(_ p: Point) -> CGPoint {
            CGPoint(x: rect.width*p.position.x, y: rect.height*p.position.y)
        }
        if let i = index(points, time: time, \.time) {
            if let cursor, points[i].visible {
                let unit = cursorPoint(at: i, time: time)
                let p = CGPoint(x: unit.x*rect.width, y: unit.y*rect.height)
                let s = pointerSize*max(18,rect.height*0.034)/cursor.extent.height
                image = cursor.transformed(by: .init(a: s,b: 0,c: 0,d: s,tx: p.x,ty: p.y-cursor.extent.height*s)).composited(over: image)
            }
            for j in stride(from: i, through: 0, by: -1) {
                let age = time-points[j].time
                if age > 2.2 { break }
                guard points[j].click else { continue }
                let p = position(points[j])
                if clicks && age < 0.45 {
                    let r = max(14, rect.height*0.025)*(1+age)
                    let ring = CIFilter(name: "CIRadialGradient", parameters: [
                        "inputCenter": CIVector(cgPoint: p), "inputRadius0": r*0.8, "inputRadius1": r,
                        "inputColor0": CIColor(red: 1, green: 0.32, blue: 0.18, alpha: 0.7*(1-age/0.45)),
                        "inputColor1": CIColor.clear
                    ])!.outputImage!.cropped(to: rect)
                    image = ring.composited(over: image)
                }
                if zoom {
                    let t = min(1,min(age,2.2-age)/0.35)
                    let z = 1+0.5*t*t*(3-2*t)
                    image = image.transformed(by: .init(a: z,b: 0,c: 0,d: z,tx: p.x*(1-z),ty: p.y*(1-z)))
                }
                break
            }
        }
        if let k = index(keys, time: time, \.time), time-keys[k].time < 1.2 {
            let badge = keys[k].image
            let s = min(rect.width*0.36,rect.height*0.24)/badge.extent.width
            image = badge.transformed(by: .init(a: s,b: 0,c: 0,d: s,tx: rect.midX-badge.extent.width*s/2,ty: rect.height*0.08)).composited(over: image)
        }
        return image.cropped(to: rect)
    }
}

@MainActor
final class PointerInspector: ObservableObject {
    @Published var result: PointerTimeline {
        didSet {
            let item = player.currentItem
            item?.videoComposition = result.composition(asset: asset, size: size, fps: fps)
            player.seek(to: player.currentTime(), toleranceBefore: .zero, toleranceAfter: .zero)
        }
    }
    let player: AVPlayer
    private let asset: AVAsset
    private let size: CGSize
    private let fps: Int

    init(_ initial: PointerTimeline, asset: AVAsset, size: CGSize, fps: Int) {
        result = initial
        self.asset = asset
        self.size = size
        self.fps = fps
        let item = AVPlayerItem(asset: asset)
        item.videoComposition = initial.composition(asset: asset, size: size, fps: fps)
        player = AVPlayer(playerItem: item)
    }
}

struct PointerControls: View {
    @ObservedObject var inspector: PointerInspector
    var body: some View {
        VStack(spacing: 12) {
            MoviePlayer(player: inspector.player).frame(width: 520, height: 265)
            HStack {
                Toggle("Smooth cursor", isOn: $inspector.result.smooth)
                Toggle("Smart zoom", isOn: $inspector.result.zoom)
                Toggle("Click rings", isOn: $inspector.result.clicks)
            }.toggleStyle(.checkbox)
            Slider(value: $inspector.result.pointerSize, in: 0.6...3, step: 0.1) { Text("Pointer size") }
        }.frame(width: 520, height: 355)
    }
}
