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
        }
    }
}

struct Dashboard: View {
    @ObservedObject var controller: Controller
    @ObservedObject var history: CaptureHistory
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
            if controller.query.isEmpty && !history.items.isEmpty { recent }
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
