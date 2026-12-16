import SwiftUI
import SnipCore

struct Dashboard: View {
    @ObservedObject var controller: Controller
    @Environment(\.colorScheme) private var appearance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 4) {
                Text("Snapquill").font(.system(size: 19, weight: .semibold)).padding(.leading, 3)
                Spacer()
                Menu {
                    Picker("Capture delay", selection: $controller.delay) {
                        Text("No Delay").tag(0)
                        ForEach([3, 5, 10], id: \.self) { Text("\($0) Seconds").tag($0) }
                    }.pickerStyle(.inline)
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "timer").font(.system(size: 16))
                        if controller.delay > 0 { Text("\(controller.delay)s").font(.callout.bold()) }
                    }
                    .foregroundStyle(controller.delay > 0 ? Color.accentColor : .primary)
                    .frame(minWidth: 29, minHeight: 32)
                }.fixedSize().help("Capture delay").accessibilityLabel("Capture delay")
                RoundButton("Settings…  ⌘,", "gearshape", diameter: 34) { controller.openSettings() }
                Menu {
                    Button("Open Image…", systemImage: "folder") { controller.openImage() }.keyboardShortcut("o")
                    Divider()
                    Button("Quit Snapquill") { NSApp.terminate(nil) }.keyboardShortcut("q")
                } label: {
                    Image(systemName: "ellipsis.circle").font(.system(size: 16)).frame(width: 29, height: 32)
                }.fixedSize().help("More").accessibilityLabel("More")
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).font(.system(size: 17))
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                GridRow { tile(.area, .blue); tile(.window, .indigo) }
                GridRow { tile(.screen, .teal); tile(.text, .orange) }
            }
            .disabled(controller.busy)
            if !controller.history.items.isEmpty { recent }
        }
        .frame(width: 316)
        .padding(16).padding(.top, -4)
        .background {
            ZStack {
                (appearance == .dark ? Color(white: 0.14) : Color(white: 0.99)).opacity(0.81)
                LinearGradient(colors: [.blue.opacity(0.13), .clear, .purple.opacity(0.09)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
        .fixedSize()
        .environment(\.controlActiveState, .key)
    }

    private func tile(_ mode: CaptureMode, _ tint: Color) -> some View {
        let active = controller.selection == mode
        let shape = RoundedRectangle(cornerRadius: 17, style: .continuous)
        return Button { controller.capture(mode) } label: {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Image(systemName: mode.symbol)
                        .font(.system(size: 21, weight: .medium))
                        .foregroundStyle(active ? .white : tint).frame(height: 24)
                    Spacer()
                    if controller.shortcuts.unavailable.contains(mode) {
                        Image(systemName: "exclamationmark.triangle").help("Shortcut unavailable")
                    } else if let binding = controller.shortcuts.keys[mode] {
                        Text(binding.display).font(.system(size: 12, weight: .medium)).tracking(0.6)
                            .foregroundStyle(active ? Color.white.opacity(0.9) : .secondary)
                            .lineLimit(1).minimumScaleFactor(0.8)
                    }
                }
                Text(mode.rawValue).font(.system(size: 14, weight: .semibold))
            }
            .foregroundStyle(active ? Color.white : .primary)
            .padding(14).frame(width: 153)
            .background(active ? Color.accentColor.gradient : Color.clear.gradient, in: shape)
            .background(tint.opacity(active ? 0 : 0.055), in: shape)
            .floatingSurface(shape)
            .contentShape(shape)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.13), value: active)
        }
        .buttonStyle(.plain)
        .onHover { inside in
            if inside { controller.selection = mode }
            else if controller.selection == mode { controller.selection = nil }
        }
    }

    private var recent: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Recent").font(.headline)
                Spacer()
                Button("Clear") { controller.history.clear() }
                    .buttonStyle(.link).font(.subheadline).help("Clear recent captures")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(controller.history.items) { shot in
                        Button { controller.edit(shot) } label: {
                            Image(nsImage: shot.displayImage).resizable().scaledToFill()
                                .frame(width: 100, height: 65)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.1)))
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
                                            Button("Remove", systemImage: "trash", role: .destructive) {
                                controller.history.remove(shot.id)
                            }
                        }
                    }
                }
            }.frame(height: 65)
        }.padding(.top, 4)
    }
}
