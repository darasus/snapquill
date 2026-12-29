import SwiftUI
import ScreenCaptureKit
import SnipCore

struct ScreenArea: Codable {
    let display: CGDirectDisplayID
    let rect: CGRect
    let displaySize: CGSize

    func frame() async throws -> CGImage {
        let read = try await reader()
        return try await read()
    }

    func reader() async throws -> () async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let screen = content.displays.first(where: { $0.displayID == display }),
              displaySize == CGSize(width: screen.width, height: screen.height),
              CGRect(origin: .zero, size: displaySize).contains(rect) else { throw RecordingError.display }
        let filter = SCContentFilter(display: screen, excludingWindows: [])
        let config = SCStreamConfiguration()
        config.sourceRect = rect
        config.width = Int(rect.width * CGFloat(filter.pointPixelScale))
        config.height = Int(rect.height * CGFloat(filter.pointPixelScale))
        config.showsCursor = false
        return { try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) }
    }

    static var last: Self? {
        get {
            guard let data = UserDefaults.standard.data(forKey: "lastArea") else { return nil }
            return try? JSONDecoder().decode(Self.self, from: data)
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "lastArea") }
    }
}

struct AreaChoice {
    let area: ScreenArea
    let image: CGImage
    let action: CaptureMode
    let delay: Int
    let horizontal: Bool
}

@MainActor
final class AreaPicker {
    private var result: CheckedContinuation<AreaChoice?, Never>?
    func finish(_ choice: AreaChoice?) {
        result?.resume(returning: choice)
        result = nil
    }

    func pick(_ mode: CaptureMode) async throws -> AreaChoice? {
        let previous = NSWorkspace.shared.frontmostApplication
        let screens = NSScreen.screens
        var panels = [NSPanel]()
        let observer = NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                            object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.finish(nil) }
        }
        defer {
            NotificationCenter.default.removeObserver(observer)
            panels.forEach { $0.orderOut(nil) }
            previous?.activate()
        }
        for screen in screens {
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID else { continue }
            let frame = screen.frame
            let area = ScreenArea(display: id, rect: CGRect(origin: .zero, size: frame.size), displaySize: frame.size)
            let image = try await area.frame()
            let panel = SelectionPanel(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
            panel.hidesOnDeactivate = false
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.level = .screenSaver
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.acceptsMouseMovedEvents = true
            let host = NSHostingView(rootView: AreaView(full: area, image: image, mode: mode) { [weak self] in self?.finish($0) })
            host.safeAreaRegions = []
            host.sizingOptions = []
            panel.contentView = host
            panel.setFrame(frame, display: false)
            panels.append(panel)
        }
        guard let active = panels.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? panels.first else {
            throw RecordingError.display
        }
        return await withCheckedContinuation { continuation in
            result = continuation
            NSApp.activate()
            panels.forEach { $0.orderFrontRegardless() }
            active.makeKeyAndOrderFront(nil)
        }
    }
}

private struct AreaView: View {
    let full: ScreenArea
    let image: CGImage
    let mode: CaptureMode
    let finish: (AreaChoice?) -> Void
    @State private var area: CGRect?
    @State private var start: CGRect?
    @State private var point: CGPoint?
    @State private var width = 640
    @State private var height = 360
    @State private var ratio = 0.0
    @State private var action: CaptureMode = .area
    @State private var horizontal = false
    @State private var delay = 0
    @State private var dragging = false
    private var quick: Bool { [.area, .text, .freeze].contains(mode) }
    private var scale: CGFloat { CGFloat(image.width)/full.rect.width }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if mode != .area && mode != .text {
                Image(decorative: image, scale: scale).resizable()
            }
            Path { p in
                p.addRect(full.rect)
                if let area { p.addRect(area) }
            }.fill(.black.opacity(0.35), style: FillStyle(eoFill: true))
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    if case .active(let p) = phase { point = p } else { point = nil }
                }
                .gesture(DragGesture(minimumDistance: 1).onChanged { value in
                    if !dragging { start = area; dragging = true }
                    point = value.location
                    if let start, start.contains(value.startLocation) {
                        setSize(start.size, at: CGPoint(x: start.minX+value.translation.width, y: start.minY+value.translation.height))
                    } else {
                        let p = value.startLocation
                        let dx = value.translation.width, dy = value.translation.height
                        var w = abs(dx), h = abs(dy)
                        if ratio > 0 { w = min(w, h*ratio); h = w/ratio }
                        area = CGRect(x: dx < 0 ? p.x-w : p.x, y: dy < 0 ? p.y-h : p.y, width: w, height: h)
                            .integral.intersection(full.rect)
                    }
                }.onEnded { _ in
                    dragging = false
                    guard let area, area.width >= 2, area.height >= 2 else { self.area = nil; return }
                    width = Int(area.width); height = Int(area.height)
                    if quick { submit() }
                })
            if let area {
                Rectangle().strokeBorder(.white, lineWidth: 1)
                    .frame(width: area.width, height: area.height).position(x: area.midX, y: area.midY)
                    .allowsHitTesting(false)
            }
            if let point, dragging || area == nil { magnifier(point).allowsHitTesting(false) }
            if !dragging {
                controls.fixedSize().padding(12)
                    .foregroundStyle(.primary)
                    .background(Color(nsColor: .windowBackgroundColor).opacity(0.88), in: RoundedRectangle(cornerRadius: 19))
                    .overlaySurface(RoundedRectangle(cornerRadius: 19))
                    .shadow(radius: 12, y: 3)
                    .position(x: full.rect.midX, y: (area?.midY ?? 0) > full.rect.midY ? 90 : full.rect.height-90)
            }
        }
        .frame(width: full.rect.width, height: full.rect.height)
        .ignoresSafeArea()
        .onChange(of: ratio) {
            guard let area, ratio > 0 else { return }
            setSize(CGSize(width: area.width, height: area.width/ratio), at: area.origin)
        }
        .onAppear {
            action = mode == .text ? .text : mode == .scroll ? .scroll : .area
            if mode == .timer { delay = 5 }
            if mode == .unified, let last = ScreenArea.last, last.display == full.display, last.displaySize == full.displaySize {
                setSize(last.rect.size, at: last.rect.origin)
            }
        }
    }

    private func magnifier(_ p: CGPoint) -> some View {
        VStack(spacing: 5) {
            ZStack {
                Image(decorative: image, scale: scale).resizable().interpolation(.none)
                    .frame(width: full.rect.width*5, height: full.rect.height*5)
                    .offset(x: (full.rect.midX-p.x)*5, y: (full.rect.midY-p.y)*5)
                    .frame(width: 92, height: 92).clipShape(Circle())
                Circle().stroke(.white, lineWidth: 2)
                Rectangle().fill(.red).frame(height: 1)
                Rectangle().fill(.red).frame(width: 1)
            }.frame(width: 92, height: 92)
            Text(area.map { "\(Int($0.width*scale)) × \(Int($0.height*scale)) px" } ?? "\(Int(p.x)), \(Int(p.y))")
                .monospacedDigit().foregroundStyle(.white).padding(5).background(.black.opacity(0.8), in: Capsule())
        }
        .position(x: p.x + (p.x > full.rect.width-170 ? -95 : 95), y: min(max(75, p.y), full.rect.height-75))
    }

    @ViewBuilder private var controls: some View {
        VStack(spacing: 9) {
            HStack {
                if mode == .unified {
                    Picker("Action", selection: $action) {
                        ForEach([CaptureMode.area, .window, .screen, .text, .scroll, .record], id: \.self) { Text($0.rawValue) }
                    }.labelsHidden().frame(width: 165)
                } else { Text(quick ? "Drag to select  ·  " + mode.rawValue : mode.rawValue).fontWeight(.semibold) }
                if action == .scroll {
                    Picker("Direction", selection: $horizontal) {
                        Text("Down").tag(false); Text("Right").tag(true)
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 125)
                } else if !quick && action != .record {
                    Picker("Delay", selection: $delay) {
                        if mode != .timer { Text("No delay").tag(0) }
                        ForEach([3,5,10], id: \.self) { Text("\($0) seconds") }
                    }.labelsHidden().frame(width: 110)
                }
                if !quick {
                    Button(action == .scroll ? "Start" : action == .record ? "Continue" : "Capture") { submit() }
                        .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                        .disabled(action == .scroll && area == nil)
                }
                RoundButton("Cancel", "xmark", diameter: 26) { finish(nil) }.keyboardShortcut(.cancelAction)
            }
            if !quick && action != .screen && action != .window {
                HStack {
                    TextField("Width", value: $width, format: .number.grouping(.never)).frame(width: 62)
                    Text("×")
                    TextField("Height", value: $height, format: .number.grouping(.never)).frame(width: 62).disabled(ratio > 0)
                    Text("pt").foregroundStyle(.secondary)
                    Picker("Ratio", selection: $ratio) {
                        Text("Free").tag(0.0); Text("1:1").tag(1.0); Text("16:9").tag(16.0/9)
                        Text("4:3").tag(4.0/3); Text("9:16").tag(9.0/16)
                    }.labelsHidden().frame(width: 78)
                    Button("Set Size") {
                        let w = CGFloat(max(2, width))
                        setSize(CGSize(width: w, height: ratio > 0 ? w/ratio : CGFloat(max(2,height))),
                                at: area?.origin ?? .zero)
                    }
                    Button("Reset") { area = nil }
                }
                if action == .scroll { Text("Select just the scrolling content. Scroll slowly, then click Stop in the menu bar.").font(.caption) }
                else if area == nil { Text("Drag to select an area, or leave empty for the full display.").font(.caption) }
            }
        }
    }

    private func setSize(_ size: CGSize, at origin: CGPoint) {
        let factor = min(1, full.rect.width/size.width, full.rect.height/size.height)
        let w = (size.width*factor).rounded(), h = (size.height*factor).rounded()
        guard w >= 2, h >= 2 else { return }
        width = Int(w); height = Int(h)
        area = CGRect(x: min(max(0,origin.x.rounded()),full.rect.width-w),
                      y: min(max(0,origin.y.rounded()),full.rect.height-h), width: w, height: h)
    }

    private func submit() {
        let rect = action == .screen ? full.rect : area ?? full.rect
        guard rect.width >= 2, rect.height >= 2,
              let crop = image.cropping(to: rect.applying(.init(scaleX: scale, y: scale))) else { return }
        let region = ScreenArea(display: full.display, rect: rect, displaySize: full.displaySize)
        finish(AreaChoice(area: region, image: crop, action: action, delay: delay, horizontal: horizontal))
    }
}
