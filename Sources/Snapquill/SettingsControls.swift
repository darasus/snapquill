import SwiftUI
import ServiceManagement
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
    let size: CGFloat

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

struct SectionTitle: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View {
        Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
    }
}

struct SettingsGroup<Content: View>: View {
    let title: String
    let content: Content
    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            SectionTitle(title)
            VStack(spacing: 0) { content }
                .padding(.horizontal, 15)
                .background(.primary.opacity(0.032), in: RoundedRectangle(cornerRadius: 11))
                .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(.primary.opacity(0.085)))
        }
    }
}

struct SettingRow<Content: View>: View {
    let title: String
    let detail: String?
    let content: Content
    init(_ title: String, detail: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.detail = detail
        self.content = content()
    }

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                if let detail {
                    Text(detail).font(.system(size: 12)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            content
        }.padding(.vertical, 11).frame(minHeight: 47)
    }
}

struct SettingToggle: View {
    let title: String
    let detail: String?
    @Binding var isOn: Bool

    init(_ title: String, detail: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.detail = detail
        _isOn = isOn
    }

    var body: some View {
        SettingRow(title, detail: detail) {
            Toggle(title, isOn: $isOn).labelsHidden()
        }
    }
}

struct AppearanceOption: View {
    let style: AppAppearance
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        miniature(dark: style == .dark)
                        if style == .system {
                            miniature(dark: true).mask(alignment: .trailing) {
                                Rectangle().frame(width: proxy.size.width * 0.5)
                            }
                        }
                    }
                }
                .frame(height: 76)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(0.11)))
                .padding(3)
                .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2))
                Text(style.rawValue).font(.system(size: 12, weight: selected ? .medium : .regular))
                    .foregroundStyle(selected ? .primary : .secondary)
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(style.rawValue).accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func miniature(dark: Bool) -> some View {
        ZStack {
            LinearGradient(colors: dark ? [Color.indigo, Color.purple.opacity(0.65)] : [Color.cyan.opacity(0.55), Color.indigo.opacity(0.5)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(alignment: .leading, spacing: 5) {
                Capsule().fill(.primary.opacity(0.4)).frame(width: 42, height: 3)
                Divider()
                ForEach([Color.blue, Color.purple, Color.teal], id: \.self) { tint in
                    HStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 1.5).fill(tint).frame(width: 5, height: 5)
                        Capsule().fill(.primary.opacity(0.23)).frame(width: tint == .blue ? 36 : 52, height: 3)
                        Spacer()
                        Capsule().fill(.primary.opacity(0.13)).frame(width: 12, height: 4)
                    }
                }
            }
            .padding(7).background(dark ? Color(white: 0.14) : Color.white, in: RoundedRectangle(cornerRadius: 6))
            .environment(\.colorScheme, dark ? .dark : .light)
            .shadow(color: .black.opacity(0.15), radius: 5, y: 3).padding(.horizontal, 19)
        }.accessibilityHidden(true)
    }
}

struct LaunchAtLogin: View {
    @State private var status = SMAppService.mainApp.status
    @State private var failure: String?

    var body: some View {
        SettingRow("Launch at login", detail: failure ?? (status == .requiresApproval ? "Allow Snapquill in Login Items." : nil)) {
            if status == .requiresApproval {
                Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
            }
            Toggle("Launch at login", isOn: Binding(get: { status == .enabled || status == .requiresApproval }, set: { enabled in
                do {
                    if enabled { try SMAppService.mainApp.register() }
                    else { try SMAppService.mainApp.unregister() }
                    failure = nil
                } catch { failure = error.localizedDescription }
                status = SMAppService.mainApp.status
            })).labelsHidden()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            status = SMAppService.mainApp.status
        }
    }
}

struct UpdateSettings: View {
    @ObservedObject var updates: Updates

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 54, height: 54)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Snapquill").font(.system(size: 16, weight: .semibold))
                    Text(updates.versionLabel).foregroundStyle(.secondary)
                }
                Spacer()
                Link("Release Notes", destination: URL(string: "https://github.com/darasus/snapquill/releases/latest")!)
            }
            SettingsGroup("Software update") {
                HStack(spacing: 10) {
                    statusIcon.frame(width: 20)
                    SettingRow(updates.status, detail: detail) {
                        if updates.enabled {
                            if updates.available != nil && updates.failure == nil {
                                Button("Update…") { updates.check() }
                                    .buttonStyle(.borderedProminent).disabled(!updates.canCheck)
                            } else {
                                Button(updates.failure == nil ? "Check for Updates" : "Try Again") { updates.check() }
                                    .disabled(!updates.canCheck)
                            }
                        }
                    }
                }
            }
            if updates.enabled {
                SettingsGroup("Preferences") {
                    SettingToggle("Check automatically", detail: "Check daily while Snapquill is running. You choose when to install.",
                                  isOn: $updates.automatic)
                }
            }
        }
    }

    @ViewBuilder private var statusIcon: some View {
        if updates.enabled && !updates.canCheck {
            ProgressView().controlSize(.small)
        } else if updates.failure != nil {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.title3)
        } else if updates.available != nil {
            Image(systemName: "arrow.down.circle.fill").foregroundStyle(.blue).font(.title3)
        } else if updates.lastCheck != nil {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).font(.title3)
        } else {
            Image(systemName: "arrow.triangle.2.circlepath").foregroundStyle(.secondary).font(.title3)
        }
    }

    private var detail: String? {
        guard updates.enabled else { return nil }
        if let failure = updates.failure { return failure }
        if updates.available != nil { return "Snapquill will restart after installation." }
        guard let last = updates.lastCheck else { return "Check GitHub for the latest stable release." }
        return "Last checked \(last.formatted(date: .abbreviated, time: .shortened))"
    }
}
