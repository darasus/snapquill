import SwiftUI
import SnipCore
import UniformTypeIdentifiers

struct RecentCaptures: View {
    @ObservedObject var controller: Controller
    @ObservedObject var history: CaptureHistory

    @State private var filter: HistoryEntry.Kind?
    private var visible: [HistoryEntry] { history.items.filter { filter == nil || $0.kind == filter } }

    var body: some View {
        if history.items.isEmpty {
            ContentUnavailableView("No Recent Captures", systemImage: "photo.on.rectangle.angled")
        } else {
            VStack(spacing: 0) {
                Picker("Capture type", selection: $filter) {
                    Text("All").tag(nil as HistoryEntry.Kind?)
                    Text("Images").tag(HistoryEntry.Kind.screenshot as HistoryEntry.Kind?)
                    Text("Video").tag(HistoryEntry.Kind.video as HistoryEntry.Kind?)
                    Text("GIF").tag(HistoryEntry.Kind.gif as HistoryEntry.Kind?)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 325).padding(.top, 14)
                if visible.isEmpty {
                    ContentUnavailableView("No Captures of This Type", systemImage: "photo.on.rectangle")
                } else { grid }
            }
        }
    }

    private var grid: some View {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 184), spacing: 16)], spacing: 20) {
                    ForEach(visible) { entry in
                        RecentCaptureButton(controller: controller, entry: entry, compact: false)
                    }
                }
                .padding(20)
            }
    }
}

struct RecentCaptureButton: View {
    let controller: Controller
    let entry: HistoryEntry
    let compact: Bool
    @State private var hovered = false
    @State private var preview: CGImage?

    private var file: URL { controller.history.store.file(for: entry) }
    private var action: String {
        switch entry.kind {
        case .screenshot: return "Annotate screenshot"
        case .video: return "Open video"
        case .gif: return "Open GIF"
        }
    }

    var body: some View {
        Button {
            if entry.kind == .screenshot { withShot(controller.edit) }
            else { controller.openRecording(file) }
        } label: {
            VStack(spacing: 7) {
                thumbnail
                if !compact {
                    HStack {
                        Text(entry.date, format: .dateTime.month(.abbreviated).day().hour().minute())
                            .fontWeight(.medium)
                        Spacer(minLength: 4)
                        Text(entry.dimensions).foregroundStyle(.secondary)
                    }
                    .font(.caption).lineLimit(1).minimumScaleFactor(0.85)
                    .monospacedDigit()
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help("\(action)  ·  \(entry.dimensions)")
        .accessibilityLabel("\(action) from \(entry.date.formatted(date: .abbreviated, time: .standard)), \(entry.dimensions)")
        .onDrag { NSItemProvider(contentsOf: file) ?? NSItemProvider() }
        .contextMenu {
            if entry.kind == .screenshot {
                Button("Copy", systemImage: "doc.on.doc") { withShot { controller.copy($0) } }
                Button("Save As…", systemImage: "square.and.arrow.down") { withShot { controller.save($0) } }
                Button("Copy Text or QR Code", systemImage: "text.viewfinder") { withShot(controller.recognize) }
                Button("Pin", systemImage: "pin") { withShot(controller.pin) }
            } else {
                if entry.kind == .video {
                    Button("Edit Video", systemImage: "scissors") { controller.editMovie(file) }
                }
                Button("Open", systemImage: "arrow.up.forward.app") { controller.openRecording(file) }
                Button("Save As…", systemImage: "square.and.arrow.down") { saveRecording() }
            }
            Divider()
            Button("Copy Share Link", systemImage: "icloud.and.arrow.up") { controller.share(file) }
            Button("Remove from History", systemImage: "trash", role: .destructive) {
                controller.forgetPreview()
                controller.history.remove(entry)
            }
        }
        .task(id: entry.id) {
            let image = await controller.history.store.loadThumbnail(for: entry)
            if !Task.isCancelled { preview = image }
        }
        .onDisappear { preview = nil }
    }

    private func withShot(_ action: @escaping (Shot) -> Void) {
        Task { @MainActor in
            guard let image = await controller.history.store.loadScreenshot(for: entry) else {
                controller.report(CocoaError(.fileReadCorruptFile))
                return
            }
            action(Shot(image: image, id: entry.id, date: entry.date))
        }
    }

    private func saveRecording() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [entry.kind == .gif ? .gif : .mpeg4Movie]
        panel.directoryURL = controller.folder
        panel.nameFieldStringValue = ExportOptions.name(entry.date, ext: entry.kind.rawValue)
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task {
            do { try await Files.exportRecording(file, to: url) }
            catch { controller.report(error) }
        }
    }

    private var thumbnail: some View {
        let shape = RoundedRectangle(cornerRadius: compact ? 6 : 10)
        return Color.primary.opacity(0.05)
            .aspectRatio(compact ? 73.0 / 43 : 1.6, contentMode: .fit)
            .frame(width: compact ? 73 : nil, height: compact ? 43 : nil)
            .overlay {
                if let preview {
                    Image(decorative: preview, scale: 1)
                        .resizable()
                        .aspectRatio(contentMode: compact ? .fill : .fit)
                } else {
                    Image(systemName: entry.kind == .video ? "film" : "photo").foregroundStyle(.secondary)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if entry.kind != .screenshot {
                    Text(entry.kind == .gif ? "GIF" : "MP4")
                        .font(.system(size: compact ? 9 : 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(.black.opacity(0.68), in: RoundedRectangle(cornerRadius: 4))
                        .padding(compact ? 4 : 7)
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(hovered ? Color.accentColor : .primary.opacity(0.1),
                                        lineWidth: hovered ? 2 : 1))
    }
}
