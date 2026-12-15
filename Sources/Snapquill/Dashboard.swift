import SwiftUI
import SnipCore

private let brand = Color(red: 0.30, green: 0.33, blue: 0.94)

struct Dashboard: View {
    @ObservedObject var controller: Controller
    @State private var settings = false
    @State private var hover: CaptureMode?
    @Environment(\.colorScheme) private var colorScheme
    private var symbolColor: Color {
        colorScheme == .dark ? Color(red: 0.60, green: 0.67, blue: 1) : brand
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 38, height: 38)
                Text("Snapquill").font(.system(size: 19, weight: .bold, design: .rounded))
                Spacer()
                IconButton("Open Image…", "folder") { controller.openImage() }
                    .keyboardShortcut("o")
                IconButton(settings ? "Back" : "Settings", settings ? "chevron.left" : "gearshape") {
                    settings.toggle()
                }
                IconButton("Quit Snapquill", "power") { NSApp.terminate(nil) }
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            Divider()
            if settings {
                preferences
            } else {
                VStack(spacing: 3) {
                    ForEach(CaptureMode.allCases, id: \.self) { mode in
                        Button { controller.capture(mode) } label: {
                            HStack(spacing: 10) {
                                Image(systemName: mode.symbol)
                                    .font(.system(size: 17, weight: .medium))
                                    .foregroundStyle(symbolColor)
                                    .frame(width: 32, height: 32)
                                    .background(symbolColor.opacity(0.11), in: RoundedRectangle(cornerRadius: 9))
                                Text(mode.rawValue).font(.system(size: 14, weight: .medium))
                                Spacer()
                                if controller.shortcuts.unavailable.contains(mode) {
                                    Image(systemName: "exclamationmark.triangle")
                                        .help("Shortcut already in use")
                                } else {
                                    Text("⌥⇧⌘" + mode.shortcut.label)
                                        .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                                }
                            }
                            .padding(7).contentShape(Rectangle())
                            .background(hover == mode ? Color.primary.opacity(0.07) : .clear,
                                        in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                        .onHover { hover = $0 ? mode : nil }
                        .disabled(controller.busy)
                    }
                }
                .padding(9)
                Divider()
                HStack {
                    Label("Delay", systemImage: "timer").foregroundStyle(.secondary)
                    Spacer()
                    Picker("Delay", selection: $controller.delay) {
                        Text("Off").tag(0)
                        Text("3s").tag(3)
                        Text("5s").tag(5)
                        Text("10s").tag(10)
                    }
                    .labelsHidden().pickerStyle(.segmented).frame(width: 180)
                }
                .padding(.horizontal, 18).padding(.vertical, 13)
                if !controller.history.items.isEmpty { recent }
            }
        }
        .frame(width: 330)
        .fixedSize(horizontal: false, vertical: true)
        .tint(brand)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var preferences: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("After capture").font(.headline)
            Toggle("Copy to clipboard", isOn: $controller.autoCopy)
            Toggle("Save PNG to Desktop", isOn: $controller.autoSave)
            Toggle("Keep recent captures", isOn: $controller.remember)
            Text("Recent captures stay in memory until you clear them or quit. Recognize Text copies only text.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Divider()
            Text("Snapquill  ·  0.1.0").font(.caption).foregroundStyle(.secondary)
        }
        .toggleStyle(.switch).controlSize(.small)
        .padding(20)
    }

    private var recent: some View {
        VStack(alignment: .leading, spacing: 9) {
            Divider()
            HStack {
                Text("Recent").font(.headline)
                Spacer()
                Button("Clear") { controller.history.clear() }.buttonStyle(.link)
            }.padding(.horizontal, 18)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(controller.history.items) { shot in
                        Button { controller.edit(shot) } label: {
                            Image(nsImage: shot.displayImage).resizable().scaledToFill()
                                .frame(width: 92, height: 58)
                                .clipShape(RoundedRectangle(cornerRadius: 7))
                                .overlay(RoundedRectangle(cornerRadius: 7).stroke(.primary.opacity(0.12)))
                        }
                        .buttonStyle(.plain)
                        .help("Annotate  ·  \(shot.dimensions)")
                        .accessibilityLabel("Annotate \(shot.dimensions)")
                        .contextMenu {
                            Button("Copy") { controller.copy(shot) }
                            Button("Save As…") { controller.save(shot) }
                            Button("Pin") { controller.pin(shot) }
                            Divider()
                            Button("Remove") { controller.history.remove(shot.id) }
                        }
                    }
                }.padding(.horizontal, 18)
            }.frame(height: 60)
        }.padding(.bottom, 16)
    }
}

struct IconButton: View {
    let title: String
    let icon: String
    let action: () -> Void
    @State private var hover = false

    init(_ title: String, _ icon: String, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 15, weight: .medium))
                .frame(width: 31, height: 31)
                .background(.primary.opacity(hover ? 0.1 : 0), in: RoundedRectangle(cornerRadius: 8))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).help(title).accessibilityLabel(title).onHover { hover = $0 }
    }
}

struct PreviewCard: View {
    let shot: Shot
    @ObservedObject var controller: Controller

    var body: some View {
        VStack(spacing: 8) {
            Image(nsImage: shot.displayImage)
                .resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.black.opacity(0.08), in: RoundedRectangle(cornerRadius: 9))
                .clipShape(RoundedRectangle(cornerRadius: 9))
                .onTapGesture { controller.edit(shot) }
                .onDrag { NSItemProvider(object: shot.displayImage) }
                .help("Click to annotate or drag to share")
                .overlay(alignment: .topTrailing) {
                    Button { controller.dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white).frame(width: 23, height: 23)
                            .background(.black.opacity(0.66), in: Circle())
                    }.buttonStyle(.plain).padding(6).accessibilityLabel("Dismiss")
                }
            HStack(spacing: 5) {
                Text(controller.message ?? shot.dimensions).font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary).padding(.leading, 5)
                Spacer()
                IconButton("Pin", "pin") { controller.pin(shot) }
                IconButton("Annotate", "pencil.tip") { controller.edit(shot) }
                IconButton("Save As…", "square.and.arrow.down") { controller.save(shot) }
                IconButton("Copy", "doc.on.doc") { controller.copy(shot) }
                    .foregroundStyle(.white)
                    .background(brand, in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(10).frame(width: 324, height: 236)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 17))
        .overlay(RoundedRectangle(cornerRadius: 17).strokeBorder(.primary.opacity(0.12)))
    }
}

struct PinnedShot: View {
    let shot: Shot
    let close: () -> Void
    @State private var hover = false

    var body: some View {
        Image(nsImage: shot.displayImage).resizable().scaledToFit()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.regularMaterial)
            .overlay(alignment: .topTrailing) {
                if hover {
                    Button(action: close) {
                        Image(systemName: "xmark.circle.fill").font(.title2)
                            .symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.75))
                    }.buttonStyle(.plain).padding(6).accessibilityLabel("Unpin")
                }
            }.onHover { hover = $0 }
    }
}
