import SwiftUI

struct PreviewCard: View {
    let shot: Shot
    @ObservedObject var controller: Controller

    var size: CGSize {
        let height = 300 * CGFloat(shot.image.height) / CGFloat(shot.image.width)
        return CGSize(width: 316, height: min(max(height, 88), 300).rounded() + 63)
    }

    var body: some View {
        VStack(spacing: 7) {
            Button { controller.edit(shot) } label: {
                Image(nsImage: shot.displayImage)
                    .resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.primary.opacity(0.05))
                    .clipShape(RoundedRectangle(cornerRadius: 13))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onDrag { NSItemProvider(object: shot.displayImage) }
            .accessibilityLabel("Annotate screenshot")
            .help("Click to annotate or drag to share")
            .overlay(alignment: .topLeading) {
                PreviewIconButton("Dismiss", "xmark", compact: true, action: controller.dismiss).padding(7)
            }
            HStack(spacing: 6) {
                Text(controller.message ?? shot.dimensions)
                    .font(.system(size: 12, weight: .medium)).monospacedDigit()
                    .foregroundStyle(.primary.opacity(0.75)).lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 0)
                PreviewIconButton("Pin", "pin") { controller.pin(shot) }
                PreviewIconButton("Annotate", "pencil.tip") { controller.edit(shot) }
                PreviewIconButton("Save As…", "square.and.arrow.down") { controller.save(shot) }
                Button { controller.copy(shot) } label: {
                    Text("Copy")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 15).frame(height: 31)
                }
                .buttonStyle(PreviewGlass(shape: Capsule(), tint: .accentColor))
                .help("Copy to clipboard")
            }
            .padding(.leading, 7).padding(.trailing, 3).frame(height: 36)
        }
        .padding(8).padding(.bottom, 4)
        .frame(width: size.width, height: size.height)
        .overlaySurface(RoundedRectangle(cornerRadius: 21))
        .overlay(RoundedRectangle(cornerRadius: 21).strokeBorder(.primary.opacity(0.1)))
        .environment(\.controlActiveState, .key)
    }
}

private struct PreviewIconButton: View {
    let title: String
    let icon: String
    let compact: Bool
    let action: () -> Void

    init(_ title: String, _ icon: String, compact: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.compact = compact
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: compact ? 11 : 15, weight: compact ? .bold : .medium))
                .frame(width: compact ? 25 : 31, height: compact ? 25 : 31)
                .background(Color(nsColor: .windowBackgroundColor).opacity(compact ? 0.45 : 0), in: Circle())
        }
        .buttonStyle(PreviewGlass(shape: Circle()))
        .accessibilityLabel(title)
        .help(title)
    }
}

private struct PreviewGlass<S: InsettableShape>: ButtonStyle {
    let shape: S
    var tint: Color?

    func makeBody(configuration: Configuration) -> some View {
        surface(configuration.label)
            .contentShape(shape)
            .opacity(configuration.isPressed ? 0.8 : 1)
    }

    @ViewBuilder
    private func surface(_ label: Configuration.Label) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            // The nonactivating preview panel can desaturate a glass tint.
            // Keep the primary action legible even when another app is active.
            label
                .background(LinearGradient(colors: [.white.opacity(0.10), .clear],
                                           startPoint: .top, endPoint: .center), in: shape)
                .background((tint ?? .clear).opacity(0.88), in: shape)
                .glassEffect(.regular.tint(tint).interactive(), in: shape)
                .overlay {
                    shape.strokeBorder(
                        LinearGradient(colors: [.white.opacity(0.4), .white.opacity(0.06), .white.opacity(0.2)],
                                       startPoint: .top, endPoint: .bottom), lineWidth: 0.7
                    )
                    .allowsHitTesting(false)
                }
        } else {
            material(label)
        }
        #else
        material(label)
        #endif
    }

    private func material(_ label: Configuration.Label) -> some View {
        label.background(tint ?? .clear, in: shape)
            .background(.regularMaterial, in: shape)
            .overlay(shape.strokeBorder(.primary.opacity(0.12)))
    }
}

struct PinnedShot: View {
    let shot: Shot
    let close: () -> Void
    @State private var hover = false
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        Image(nsImage: shot.displayImage).resizable().scaledToFit()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(alignment: .topLeading) {
                if hover || voiceOver { PreviewIconButton("Unpin", "xmark", compact: true, action: close).padding(7) }
            }.onHover { hover = $0 }
    }
}
