import SwiftUI
import SnipCore

extension KeyBinding {
    var caps: [String] {
        var labels: [String] = []
        if modifiers.contains(.control) { labels.append("⌃") }
        if modifiers.contains(.option) { labels.append("⌥") }
        if modifiers.contains(.shift) { labels.append("⇧") }
        if modifiers.contains(.command) { labels.append("⌘") }
        return labels + [label]
    }
}

struct Keycaps: View {
    let labels: [String]
    var size: CGFloat = 17

    var body: some View {
        HStack(spacing: 3) {
            ForEach(labels.indices, id: \.self) { i in
                Text(labels[i])
                    .font(.system(size: size * 0.63, weight: .medium, design: .rounded))
                    .padding(.horizontal, 3)
                    .frame(minWidth: size, minHeight: size)
                    .foregroundStyle(.primary.opacity(0.76))
                    .background(.primary.opacity(0.075), in: RoundedRectangle(cornerRadius: 4))
            }
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(labels.joined())
    }
}

extension CaptureMode {
    var tint: Color {
        switch self {
        case .area: return Color(nsColor: .systemBlue)
        case .window: return Color(nsColor: .systemPurple)
        case .screen: return Color(nsColor: .systemTeal)
        case .text: return Color(nsColor: .systemOrange)
        }
    }
}

struct Dashboard: View {
    @ObservedObject var controller: Controller
    @ObservedObject var shortcuts: Shortcuts
    @ObservedObject var updates: Updates
    @FocusState private var searching: Bool
    @Environment(\.colorScheme) private var appearance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            search
            Divider()
            VStack(spacing: 1) {
                ForEach(controller.commands, id: \.self) { row($0) }
                if controller.commands.isEmpty {
                    Text("No matching actions").foregroundStyle(.secondary).frame(height: 60)
                }
            }
            .padding(6)
            if controller.query.isEmpty && !controller.history.items.isEmpty { recent }
            Divider()
            footer
        }
        .frame(width: 336)
        .fixedSize(horizontal: false, vertical: true)
        .background((appearance == .dark ? Color(red: 0.115, green: 0.116, blue: 0.132) : .white).opacity(0.91))
        .environment(\.controlActiveState, .key)
        .onAppear { searching = true }
        .onChange(of: controller.menuSession) { searching = true }
    }

    private var search: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary).font(.system(size: 14))
            TextField("Search actions…", text: $controller.query)
                .textFieldStyle(.plain).font(.system(size: 14))
                .focused($searching).accessibilityLabel("Search actions")
            if !controller.query.isEmpty {
                Button { controller.query = ""; searching = true } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }.buttonStyle(.plain).accessibilityLabel("Clear search")
            }
            Menu {
                Picker("Capture delay", selection: $controller.delay) {
                    Text("No Delay").tag(0)
                    ForEach([3, 5, 10], id: \.self) { Text("\($0) Seconds").tag($0) }
                }.pickerStyle(.inline)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "timer").font(.system(size: 13))
                    if controller.delay > 0 { Text("\(controller.delay)s").font(.system(size: 11, weight: .medium)) }
                }.foregroundStyle(controller.delay > 0 ? Color.accentColor : .secondary)
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .help("Capture delay").accessibilityLabel("Capture delay")
        }
        .padding(.horizontal, 15).frame(height: 42)
    }

    private func row(_ command: Command) -> some View {
        let active = controller.selection == command
        return Button { controller.perform(command) } label: {
            HStack(spacing: 10) {
                if case let .capture(mode) = command {
                    Image(systemName: mode.symbol).foregroundStyle(mode.tint).frame(width: 17)
                } else {
                    Image(systemName: icon(command)).foregroundStyle(.secondary).frame(width: 17)
                }
                Text(command.title).font(.system(size: 13, weight: .medium))
                Spacer(minLength: 4)
                if case let .capture(mode) = command {
                    if shortcuts.unavailable.contains(mode) {
                        Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange).help("Shortcut unavailable")
                    } else if let binding = shortcuts.keys[mode] { Keycaps(labels: binding.caps) }
                } else {
                    Keycaps(labels: ["↩"])
                }
            }
            .font(.system(size: 14, weight: .medium))
            .padding(.horizontal, 9).frame(height: 31)
            .background(.primary.opacity(active ? 0.085 : 0), in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
        .onHover { if $0 { controller.selection = command } }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.09), value: active)
    }

    private func icon(_ command: Command) -> String {
        switch command {
        case .open: return "folder"
        case .settings: return "gearshape"
        case .updates: return "arrow.triangle.2.circlepath"
        case .quit: return "power"
        case .capture(let mode): return mode.symbol
        }
    }

    private var footer: some View {
        HStack(spacing: 6) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 19, height: 19)
            Text("Snapquill").foregroundStyle(.secondary)
            Spacer()
            Button { controller.openSettings() } label: {
                HStack(spacing: 6) {
                    if updates.available != nil { Circle().fill(.blue).frame(width: 6, height: 6) }
                    Text("Settings")
                    Keycaps(labels: ["⌘", ","], size: 15)
                }.frame(height: 26).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("Settings")
            Divider().frame(height: 13).padding(.horizontal, 4)
            Menu {
                Button("Open Image…", systemImage: "folder") { controller.openImage() }.keyboardShortcut("o")
                Button("Check for Updates…", systemImage: "arrow.triangle.2.circlepath") { controller.checkUpdates() }
                Divider()
                Button("Quit Snapquill") { NSApp.terminate(nil) }.keyboardShortcut("q")
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 13, weight: .semibold)).frame(width: 20, height: 24)
            }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("More actions")
        }
        .font(.system(size: 11, weight: .medium))
        .frame(height: 34).padding(.horizontal, 13)
        .background(.primary.opacity(0.026))
    }

    private var recent: some View {
        VStack(spacing: 7) {
            HStack {
                Text("Recent").fontWeight(.semibold)
                Spacer()
                Button { controller.history.clear() } label: {
                    Text("Clear All").foregroundStyle(Color.secondary).fixedSize()
                }.buttonStyle(.plain).help("Clear recent captures")
            }.frame(width: 310).font(.system(size: 11)).foregroundStyle(.secondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(controller.history.items) { shot in
                        Button { controller.edit(shot) } label: {
                            Image(nsImage: shot.displayImage).resizable().scaledToFill()
                                .frame(width: 73, height: 43)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.primary.opacity(0.1)))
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
            }.frame(width: 310, height: 43)
        }.padding(.horizontal, 13).padding(.top, 4).padding(.bottom, 12)
    }
}
