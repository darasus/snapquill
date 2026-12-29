import SwiftUI
import SnipCore

enum Corner: String, CaseIterable {
    case bottomRight = "Bottom Right", bottomLeft = "Bottom Left", topRight = "Top Right", topLeft = "Top Left"

    func origin(in frame: CGRect, size: CGSize) -> CGPoint {
        CGPoint(x: self == .topLeft || self == .bottomLeft ? frame.minX + 22 : frame.maxX - size.width - 22,
                y: self == .topLeft || self == .topRight ? frame.maxY - size.height - 22 : frame.minY + 22)
    }
}

enum AppAppearance: String, CaseIterable {
    case system = "System", light = "Light", dark = "Dark"

    var native: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

enum PreferencesPage: String, CaseIterable {
    case general = "General", capture = "Capture", preview = "Preview & History"
    case shortcuts = "Shortcuts", sharing = "Sharing", updates = "Updates"

    var icon: String {
        switch self {
        case .general: return "gearshape"
        case .capture: return "viewfinder"
        case .preview: return "rectangle.on.rectangle"
        case .shortcuts: return "keyboard"
        case .sharing: return "icloud"
        case .updates: return "arrow.triangle.2.circlepath"
        }
    }
}

private extension HistoryRetention {
    var label: String {
        switch self {
        case .forever: return "Forever"
        case .day: return "1 day"
        default: return "\(rawValue) days"
        }
    }
}

struct Preferences: View {
    @ObservedObject var controller: Controller
    @ObservedObject var history: CaptureHistory
    @ObservedObject var shortcuts: Shortcuts
    @ObservedObject var updates: Updates
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered: PreferencesPage?
    @State private var permission = false

    @AppStorage("jpeg") private var jpeg = false
    @AppStorage("quality") private var quality = 0.9
    @AppStorage("filename") private var filename = Files.template
    @AppStorage("previewWidth") private var previewWidth = 316

    private var page: PreferencesPage { controller.preferencesPage }

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 194).frame(maxHeight: .infinity, alignment: .top)
                .background(.primary.opacity(scheme == .dark ? 0.035 : 0.032))
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                Text(page.rawValue)
                    .font(.system(size: 21, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                    .padding(.horizontal, 34).padding(.top, 38).padding(.bottom, 22)
                ScrollView {
                    pageContent
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 34).padding(.bottom, 24)
                }
                .scrollBounceBehavior(.basedOnSize)
                .id(page)
                .transition(.opacity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(scheme == .dark ? Color(red: 0.115, green: 0.116, blue: 0.13) : Color(white: 0.992))
        .font(.system(size: 13)).toggleStyle(.switch).controlSize(.small)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.13), value: page)
        .onChange(of: page) { shortcuts.stop() }
        .onDisappear { shortcuts.stop() }
    }

    @ViewBuilder private var pageContent: some View {
        switch page {
        case .general: general
        case .capture: capture
        case .preview: preview
        case .shortcuts: shortcutSettings
        case .sharing: SharingSettings()
        case .updates: UpdateSettings(updates: updates)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 7) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 30, height: 30)
                Text("Snapquill").font(.system(size: 15, weight: .semibold))
            }
            .padding(.leading, 6).padding(.bottom, 18)
            ForEach(PreferencesPage.allCases, id: \.self) { item in
                let selected = page == item
                Button { controller.preferencesPage = item } label: {
                    HStack(spacing: 9) {
                        Image(systemName: item.icon).frame(width: 18)
                            .foregroundStyle(selected ? .primary : .secondary)
                        Text(item.rawValue).fontWeight(selected ? .semibold : .regular)
                        Spacer(minLength: 0)
                        if item == .updates && updates.available != nil {
                            Circle().fill(.blue).frame(width: 6, height: 6)
                        }
                    }
                    .padding(.horizontal, 10).frame(height: 32)
                    .background(.primary.opacity(selected ? 0.092 : hovered == item ? 0.045 : 0),
                                in: RoundedRectangle(cornerRadius: 7))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .onHover { inside in
                    if inside { hovered = item } else if hovered == item { hovered = nil }
                }
            }
            Spacer()
            Button { controller.preferencesPage = .updates } label: {
                HStack {
                    Text(updates.versionLabel)
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .medium))
                }
                .contentShape(Rectangle()).foregroundStyle(.secondary).font(.system(size: 12))
            }.buttonStyle(.plain).padding(.horizontal, 10)
        }
        .padding(.top, 45).padding(.bottom, 22).padding(.horizontal, 12)
    }

    private var general: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle("Appearance")
                HStack(spacing: 14) {
                    ForEach(AppAppearance.allCases, id: \.self) { style in
                        AppearanceOption(style: style, selected: controller.appearance == style) {
                            controller.appearance = style
                        }
                    }
                }
            }
            SettingsGroup("Startup") { LaunchAtLogin() }
            SettingsGroup("Permissions") {
                SettingRow("Screen recording", detail: permission ? "Snapquill has access to capture your screen." : "Allow access in System Settings, then reopen Snapquill.") {
                    if permission {
                        Label("Allowed", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green).font(.system(size: 12, weight: .medium))
                    } else {
                        Button("Open Settings") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
                        }
                    }
                }
            }
        }
        .onAppear { permission = CGPreflightScreenCaptureAccess() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            permission = CGPreflightScreenCaptureAccess()
        }
    }

    private var capture: some View {
        VStack(alignment: .leading, spacing: 23) {
            SettingsGroup("Capture options") {
                SettingToggle("Include pointer in full screen", isOn: $controller.pointer)
                Divider()
                SettingToggle("Include window shadows", isOn: $controller.shadows)
            }
            SettingsGroup("Image export") {
                SettingRow("Format") {
                    Picker("Format", selection: $jpeg) {
                        Text("PNG").tag(false)
                        Text("JPEG").tag(true)
                    }.pickerStyle(.segmented).labelsHidden().frame(width: 156)
                }
                if jpeg {
                    SettingRow("Quality · \(Int(quality * 100))%") {
                        Slider(value: $quality, in: 0.1...1, step: 0.05).frame(width: 156)
                    }
                }
                SettingRow("Filename", detail: "Use {date} and {time}.") {
                    TextField("Filename", text: $filename).frame(width: 215)
                }
            }
            SettingsGroup("After capture") {
                SettingToggle("Copy to clipboard", isOn: $controller.autoCopy)
                Divider()
                SettingToggle("Save automatically", isOn: $controller.autoSave)
                Divider()
                SettingRow("Save to") {
                    Button(action: chooseFolder) {
                        HStack(spacing: 6) {
                            Image(systemName: "folder").foregroundStyle(.secondary)
                            Text(controller.folder.lastPathComponent).lineLimit(1).truncationMode(.middle)
                            Image(systemName: "chevron.down").font(.system(size: 9, weight: .medium))
                        }.frame(maxWidth: 222, alignment: .trailing).contentShape(Rectangle())
                    }.buttonStyle(.plain).help(controller.folder.path)
                }
            }
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = controller.folder
        panel.prompt = "Choose"
        if panel.runModal() == .OK, let url = panel.url { controller.folder = url }
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 23) {
            SettingsGroup("After capture") {
                SettingRow("Show") {
                    Picker("Show after capture", selection: $controller.afterCapture) {
                        Text("Floating Preview").tag("preview")
                        Text("Image Editor").tag("editor")
                        Text("Nothing").tag("none")
                    }.labelsHidden().frame(width: 156, alignment: .trailing)
                }
                Divider()
                SettingRow("Preview corner") {
                    Picker("Preview corner", selection: $controller.corner) {
                        ForEach(Corner.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.labelsHidden().frame(width: 156, alignment: .trailing)
                }
                Divider()
                SettingRow("Preview size") {
                    Picker("Size", selection: $previewWidth) {
                        Text("Small").tag(284)
                        Text("Medium").tag(316)
                        Text("Large").tag(410)
                    }.labelsHidden().frame(width: 156)
                }
                Divider()
                SettingRow("Dismiss preview") {
                    Picker("Dismiss preview", selection: $controller.timeout) {
                        Text("Manually").tag(0)
                        ForEach([3, 5, 10, 30], id: \.self) { Text("After \($0) seconds").tag($0) }
                    }.labelsHidden().frame(width: 156, alignment: .trailing)
                }.disabled(controller.afterCapture != "preview")
            }
            SettingsGroup("History") {
                SettingToggle("Keep capture history", detail: "Store original screenshots and saved recordings on this Mac.",
                              isOn: Binding(get: { history.enabled }, set: setHistoryEnabled))
                Divider()
                SettingRow("Keep for") {
                    Picker("Keep history for", selection: Binding(get: { history.retention }, set: setRetention)) {
                        ForEach(HistoryRetention.allCases, id: \.self) { option in
                            Text(option.label).tag(option)
                        }
                    }.labelsHidden().frame(width: 156, alignment: .trailing)
                }.disabled(!history.enabled)
                Divider()
                SettingRow(history.items.count == 1 ? "1 capture" : "\(history.items.count) captures") {
                    Button("Clear History…") {
                        if confirmRemoval("Clear capture history?", action: "Clear History") { controller.forgetPreview(); history.clear() }
                    }.disabled(history.items.isEmpty)
                }
            }
            if !history.enabled && !controller.autoCopy && !controller.autoSave && controller.afterCapture != "editor" {
                Text("With no other destination, Snapquill keeps a preview open so you can save the image.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func setHistoryEnabled(_ enabled: Bool) {
        if enabled || confirmRemoval("Turn off history and remove all captures?", action: "Turn Off") {
            if !enabled { controller.forgetPreview() }
            history.enabled = enabled
        }
    }

    private func setRetention(_ retention: HistoryRetention) {
        if let cutoff = retention.cutoff(at: Date()), history.items.contains(where: { $0.date <= cutoff }),
           !confirmRemoval("Remove captures older than \(retention.label)?", action: "Remove Older Captures") { return }
        history.retention = retention
    }

    private func confirmRemoval(_ question: String, action: String) -> Bool {
        guard !history.items.isEmpty else { return true }
        let alert = NSAlert()
        alert.messageText = question
        alert.informativeText = "This permanently removes the history copies and their thumbnails. Files you saved separately will remain."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: action).hasDestructiveAction = true
        return alert.runModal() == .alertSecondButtonReturn
    }

    private var shortcutSettings: some View {
        VStack(alignment: .leading, spacing: 15) {
            SettingsGroup("Global shortcuts") {
                ForEach(CaptureMode.allCases, id: \.self) { mode in
                    if mode != .area { Divider() }
                    HStack(spacing: 10) {
                        Image(systemName: mode.symbol).foregroundStyle(mode.tint).frame(width: 16)
                        Text(mode.rawValue)
                        Spacer()
                        if shortcuts.unavailable.contains(mode) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                                .help("Shortcut unavailable. Choose a new combination.")
                        }
                        let active = shortcuts.recording == mode
                        Button {
                            if active { shortcuts.stop() } else { shortcuts.record(mode) }
                        } label: {
                            Group {
                                if active { Text("Press keys…").foregroundStyle(.tint) }
                                else if let binding = shortcuts.keys[mode] { Keycaps(labels: binding.caps, size: 21) }
                                else { Text("Record").foregroundStyle(.secondary) }
                            }
                            .frame(minWidth: 85, minHeight: 30, alignment: .trailing).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).help("Change shortcut")
                        .accessibilityLabel("Record shortcut for \(mode.rawValue)")
                        .accessibilityValue(shortcuts.keys[mode]?.display ?? "Unassigned")
                        Button { shortcuts.clear(mode) } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                        }.buttonStyle(.plain).help("Remove shortcut").disabled(shortcuts.keys[mode] == nil)
                    }.frame(height: 50)
                }
            }
            HStack(alignment: .top, spacing: 14) {
                Group {
                    if let warning = shortcuts.warning { Text(warning).foregroundStyle(.orange) }
                    else if shortcuts.recording != nil { Text("Press a shortcut. Esc cancels and Delete removes it.") }
                    else { Text("Click a shortcut to change it. Use ⌘, ⌥ or ⌃ with a key, or press a function key.") }
                }
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button("Restore Defaults") { shortcuts.restore() }
            }
        }
    }
}
