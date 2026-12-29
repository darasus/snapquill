import SwiftUI
import SnipCore
import UniformTypeIdentifiers

extension UTType {
    static let snapquill = UTType(exportedAs: "org.snapquill.project", conformingTo: .data)
}

extension Controller {
    func openProject() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.snapquill]
        NSApp.activate()
        if panel.runModal() == .OK, let url = panel.url { loadProject(url) }
    }

    func loadProject(_ url: URL) {
        do {
            let doc = try MarkupDocument(project: Data(contentsOf: url, options: .mappedIfSafe))
            edit(Shot(image: doc.source), project: doc)
        } catch { report(error) }
    }
}

extension MarkupSession {
    func saveProject() {
        canvas?.window?.makeFirstResponder(canvas)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.snapquill]
        panel.nameFieldStringValue = "Snapshot.snapquill"
        panel.message = "Editable projects include the original image, even under redactions. Share a flattened image instead."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try document.project().write(to: url, options: .atomic) }
        catch { controller?.report(error) }
    }

    func apply(_ transform: MarkupDocument.Transform) {
        choose(.select)
        if !document.transform(transform) { controller?.report(AppIssue("Choose smaller image dimensions.")) }
    }

    func recognizeImage() {
        canvas?.window?.makeFirstResponder(canvas)
        if let image = document.render() { controller?.recognize(Shot(image: image)) }
    }
}

struct ResizeImage: View {
    @ObservedObject var session: MarkupSession
    @Environment(\.dismiss) private var dismiss
    @State private var width = 0
    @State private var height = 0
    @State private var locked = true

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Text("Resize image").font(.headline)
            HStack {
                TextField("Width", value: $width, format: .number.grouping(.never))
                Text("×")
                TextField("Height", value: $height, format: .number.grouping(.never)).disabled(locked)
                Text("px")
            }
            Toggle("Keep proportions", isOn: $locked)
            Text("Resizing combines layers. Undo restores them.").font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Resize") {
                    session.apply(.resize(width,height))
                    dismiss()
                }.keyboardShortcut(.defaultAction)
                .disabled(!(1...32768).contains(width) || !(1...32768).contains(height))
            }
        }
        .padding(22).frame(width: 336)
        .onAppear { width = Int(session.document.frame.width); height = Int(session.document.frame.height) }
        .onChange(of: width) { update() }
        .onChange(of: locked) { update() }
    }

    private func update() {
        let size = session.document.frame.size
        if locked && (1...32768).contains(width) { height = max(1, Int((CGFloat(width)*size.height/size.width).rounded())) }
    }
}
