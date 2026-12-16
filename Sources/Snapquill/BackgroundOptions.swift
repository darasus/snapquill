import SwiftUI
import SnipCore

struct BackgroundOptions: View {
    @ObservedObject var session: MarkupSession
    private var backdrop: Backdrop { session.document.backdrop }

    private let presets: [(String, [NSColor])] = [
        ("None", []), ("Dusk", [.systemIndigo, .systemPink, .systemOrange]),
        ("Coast", [.systemBlue, .systemMint]), ("Orchid", [.systemPurple, .systemBlue]),
        ("Midnight", [.darkGray, .black]), ("Snow", [.white])
    ]

    private func change(_ update: (inout Backdrop) -> Void) {
        var next = backdrop
        update(&next)
        session.document.setBackdrop(next)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text("Background").font(.headline)
                Spacer()
                ColorPicker("Custom", selection: Binding(
                    get: { Color(nsColor: backdrop.colors.first ?? .white) },
                    set: { color in change { $0.colors = [NSColor(color)] } }
                ), supportsOpacity: false).labelsHidden()
            }
            HStack(spacing: 9) {
                ForEach(presets, id: \.0) { name, colors in
                    Button { change { $0.colors = colors } } label: {
                        let shape = RoundedRectangle(cornerRadius: 9)
                        shape.fill(LinearGradient(colors: colors.map { Color(nsColor: $0) },
                                                  startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 34, height: 34)
                            .overlay { if colors.isEmpty { Image(systemName: "nosign") } }
                            .overlay(shape.strokeBorder(.primary.opacity(0.15)))
                            .overlay(shape.inset(by: -3).stroke(backdrop.colors == colors ? Color.accentColor : .clear, lineWidth: 2))
                            .contentShape(shape)
                    }.buttonStyle(.plain).help(name).accessibilityLabel(name)
                }
            }
            Group {
                Text("Padding").font(.subheadline.weight(.medium))
                Picker("Padding", selection: Binding(get: { backdrop.padding }, set: { value in change { $0.padding = value } })) {
                    ForEach([0, 20, 40, 80, 120], id: \.self) { Text("\($0)").tag(CGFloat($0)) }
                }.labelsHidden().pickerStyle(.segmented).padding(.top, -8)
                Text("Corner radius").font(.subheadline.weight(.medium))
                Picker("Corners", selection: Binding(get: { backdrop.radius }, set: { value in change { $0.radius = value } })) {
                    ForEach([0, 8, 12, 20, 32], id: \.self) { Text("\($0)").tag(CGFloat($0)) }
                }.labelsHidden().pickerStyle(.segmented).padding(.top, -8)
                Toggle("Drop shadow", isOn: Binding(get: { backdrop.shadow }, set: { value in change { $0.shadow = value } }))
                    .toggleStyle(.switch).controlSize(.small)
            }.disabled(backdrop.colors.isEmpty)
        }.padding(18).frame(width: 286).inspectorSurface()
    }
}
