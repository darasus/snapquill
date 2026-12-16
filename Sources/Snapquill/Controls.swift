import SwiftUI

extension View {
    func inspectorSurface() -> some View {
        background(Color(nsColor: .windowBackgroundColor).opacity(0.82))
    }

    func overlaySurface<S: InsettableShape>(_ shape: S) -> some View {
        background(Color(nsColor: .windowBackgroundColor).opacity(0.58), in: shape)
            .floatingSurface(shape)
    }

    @ViewBuilder
    func floatingSurface<S: InsettableShape>(_ shape: S) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            glassEffect(.regular, in: shape)
        } else {
            materialSurface(shape)
        }
        #else
        materialSurface(shape)
        #endif
    }

    private func materialSurface<S: InsettableShape>(_ shape: S) -> some View {
        background(.regularMaterial, in: shape)
            .overlay(shape.strokeBorder(.primary.opacity(0.1)))
    }
}

struct RoundButton: View {
    let title: String
    let icon: String
    var selected = false
    var diameter: CGFloat = 32
    let action: () -> Void
    @State private var hovered = false

    init(_ title: String, _ icon: String, selected: Bool = false,
         diameter: CGFloat = 32, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.selected = selected
        self.diameter = diameter
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: diameter * 0.46, weight: .medium))
                .foregroundStyle(selected ? Color.white : .primary)
                .frame(width: diameter, height: diameter)
                .background(selected ? Color.accentColor : Color.primary.opacity(hovered ? 0.09 : 0), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .onHover { hovered = $0 }
    }
}

struct CopyButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text("Copy")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 15)
                .frame(height: 30)
                .background(Color.accentColor, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help("Copy to clipboard")
    }
}
