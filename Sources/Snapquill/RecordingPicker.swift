import SwiftUI
import SnipCore

struct RecordingSelection {
    let screen: NSScreen
    let rect: CGRect
    let format: RecordingFormat
    let cursor: Bool
    let audio: Bool
}

struct RecordingPicker: View {
    let screen: NSScreen
    @State var format: RecordingFormat
    let choose: (RecordingSelection?) -> Void
    @State private var selection: CGRect?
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
                .onEnded { selection = adjustedArea($0) })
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
        .ignoresSafeArea()
        .environment(\.controlActiveState, .key)
    }

    private var barY: CGFloat {
        guard let area else { return bounds.height - 98 }
        if area.maxY < bounds.height - 128 { return area.maxY + 68 }
        if area.minY > 155 { return area.minY - 68 }
        return bounds.height - 98
    }

    private func sizeLabel(_ rect: CGRect) -> some View {
        let pixels = format.dimensions(for: rect.size, scale: screen.backingScaleFactor)
        return Text(verbatim: "\(Int(pixels.width)) × \(Int(pixels.height))")
            .font(.system(size: 12, weight: .semibold)).monospacedDigit()
            .foregroundStyle(.white).padding(.horizontal, 10).frame(height: 26)
            .background(.black.opacity(0.75), in: Capsule())
    }

    private var toolbar: some View {
        let rect = area ?? bounds
        let valid = rect.width >= 32 && rect.height >= 32
        return VStack(spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: area == nil ? "display" : "viewfinder")
                Text(area == nil ? "Full screen · Drag to select an area" : valid ? "Selected area" : "Select a larger area")
                sizeLabel(rect)
                if area != nil {
                    Button("Full Screen") { selection = nil }.controlSize(.small)
                }
            }
            .font(.system(size: 12, weight: .medium))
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
                Button {
                    choose(RecordingSelection(screen: screen, rect: rect, format: format,
                                              cursor: cursor, audio: audio && format == .video))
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
