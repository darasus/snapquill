import SwiftUI
import SnipCore

struct Dashboard: View {
    @ObservedObject var controller: Controller
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            if controller.showingSettings {
                settings
            } else {
                header
                Divider().padding(.horizontal, 16)
                VStack(spacing: 1) {
                    ForEach(CaptureMode.allCases, id: \.self) { mode in
                        captureRow(mode)
                    }
                }
                .padding(7)
                .disabled(controller.busy)
                if !controller.history.items.isEmpty { recent }
            }
        }
        .frame(width: 304)
        .fixedSize(horizontal: false, vertical: true)
        .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: controller.showingSettings)
    }

    private var header: some View {
        HStack(spacing: 7) {
            Image(nsImage: NSApp.applicationIconImage).resizable()
                .frame(width: 31, height: 31).accessibilityHidden(true)
            Text("Snapquill").font(.system(size: 16, weight: .semibold))
            Spacer()
            Menu {
                Picker("Capture delay", selection: $controller.delay) {
                    Text("No Delay").tag(0)
                    ForEach([3, 5, 10], id: \.self) { seconds in
                        Text("\(seconds) Seconds").tag(seconds)
                    }
                }.pickerStyle(.inline)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "timer")
                    if controller.delay != 0 {
                        Text("\(controller.delay)s").font(.callout.weight(.medium))
                    }
                }
                .frame(minWidth: 29, minHeight: 29)
                .foregroundStyle(controller.delay == 0 ? Color.primary : Color.accentColor)
            }
            .fixedSize()
            .help("Capture delay")
            .accessibilityLabel("Capture delay")
            .accessibilityValue(controller.delay == 0 ? "Off" : "\(controller.delay) seconds")
            Menu {
                Button("Open Image…", systemImage: "folder") { controller.openImage() }
                    .keyboardShortcut("o")
                Button("Settings…", systemImage: "gearshape") { controller.showingSettings = true }
                    .keyboardShortcut(",")
                Divider()
                Button("Quit Snapquill") { NSApp.terminate(nil) }.keyboardShortcut("q")
            } label: {
                Image(systemName: "ellipsis.circle").frame(width: 29, height: 29)
            }
            .fixedSize()
            .help("More")
            .accessibilityLabel("More")
        }
        .font(.system(size: 17))
        .menuIndicator(.hidden)
        .menuStyle(.borderlessButton)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 13).padding(.vertical, 11)
    }

    private func captureRow(_ mode: CaptureMode) -> some View {
        let active = controller.selection == mode
        return Button { controller.capture(mode) } label: {
            HStack(spacing: 11) {
                Image(systemName: mode.symbol)
                    .font(.system(size: 16, weight: .medium))
                    .frame(width: 23)
                Text(mode.rawValue).font(.system(size: 14))
                Spacer()
                if controller.shortcuts.unavailable.contains(mode) {
                    Image(systemName: "exclamationmark.triangle")
                        .help("Shortcut already in use")
                } else {
                    Text("⌥⇧⌘" + mode.shortcut.label)
                        .font(.system(size: 12, weight: .medium))
                        .tracking(0.8)
                        .foregroundStyle(active ? Color.white.opacity(0.9) : .secondary)
                }
            }
            .padding(.horizontal, 12).frame(height: 39)
            .foregroundStyle(active ? Color.white : .primary)
            .background(active ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { controller.selection = mode }
            else if controller.selection == mode { controller.selection = nil }
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                RoundButton("Back", "chevron.left") { controller.back() }
                Text("Settings").font(.headline)
            }.padding(.leading, -8)
            Divider()
            setting("Copy to clipboard", $controller.autoCopy)
            setting("Save to Desktop", $controller.autoSave)
            setting("Keep recent captures", $controller.remember)
            Text("Recent captures stay in memory until you clear them or quit.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .toggleStyle(.switch).controlSize(.small).font(.body)
        .padding(.horizontal, 19).padding(.top, 10).padding(.bottom, 18)
    }

    private func setting(_ title: String, _ value: Binding<Bool>) -> some View {
        Toggle(isOn: value) {
            Text(title).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var recent: some View {
        VStack(spacing: 10) {
            Divider()
            HStack {
                Text("Recent").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Button("Clear") { controller.history.clear() }
                    .buttonStyle(.link).font(.subheadline).help("Clear recent captures")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(controller.history.items) { shot in
                        Button { controller.edit(shot) } label: {
                            Image(nsImage: shot.displayImage).resizable().scaledToFill()
                                .frame(width: 85, height: 56)
                                .clipShape(RoundedRectangle(cornerRadius: 9))
                                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.primary.opacity(0.1)))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Annotate  ·  \(shot.dimensions)")
                        .accessibilityLabel("Annotate \(shot.dimensions)")
                        .onDrag { NSItemProvider(object: shot.displayImage) }
                        .contextMenu {
                            Button("Copy", systemImage: "doc.on.doc") { controller.copy(shot) }
                            Button("Save As…", systemImage: "square.and.arrow.down") { controller.save(shot) }
                            Button("Pin", systemImage: "pin") { controller.pin(shot) }
                            Divider()
                            Button("Remove", systemImage: "trash", role: .destructive) {
                                controller.history.remove(shot.id)
                            }
                        }
                    }
                }
            }.frame(height: 56)
        }.padding(.horizontal, 16).padding(.bottom, 16)
    }
}
