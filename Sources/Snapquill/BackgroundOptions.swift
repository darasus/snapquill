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
                sizes("Padding", [0, 20, 40, 80, 120], for: \.padding)
                sizes("Corner radius", [0, 8, 12, 20, 32], for: \.radius)
                HStack {
                    Text("Drop shadow")
                    Spacer()
                    Toggle("Drop shadow", isOn: Binding(get: { backdrop.shadow }, set: { value in change { $0.shadow = value } }))
                        .labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
            }.disabled(backdrop.colors.isEmpty).opacity(backdrop.colors.isEmpty ? 0.65 : 1)
        }.padding(18).frame(width: 285).inspectorSurface()
    }

    private func sizes(_ label: String, _ values: [Int], for key: WritableKeyPath<Backdrop, CGFloat>) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(label).font(.subheadline.weight(.medium))
            HStack(spacing: 2) {
                ForEach(values, id: \.self) { value in
                    let selected = backdrop[keyPath: key] == CGFloat(value)
                    Button {
                        change { $0[keyPath: key] = CGFloat(value) }
                    } label: {
                        Text("\(value)").monospacedDigit()
                            .frame(maxWidth: .infinity, minHeight: 24)
                            .foregroundStyle(selected ? Color.white : .primary)
                            .background(selected ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(label), \(value) pixels")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(2)
            .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
        }
    }
}
