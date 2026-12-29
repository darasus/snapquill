import AVKit
import SwiftUI
import SnipCore

struct MoviePlayer: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        view.player = player
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        if view.player !== player { view.player = player }
    }

    static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) {
        view.player?.pause()
        view.player = nil
    }
}

extension Controller {
    func selectMovie() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.mpeg4Movie, .quickTimeMovie]
        NSApp.activate()
        if panel.runModal() == .OK, let url = panel.url { editMovie(url) }
    }

    func editMovie(_ url: URL) {
        dismiss()
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 930, height: 565),
                              styleMask: [.titled,.resizable,.closable,.miniaturizable], backing: .buffered, defer: false)
        window.title = "Edit Video · " + url.lastPathComponent
        window.isReleasedWhenClosed = false
        window.contentMinSize = CGSize(width: 720, height: 450)
        window.contentView = NSHostingView(rootView: MovieEditor(url: url, controller: self))
        window.center()
        retainEditor(window)
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
}

struct MovieEditor: View {
    let url: URL
    let controller: Controller
    @State private var player = AVPlayer()
    @State private var edit = VideoEdit()
    @State private var duration = 0.0
    @State private var size = CGSize.zero
    @State private var fps = 30
    @State private var exporting = false
    @State private var error: String?

    var body: some View {
        HStack(spacing: 0) {
            VStack {
                MoviePlayer(player: player).clipShape(RoundedRectangle(cornerRadius: 12))
                if duration > 0 {
                    trim("Start", value: $edit.start, range: 0...max(0.001,edit.end-0.05))
                    trim("End", value: $edit.end, range: min(duration-0.001,edit.start+0.05)...duration)
                }
                if let error { Text(error).foregroundStyle(.red) }
            }.padding(18)
            Divider()
            VStack(alignment: .leading, spacing: 15) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Canvas").font(.headline)
                        Picker("Format", selection: $edit.ratio) {
                            Text("Original").tag(0.0); Text("Landscape").tag(16.0/9)
                            Text("Square").tag(1.0); Text("Portrait").tag(9.0/16)
                        }
                        Picker("Background", selection: $edit.backdrop) {
                            Text("Black").tag(0); Text("White").tag(1); Text("Dusk").tag(2); Text("Coast").tag(3)
                        }
                        Slider(value: $edit.padding, in: 0...0.45) { Text("Padding") }
                        Divider()
                        Text("Animated zoom").font(.headline)
                        Slider(value: $edit.zoom, in: 1...3) { Text(String(format: "%.1f×",edit.zoom)) }
                        Group {
                            Slider(value: $edit.x, in: 0...1) { Text("Horizontal") }
                            Slider(value: $edit.y, in: 0...1) { Text("Vertical") }
                            Slider(value: $edit.blur, in: 0...24) { Text("Motion blur") }
                        }.disabled(edit.zoom == 1)
                        Text("Zoom eases in and out at the trim points.").font(.caption).foregroundStyle(.secondary)
                    }.padding(2)
                }
                HStack {
                    Button("Preview") { seek(edit.start); player.play() }
                    Spacer()
                    if exporting { ProgressView().controlSize(.small) }
                    Button("Export…") { export() }.buttonStyle(.borderedProminent)
                }
            }.padding(18).frame(width: 259).background(.regularMaterial)
        }
        .disabled(duration == 0 || exporting)
        .task {
            do {
                let asset = AVURLAsset(url: url)
                guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw RecordingError.noFrames }
                let length = try await asset.load(.duration).seconds
                guard length.isFinite, length > 0.05 else { throw RecordingError.noFrames }
                let natural = try await track.load(.naturalSize)
                let transform = try await track.load(.preferredTransform)
                size = CGRect(origin: .zero, size: natural).applying(transform).size
                fps = max(1,min(60,Int(try await track.load(.nominalFrameRate).rounded())))
                player.replaceCurrentItem(with: AVPlayerItem(asset: asset))
                duration = length
                edit.end = length
            } catch { self.error = error.localizedDescription }
        }
        .onChange(of: edit) { old, new in
            guard let item = player.currentItem else { return }
            item.videoComposition = new.composition(asset: item.asset, size: size, fps: fps)
            item.forwardPlaybackEndTime = CMTime(seconds: new.end, preferredTimescale: 60000)
            if old.start != new.start { seek(new.start) }
            else if old.end != new.end && old.end > 0 { seek(max(new.start, new.end-0.08)) }
            else { seek(max(new.start, player.currentTime().seconds)) }
        }
        .onDisappear { player.pause() }
    }

    private func trim(_ label: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        HStack {
            Text(label).frame(width: 38, alignment: .leading)
            Slider(value: value, in: range)
            Text(String(format: "%.2fs", value.wrappedValue)).monospacedDigit().frame(minWidth: 68)
        }
    }

    private func seek(_ seconds: Double) {
        player.seek(to: CMTime(seconds: seconds, preferredTimescale: 60000), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func export() {
        guard let item = player.currentItem else { return }
        player.pause()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.mpeg4Movie]
        panel.nameFieldStringValue = url.deletingPathExtension().lastPathComponent + " Edited.mp4"
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        guard dest.standardizedFileURL != url.standardizedFileURL else { error = "Choose a new file to keep the original."; return }
        exporting = true
        error = nil
        Task {
            let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".mp4")
            defer { exporting = false; try? FileManager.default.removeItem(at: temp) }
            do {
                try await VideoEdit.export(item.asset, composition: edit.composition(asset: item.asset, size: size, fps: fps),
                                           range: edit.timeRange(duration: duration), to: temp)
                try await Files.exportRecording(temp, to: dest)
                NSWorkspace.shared.activateFileViewerSelecting([dest])
            } catch { self.error = error.localizedDescription }
        }
    }
}
