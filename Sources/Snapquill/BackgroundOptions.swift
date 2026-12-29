import SwiftUI
import UniformTypeIdentifiers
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
                    set: { color in change { $0.photo = nil; $0.colors = [NSColor(color)] } }
                ), supportsOpacity: false).labelsHidden()
            }
            HStack(spacing: 9) {
                ForEach(presets, id: \.0) { name, colors in
                    Button { change { $0.photo = nil; $0.colors = colors } } label: {
                        let shape = RoundedRectangle(cornerRadius: 9)
                        shape.fill(LinearGradient(colors: colors.map { Color(nsColor: $0) },
                                                  startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 34, height: 34)
                            .overlay { if colors.isEmpty { Image(systemName: "nosign") } }
                            .overlay(shape.strokeBorder(.primary.opacity(0.15)))
                            .overlay(shape.inset(by: -3).stroke(backdrop.photo == nil && backdrop.colors == colors ? Color.accentColor : .clear, lineWidth: 2))
                            .contentShape(shape)
                    }.buttonStyle(.plain).help(name).accessibilityLabel(name)
                }
            }
            HStack {
                Button("Choose Photo…") {
                    if let image = session.controller?.chooseImage() { change { $0.photo = image; $0.colors = [.black] } }
                }
                Spacer()
                Menu("Presets") {
                    Button("Save Preset…") { preset(save: true) }
                    Button("Load Preset…") { preset(save: false) }
                }.fixedSize()
            }
            Group {
                Picker("Aspect ratio", selection: Binding(get: { backdrop.ratio }, set: { v in change { $0.ratio = v } })) {
                    Text("Fit").tag(CGFloat.zero)
                    Text("1:1").tag(CGFloat(1))
                    Text("4:3").tag(CGFloat(4)/3)
                    Text("16:9").tag(CGFloat(16)/9)
                    Text("9:16").tag(CGFloat(9)/16)
                }
                HStack {
                    Button("Auto Align") {
                        let alignment = session.document.balancedAlignment()
                        change { $0.alignment = alignment }
                    }
                    Spacer()
                    ForEach(0..<4) { i in
                        let pt = [CGPoint(x: 0, y: 0.5), CGPoint(x: 0.5, y: 0), CGPoint(x: 0.5, y: 1), CGPoint(x: 1, y: 0.5)][i]
                        Button { change { $0.alignment = pt } } label: {
                            Image(systemName: pt.x == 0 ? "arrow.left" : pt.x == 1 ? "arrow.right" : pt.y == 0 ? "arrow.up" : "arrow.down")
                        }
                    }
                }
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

    private func preset(save: Bool) {
        let panel = save ? NSSavePanel() : NSOpenPanel()
        panel.allowedContentTypes = [.propertyList]
        panel.nameFieldStringValue = "Background.plist"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            if save { try backdrop.preset().write(to: url, options: .atomic) }
            else { session.document.setBackdrop(try Backdrop.preset(Data(contentsOf: url))) }
        } catch { session.controller?.report(error) }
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
