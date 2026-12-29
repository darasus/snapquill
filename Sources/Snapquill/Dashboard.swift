import SwiftUI
import SnipCore

extension CaptureMode {
    var tint: Color {
        switch self {
        case .area: return Color(nsColor: .systemBlue)
        case .window: return Color(nsColor: .systemPurple)
        case .screen: return Color(nsColor: .systemTeal)
        case .text: return Color(nsColor: .systemOrange)
        case .record: return .red
        case .unified: return .indigo
        case .repeatArea: return .secondary
        case .scroll: return .green
        case .timer: return .orange
        case .freeze: return .cyan
        }
    }
}

struct Dashboard: View {
    @ObservedObject var controller: Controller
    @ObservedObject var history: CaptureHistory
    @ObservedObject var updates: Updates
    @Environment(\.colorScheme) private var appearance
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 1) {
                ForEach(CaptureMode.allCases, id: \.self) { mode in
                    if mode == .unified { Divider().padding(.vertical, 3) }
                    row(mode)
                }
            }
            .padding(6)
            if !history.items.isEmpty { recent }
            Divider()
            footer
        }
        .frame(width: 336)
        .fixedSize(horizontal: false, vertical: true)
        .background((appearance == .dark ? Color(red: 0.115, green: 0.116, blue: 0.132) : .white).opacity(0.91))
        .environment(\.controlActiveState, .key)
    }

    private func row(_ mode: CaptureMode) -> some View {
        let active = controller.selection == mode
        return Button { controller.capture(mode) } label: {
            HStack(spacing: 10) {
                Image(systemName: mode.symbol).foregroundStyle(mode.tint).frame(width: 17)
                Text(mode.rawValue).font(.system(size: 13, weight: .medium))
                Spacer(minLength: 4)
            }
            .font(.system(size: 14, weight: .medium))
            .padding(.horizontal, 9).frame(height: 31)
            .background(.primary.opacity(active ? 0.085 : 0), in: RoundedRectangle(cornerRadius: 7))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
        .onHover { if $0 { controller.selection = mode } }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.09), value: active)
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
                }.frame(height: 26).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help("Settings")
            Divider().frame(height: 13).padding(.horizontal, 4)
            Menu {
                DesktopButton(desktop: controller.desktop)
                Button("Restore Preview", systemImage: "rectangle.on.rectangle") { controller.restorePreview() }
                Button("Unlock All Pins", systemImage: "lock.open") { controller.unlockPins() }
                Divider()
                Button("Edit Video…", systemImage: "scissors") { controller.selectMovie() }
                Button("Open Project…", systemImage: "doc") { controller.openProject() }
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
                Text("Recent").fontWeight(.semibold).foregroundStyle(.secondary)
                Spacer()
                Button("Show All") { controller.showRecentCaptures() }
                    .buttonStyle(.link)
                    .help("Show all recent captures")
            }.frame(width: 310).font(.system(size: 11))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(history.items.prefix(8)) { entry in
                        RecentCaptureButton(controller: controller, entry: entry, compact: true)
                    }
                }
            }.frame(width: 310, height: 43)
        }.padding(.horizontal, 13).padding(.top, 4).padding(.bottom, 12)
    }
}

private struct DesktopButton: View {
    @ObservedObject var desktop: DesktopCover
    var body: some View {
        Button(desktop.hidden ? "Show Desktop Icons" : "Hide Desktop Icons", systemImage: "menubar.dock.rectangle") {
            desktop.toggle()
        }
    }
}
