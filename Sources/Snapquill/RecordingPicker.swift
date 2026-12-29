import SwiftUI
import ScreenCaptureKit
import SnipCore

struct RecordingSelection {
    let screen: NSScreen
    let rect: CGRect
    let format: RecordingFormat
    let cursor: Bool
    let audio: Bool
    var options = RecordingOptions()
    var windowID: CGWindowID?
}

struct RecordingOptions {
    var fps = 30
    var quality = 0.75
    var longestEdge = 4096
    var mic = false
    var camera = false
    var clicks = false
    var shortcuts = false
    var review = false
    var smooth = false
    var zoom = false
    var focus = false
    var clean = false
}

struct RecordingPicker: View {
    let screen: NSScreen
    @State var format: RecordingFormat
    @State var selection: CGRect? = nil
    let choose: (RecordingSelection?) -> Void
    @State private var options = RecordingOptions()
    @State private var expanded = false
    @State private var windows: [SCWindow] = []
    @State private var windowID: CGWindowID?
    @State private var windowError = false
    @State private var cursor = true
    @State private var audio = false
    @GestureState private var drag: DragGesture.Value?
    private var area: CGRect? { drag.map(adjustedArea) ?? selection }

    private func corners(_ rect: CGRect) -> [CGPoint] {
        [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
         CGPoint(x: rect.maxX, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY)]
    }

    private func adjustedArea(_ drag: DragGesture.Value) -> CGRect {
        var anchor = drag.startLocation
        if let selection {
            let points = corners(selection)
            if let corner = points.firstIndex(where: { hypot($0.x - anchor.x, $0.y - anchor.y) <= 12 }) {
                anchor = points[(corner + 2) % 4]
            } else if selection.contains(anchor) {
                let x = min(max(selection.minX + drag.translation.width, 0), bounds.width - selection.width)
                let y = min(max(selection.minY + drag.translation.height, 0), bounds.height - selection.height)
                return CGRect(origin: CGPoint(x: x.rounded(), y: y.rounded()), size: selection.size)
            }
        }
        let box = CGRect(x: anchor.x, y: anchor.y, width: drag.location.x - anchor.x, height: drag.location.y - anchor.y)
        return box.standardized.integral.intersection(bounds)
    }

    private var bounds: CGRect { CGRect(origin: .zero, size: screen.frame.size) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Path { path in
                path.addRect(bounds)
                if let area { path.addRect(area) }
            }
            .fill(.black.opacity(0.38), style: FillStyle(eoFill: true))
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 3)
                .updating($drag) { value, state, _ in state = value }
                .onEnded { windowID = nil; selection = adjustedArea($0) })
            if let area {
                Rectangle().stroke(.black.opacity(0.45), lineWidth: 3)
                    .overlay(Rectangle().stroke(.white, lineWidth: 1))
                    .frame(width: area.width, height: area.height)
                    .position(x: area.midX, y: area.midY)
                    .allowsHitTesting(false)
                ForEach(corners(area).indices, id: \.self) { i in
                    Circle().fill(.white).frame(width: 8, height: 8)
                        .shadow(color: .black.opacity(0.5), radius: 2)
                        .position(corners(area)[i]).allowsHitTesting(false)
                }
            }
            if drag == nil {
                toolbar
                    .position(x: bounds.midX, y: barY)
            } else if let area {
                sizeLabel(area)
                    .position(x: min(max(area.midX, 75), bounds.width - 75), y: max(42, area.minY - 22))
                    .allowsHitTesting(false)
            }
        }
        .frame(width: bounds.width, height: bounds.height)
        .task {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
                windows = content.windows.filter {
                    $0.windowLayer == 0 && $0.owningApplication?.processID != ProcessInfo.processInfo.processIdentifier &&
                        $0.frame.width >= 32 && $0.frame.height >= 32 && $0.owningApplication != nil
                }
            } catch { windowError = true }
        }
        .ignoresSafeArea()
        .environment(\.controlActiveState, .key)
    }

    private var barY: CGFloat {
        if expanded { return bounds.midY }
        guard let area else { return bounds.height - 98 }
        if area.maxY < bounds.height - 128 { return area.maxY + 68 }
        if area.minY > 155 { return area.minY - 68 }
        return bounds.height - 98
    }

    private func sizeLabel(_ rect: CGRect) -> some View {
        let size = windows.first { $0.windowID == windowID }?.frame.size ?? rect.size
        let scale = min(screen.backingScaleFactor, CGFloat(options.longestEdge)/max(size.width,size.height))
        let pixels = format.dimensions(for: size, scale: scale)
        return Text(verbatim: "\(Int(pixels.width)) × \(Int(pixels.height))")
            .font(.system(size: 12, weight: .semibold)).monospacedDigit()
            .foregroundStyle(.white).padding(.horizontal, 10).frame(height: 26)
            .background(.black.opacity(0.75), in: Capsule())
    }

    private func windowName(_ w: SCWindow) -> String {
        [w.owningApplication?.applicationName, w.title].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private var supportsClicks: Bool {
        if #available(macOS 15, *) { return true }
        return windowID == nil
    }

    private var optionsView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            HStack {
                Picker("Resolution", selection: $options.longestEdge) {
                    Text("Native").tag(4096); Text("1920 px").tag(1920); Text("1280 px").tag(1280)
                }
                Picker("FPS", selection: $options.fps) {
                    ForEach([15, 24, 30, 60], id: \.self) { Text(String($0)) }
                }.disabled(format == .gif)
                Picker("Quality", selection: $options.quality) {
                    Text("Small").tag(0.45); Text("High").tag(0.75); Text("Max").tag(0.95)
                }
            }
            Group {
                HStack {
                    Toggle("Microphone", isOn: $options.mic)
                    Toggle("Camera inset", isOn: $options.camera)
                    Toggle("Show shortcuts", isOn: $options.shortcuts)
                }
                HStack {
                    Toggle("Click rings", isOn: $options.clicks).disabled(!cursor || !supportsClicks)
                    Toggle("Smooth cursor", isOn: $options.smooth).disabled(!cursor || windowID != nil)
                    Toggle("Smart zoom", isOn: $options.zoom).disabled(windowID != nil || !cursor)
                }
                Toggle("Edit pointer effects before saving", isOn: $options.review)
                    .disabled(windowID != nil || !cursor)
            }.disabled(format == .gif)
            HStack {
                Toggle("Hide desktop icons", isOn: $options.clean)
                Toggle("Do Not Disturb", isOn: $options.focus)
            }
            if options.focus {
                Text("Runs your “Snapquill Focus On” and “Snapquill Focus Off” shortcuts.").font(.caption)
            }
            if options.shortcuts && format == .video {
                Text("Shows ⌘ shortcuts only. Requires Accessibility access.").font(.caption)
            }
            if format == .gif { Text("GIF uses 10 fps without audio or camera.").font(.caption) }
            Divider()
        }
        .toggleStyle(.checkbox).controlSize(.small).frame(width: 440)
    }

    private var toolbar: some View {
        let rect = area ?? bounds
        let valid = rect.width >= 32 && rect.height >= 32
        return VStack(spacing: 10) {
            HStack(spacing: 7) {
                Menu {
                    Button("Entire Display") { selection = nil; windowID = nil }
                    Divider()
                    ForEach(windows, id: \.windowID) { w in
                        Button(windowName(w)) {
                            windowID = w.windowID
                            selection = nil
                            options.smooth = false
                            options.zoom = false
                            options.review = false
                        }
                    }
                    if windowError { Text("Window list unavailable") }
                } label: { Image(systemName: windowID == nil ? "display" : "macwindow") }
                .menuStyle(.borderlessButton).fixedSize().help("Choose a window or display")
                if let w = windows.first(where: { $0.windowID == windowID }) {
                    Text(windowName(w)).lineLimit(1).frame(maxWidth: 220)
                } else {
                    Text(area == nil ? "Full screen · Drag to select an area" : valid ? "Selected area" : "Select a larger area")
                }
                sizeLabel(rect)
                if area != nil {
                    Button("Full Screen") { selection = nil }.controlSize(.small)
                }
            }
            .font(.system(size: 12, weight: .medium))
            if expanded { optionsView }
            HStack(spacing: 7) {
                Picker("Format", selection: $format) {
                    ForEach(RecordingFormat.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .labelsHidden().pickerStyle(.segmented).frame(width: 132)
                Divider().frame(height: 20).padding(.horizontal, 3)
                RoundButton(cursor ? "Hide pointer" : "Show pointer", "cursorarrow", selected: cursor) {
                    cursor.toggle()
                }
                RoundButton(format == .gif ? "GIFs have no audio" : audio ? "Mute system audio" : "Record system audio",
                            audio && format == .video ? "speaker.wave.2.fill" : "speaker.slash.fill",
                            selected: audio && format == .video) { audio.toggle() }
                    .disabled(format == .gif).opacity(format == .gif ? 0.4 : 1)
                if format == .video && !expanded {
                    if options.camera { Image(systemName: "video.fill").foregroundStyle(.green).help("Camera on") }
                    if options.mic { Image(systemName: "mic.fill").foregroundStyle(.orange).help("Microphone on") }
                }
                RoundButton("Recording options", "slider.horizontal.3", selected: expanded) { expanded.toggle() }
                Button {
                    choose(RecordingSelection(screen: screen, rect: rect, format: format,
                                              cursor: cursor, audio: audio && format == .video, options: options, windowID: windowID))
                } label: {
                    Label("Record", systemImage: "record.circle")
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 14).frame(height: 32)
                        .background(Color.red, in: Capsule()).contentShape(Capsule())
                }
                .buttonStyle(.plain).disabled(!valid).opacity(valid ? 1 : 0.5)
                .keyboardShortcut(.defaultAction)
                RoundButton("Cancel recording", "xmark", diameter: 28) { choose(nil) }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(14).fixedSize()
        .overlaySurface(RoundedRectangle(cornerRadius: 22))
        .shadow(color: .black.opacity(0.23), radius: 14, y: 5)
    }
}

struct RecordingControls: View {
    let format: RecordingFormat
    let started: Date?
    let stop: () -> Void

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "line.3.horizontal").foregroundStyle(.secondary)
            Text(format == .video ? "MP4" : "GIF").font(.caption.weight(.bold)).foregroundStyle(.secondary)
            if let started {
                Text(started, style: .timer).monospacedDigit().frame(width: 62, alignment: .leading)
                Button(action: stop) {
                    Image(systemName: "stop.fill").foregroundStyle(.white)
                        .frame(width: 28, height: 28).background(.red, in: Circle()).contentShape(Circle())
                }.buttonStyle(.plain).help("Stop recording").accessibilityLabel("Stop recording")
            } else {
                Text("Starting…").frame(width: 99)
            }
        }
        .font(.system(size: 13, weight: .semibold))
        .padding(.leading, 14).padding(.trailing, 7).frame(height: 42)
        .overlaySurface(Capsule())
        .environment(\.controlActiveState, .key)
    }
}
