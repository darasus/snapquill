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
                CloseButton(title: "Dismiss", action: controller.dismiss)
            }
            HStack(spacing: 3) {
                Text(controller.message ?? shot.dimensions)
                    .font(.system(size: 12, weight: .medium)).monospacedDigit()
                    .foregroundStyle(.primary.opacity(0.75)).lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 0)
                RoundButton("Pin", "pin") { controller.pin(shot) }
                RoundButton("Annotate", "pencil.tip") { controller.edit(shot) }
                RoundButton("Save As…", "square.and.arrow.down") { controller.save(shot) }
                CopyButton { controller.copy(shot) }.padding(.leading, 3)
            }
            .padding(.leading, 7).padding(.trailing, 3).frame(height: 36)
        }
        .padding(8).padding(.bottom, 4)
        .frame(width: size.width, height: size.height)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 21))
        .overlay(RoundedRectangle(cornerRadius: 21).strokeBorder(.primary.opacity(0.1)))
        .environment(\.controlActiveState, .key)
    }
}

private struct CloseButton: View {
    let title: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white).frame(width: 23, height: 23)
                .background(.black.opacity(0.58), in: Circle())
        }
        .buttonStyle(.plain).padding(7).accessibilityLabel(title).help(title)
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
                if hover || voiceOver { CloseButton(title: "Unpin", action: close) }
            }.onHover { hover = $0 }
    }
}
