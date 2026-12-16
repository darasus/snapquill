import SwiftUI
import SnipCore

enum Corner: String, CaseIterable {
    case bottomRight = "Bottom Right", bottomLeft = "Bottom Left", topRight = "Top Right", topLeft = "Top Left"

    func origin(in frame: CGRect, size: CGSize) -> CGPoint {
        CGPoint(x: self == .topLeft || self == .bottomLeft ? frame.minX + 22 : frame.maxX - size.width - 22,
                y: self == .topLeft || self == .topRight ? frame.maxY - size.height - 22 : frame.minY + 22)
    }
}

struct Preferences: View {
    @ObservedObject var controller: Controller
    @ObservedObject var shortcuts: Shortcuts
    @State private var page = 0

    var body: some View {
        VStack(spacing: 0) {
            Picker("Settings", selection: $page) {
                Text("Capture").tag(0)
                Text("Preview").tag(1)
                Text("Shortcuts").tag(2)
            }
            .labelsHidden().pickerStyle(.segmented).controlSize(.large).frame(width: 350)
            .padding(.top, 8)
            .onChange(of: page) { shortcuts.stop() }

            Form {
                switch page {
                case 0:
                    Section("After capture") {
                        Toggle("Copy to clipboard", isOn: $controller.autoCopy)
                        Toggle("Save a PNG automatically", isOn: $controller.autoSave)
                        LabeledContent("Save to") {
                            Button {
                                let panel = NSOpenPanel()
                                panel.canChooseDirectories = true
                                panel.canChooseFiles = false
                                panel.canCreateDirectories = true
                                panel.directoryURL = controller.folder
                                panel.prompt = "Choose"
                                if panel.runModal() == .OK, let url = panel.url { controller.folder = url }
                            } label: {
                                Label(controller.folder.lastPathComponent, systemImage: "folder")
                                    .lineLimit(1).truncationMode(.middle).frame(maxWidth: 200, alignment: .trailing)
                                    .fixedSize(horizontal: false, vertical: true)
                            }.help(controller.folder.path)
                        }
                    }
                    Section("Capture options") {
                        Picker("Delay", selection: $controller.delay) {
                            Text("None").tag(0)
                            ForEach([3, 5, 10], id: \.self) { Text("\($0) seconds").tag($0) }
                        }
                        Toggle("Include pointer in full screen", isOn: $controller.pointer)
                        Toggle("Include window shadows", isOn: $controller.shadows)
                    }
                case 1:
                    Section("After capture") {
                        Picker("Show", selection: $controller.afterCapture) {
                            Text("Floating Preview").tag("preview")
                            Text("Image Editor").tag("editor")
                            Text("Nothing").tag("none")
                        }
                        Picker("Corner", selection: $controller.corner) {
                            ForEach(Corner.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        Picker("Dismiss preview", selection: $controller.timeout) {
                            Text("Manually").tag(0)
                            ForEach([3, 5, 10, 30], id: \.self) { Text("After \($0) seconds").tag($0) }
                        }.disabled(controller.afterCapture != "preview")
                    }
                    Section {
                        Toggle("Keep recent captures", isOn: $controller.remember)
                        Button("Clear Recent Captures") { controller.history.clear() }
                            .disabled(controller.history.items.isEmpty)
                    } header: { Text("History") } footer: {
                        Text("Up to eight images stay in memory until you quit. If no other output is available, Snapquill keeps a preview open.")
                    }
                default:
                    Section {
                        ForEach(CaptureMode.allCases, id: \.self) { mode in
                            LabeledContent {
                                HStack(spacing: 6) {
                                    if shortcuts.unavailable.contains(mode) {
                                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                                            .help("Shortcut unavailable. Choose a new combination.")
                                    }
                                    let active = shortcuts.recording == mode
                                    Button(active ? "Press keys…" : shortcuts.keys[mode]?.display ?? "Record") {
                                        if active { shortcuts.stop() } else { shortcuts.record(mode) }
                                    }
                                    .frame(minWidth: 92).buttonStyle(.bordered)
                                    .tint(active ? .accentColor : nil)
                                    .accessibilityLabel("Record shortcut for \(mode.rawValue)")
                                    Button { shortcuts.clear(mode) } label: { Image(systemName: "xmark.circle.fill") }
                                        .buttonStyle(.plain).foregroundStyle(.secondary)
                                        .help("Remove shortcut").disabled(shortcuts.keys[mode] == nil)
                                }
                            } label: { Label(mode.rawValue, systemImage: mode.symbol) }
                        }
                    } header: { Text("Global shortcuts") } footer: {
                        if let warning = shortcuts.warning { Text(warning).foregroundStyle(.orange) }
                        else if shortcuts.recording != nil { Text("Press your shortcut. Esc cancels and Delete removes it.") }
                        else { Text("Click a shortcut to change it. Shortcuts work in any app.") }
                    }
                    Button("Restore Defaults") { shortcuts.restore() }
                }
            }
            .formStyle(.grouped).toggleStyle(.switch).scrollContentBackground(.hidden)
        }
        .frame(width: 506, height: 414)
        .onDisappear { shortcuts.stop() }
    }
}
