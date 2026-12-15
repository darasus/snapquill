import SwiftUI
import SnipCore

extension Mark.Tool {
    var symbol: String {
        switch self {
        case .arrow: return "arrow.up.right"
        case .box: return "rectangle"
        case .pen: return "pencil.tip"
        case .redact: return "rectangle.fill"
        case .text: return "textformat"
        case .crop: return "crop"
        }
    }
}

struct Editor: View {
    @ObservedObject var session: MarkupSession
    @State private var tool = Mark.Tool.arrow
    @State private var color = Color.red
    @State private var weight = 4.0
    @State private var showStyle = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            CanvasHost(document: $session.document, tool: tool, color: NSColor(color), weight: weight)
                .padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 20)
            HStack(spacing: 5) {
                ForEach(Mark.Tool.allCases, id: \.self) { item in
                    RoundButton(item.rawValue, item.symbol, selected: tool == item, diameter: 36) {
                        tool = item
                    }
                }
                if tool != .redact && tool != .crop {
                    Divider().frame(height: 21).padding(.horizontal, 4)
                    Button { showStyle.toggle() } label: {
                        Circle().fill(color).frame(width: 20, height: 20)
                            .overlay(Circle().strokeBorder(.primary.opacity(0.16)))
                            .padding(3).overlay(Circle().strokeBorder(color, lineWidth: 1.5))
                            .frame(width: 36, height: 36).contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Color and thickness")
                    .accessibilityLabel("Color and thickness")
                    .popover(isPresented: $showStyle, arrowEdge: .top) { styleOptions }
                }
            }
            .padding(6)
            .floatingSurface(Capsule())
            .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: tool)
            .padding(.bottom, 18)
        }
        .frame(minWidth: 510, minHeight: 320)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var styleOptions: some View {
        VStack(spacing: 13) {
            HStack(spacing: 8) {
                ForEach([Color.red, .orange, .yellow, .green, .blue, .purple, .black, .white], id: \.self) { swatch in
                    Button { color = swatch } label: {
                        Circle().fill(swatch).frame(width: 20, height: 20)
                            .overlay(Circle().strokeBorder(.primary.opacity(0.14)))
                            .padding(2)
                            .overlay(Circle().strokeBorder(color == swatch ? Color.primary : .clear, lineWidth: 1.5))
                    }
                    .buttonStyle(.plain).accessibilityLabel(swatch.description)
                }
            }
            HStack(spacing: 10) {
                ColorPicker("Custom color", selection: $color, supportsOpacity: false).labelsHidden()
                Divider().frame(height: 18)
                Circle().frame(width: 3, height: 3)
                Slider(value: $weight, in: 1...14, step: 1)
                    .accessibilityLabel("Thickness")
                Circle().frame(width: 13, height: 13)
            }
        }
        .padding(16).frame(width: 284)
    }
}
