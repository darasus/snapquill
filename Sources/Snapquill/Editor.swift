import SwiftUI
import SnipCore

extension Mark.Tool {
    var symbol: String {
        switch self {
        case .select: return "cursorarrow"
        case .arrow: return "arrow.up.right"
        case .box: return "rectangle"
        case .fill: return "rectangle.fill"
        case .ellipse: return "circle"
        case .line: return "line.diagonal"
        case .pen: return "pencil.tip"
        case .redact: return "rectangle.slash.fill"
        case .text: return "textformat"
        case .crop: return "crop"
        case .image: return "photo.badge.plus"
        case .highlight: return "highlighter"
        case .counter: return "1.circle.fill"
        case .spotlight: return "rectangle.inset.filled"
        case .pixelate: return "checkerboard.rectangle"
        case .blur: return "drop.halffull"
        }
    }

    var key: String {
        switch self {
        case .select: return "V"
        case .arrow: return "A"
        case .box: return "R"
        case .fill: return "F"
        case .ellipse: return "E"
        case .line: return "L"
        case .pen: return "P"
        case .redact: return "X"
        case .text: return "T"
        case .crop: return "C"
        case .highlight: return "H"
        case .counter: return "N"
        case .spotlight: return "S"
        case .pixelate: return "M"
        case .blur: return "B"
        case .image: return ""
        }
    }
}

struct Editor: View {
    @ObservedObject var session: MarkupSession
    @State private var resizeOpen = false
    @State private var backgroundOpen = false
    @State private var colorOpen = false
    @State private var arrowOpen = false
    @State private var resizeGroup = UUID()
    @State private var widthOpen = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tool: Mark.Tool { session.activeTool }
    private var showsStyles: Bool {
        session.selection != nil || ![.select, .crop, .spotlight].contains(tool)
    }

    var body: some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    imageTools.frame(width: 188, alignment: .trailing)
                    drawingTools
                    // Reserve the same width on both sides so the drawing tools never shift.
                    ZStack { if showsStyles { styles } }
                        .frame(width: 188, alignment: .leading)
                }.fixedSize()
                VStack(spacing: 8) {
                    drawingTools
                    HStack(spacing: 12) {
                        imageTools
                        if showsStyles { styles }
                    }
                }.fixedSize()
            }
            .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: tool)
            .padding(.horizontal, 12).padding(.top, 6)
            if tool == .crop {
                Picker("Crop ratio", selection: $session.cropRatio) {
                    Text("Free").tag(CGFloat.zero)
                    Text("1:1").tag(CGFloat(1))
                    Text("4:3").tag(CGFloat(4)/3)
                    Text("16:9").tag(CGFloat(16)/9)
                    Text("9:16").tag(CGFloat(9)/16)
                }.pickerStyle(.segmented).frame(width: 330)
            }
            CanvasHost(session: session).padding(22)
        }
        .frame(minWidth: 510, minHeight: 320)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { DispatchQueue.main.async { session.canvas?.window?.makeFirstResponder(session.canvas) } }
    }

    private func button(_ item: Mark.Tool) -> some View {
        RoundButton("\(item.rawValue)  \(item.key)", item.symbol, selected: session.tool == item, diameter: 32) {
            session.choose(item)
        }
    }

    private var imageTools: some View {
        HStack(spacing: 2) {
            Menu {
                Button("Save Editable Project…", systemImage: "doc.badge.plus") { session.saveProject() }
                Button("Copy Text or QR Code", systemImage: "text.viewfinder") { session.recognizeImage() }
                Divider()
                Button("Resize…", systemImage: "arrow.up.left.and.arrow.down.right") { resizeOpen = true }
                Button("Rotate Left", systemImage: "rotate.left") { session.apply(.counterclockwise) }
                Button("Rotate Right", systemImage: "rotate.right") { session.apply(.clockwise) }
                Button("Flip Horizontally", systemImage: "arrow.left.and.right") { session.apply(.horizontal) }
                Button("Flip Vertically", systemImage: "arrow.up.and.down") { session.apply(.vertical) }
            } label: { Image(systemName: "ellipsis.circle").frame(width: 24) }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("Image and project")
            .sheet(isPresented: $resizeOpen) { ResizeImage(session: session) }
            button(.crop)
            RoundButton("Insert Image…", Mark.Tool.image.symbol) { session.insertImage() }
            RoundButton("Background", "photo.on.rectangle", selected: !session.document.backdrop.colors.isEmpty) {
                session.canvas?.window?.makeFirstResponder(session.canvas)
                backgroundOpen.toggle()
            }
            .popover(isPresented: $backgroundOpen, arrowEdge: .bottom) {
                BackgroundOptions(session: session)
            }
        }.padding(4).floatingSurface(Capsule())
    }

    private var separator: some View { Divider().frame(height: 17).padding(.horizontal, 3) }

    private var drawingTools: some View {
        HStack(spacing: 2) {
            button(.select)
            separator
            ForEach([Mark.Tool.box, .fill, .ellipse, .line, .arrow, .text], id: \.self) { button($0) }
            separator
            button(session.privacy)
            ForEach([Mark.Tool.spotlight, .counter, .pen, .highlight], id: \.self) { button($0) }
        }.padding(4).floatingSurface(Capsule())
    }

    @ViewBuilder private var styles: some View {
        HStack(spacing: 2) {
            if [.pixelate, .blur, .redact].contains(tool) {
                Menu {
                    ForEach([Mark.Tool.pixelate, .blur, .redact], id: \.self) { item in
                        Button("\(item.rawValue)  \(item.key)", systemImage: item.symbol) {
                            session.changePrivacy(item)
                        }
                    }
                } label: {
                    Text(tool.rawValue).font(.system(size: 13, weight: .medium))
                        .padding(.leading, 9)
                }.menuStyle(.borderlessButton).fixedSize().help("Privacy effect")
            }
            if ![.select, .crop, .redact, .spotlight, .image, .pixelate, .blur].contains(tool) {
                Button { colorOpen.toggle() } label: {
                    HStack(spacing: 4) {
                        Circle().fill(Color(nsColor: session.color)).frame(width: 17, height: 17)
                            .overlay(Circle().strokeBorder(.primary.opacity(0.13)))
                            .padding(2).overlay(Circle().strokeBorder(.primary.opacity(0.4), lineWidth: 1.2))
                        chevron
                    }.frame(width: 42, height: 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("Color").accessibilityLabel("Color")
                .popover(isPresented: $colorOpen, arrowEdge: .bottom) { colorOptions }
            }
            if ![.select, .crop, .redact, .spotlight, .image, .fill].contains(tool) {
                Button { widthOpen.toggle() } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "line.diagonal").font(.system(size: 16, weight: .heavy))
                        chevron
                    }.frame(width: 40, height: 32).contentShape(Rectangle())
                }.buttonStyle(.plain).help("Size and stroke").accessibilityLabel("Size and stroke")
                    .popover(isPresented: $widthOpen, arrowEdge: .bottom) { widthOptions }
            }
            if tool == .text {
                Menu {
                    ForEach(Mark.Typeface.allCases, id: \.self) { style in
                        Button(style.rawValue) {
                            session.typeface = style
                            session.restyle { $0.typeface = style }
                        }
                    }
                } label: { Image(systemName: "textformat").frame(width: 22) }
                .menuStyle(.borderlessButton).fixedSize().help("Text style")
            }
            if tool == .arrow {
                Button { arrowOpen.toggle() } label: {
                    HStack(spacing: 4) {
                        Image(systemName: symbol(session.head)).font(.system(size: 16, weight: .semibold))
                        chevron
                    }.frame(width: 42, height: 32).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Arrow style").accessibilityLabel("Arrow style")
                .popover(isPresented: $arrowOpen, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Mark.Head.allCases, id: \.self) { style in
                            Button {
                                session.head = style
                                session.restyle { $0.head = style }
                                arrowOpen = false
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: symbol(style)).frame(width: 18)
                                    Text(style.rawValue)
                                    Spacer()
                                    if style == session.head { Image(systemName: "checkmark").foregroundStyle(.tint) }
                                }.padding(7).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }.frame(width: 144).padding(8).inspectorSurface()
                }
            }
            if let id = session.selection {
                RoundButton("Delete  ⌫", "trash") {
                    session.document.remove(id)
                    session.selection = nil
                }
            }
        }
        .padding(.horizontal, 6).frame(height: 40)
        .floatingSurface(Capsule())
    }

    private var chevron: some View {
        Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary)
    }

    private func symbol(_ head: Mark.Head) -> String {
        switch head {
        case .solid: return "location.fill"
        case .open: return "arrow.up.right"
        case .double: return "arrow.up.right.and.arrow.down.left"
        case .curved: return "arrow.turn.up.right"
        }
    }

    private var colorOptions: some View {
        let binding = Binding(get: { Color(nsColor: session.color) }, set: { value in
            session.color = NSColor(value).usingColorSpace(.sRGB) ?? NSColor(value)
            session.restyle { $0.color = session.color }
        })
        return VStack(spacing: 14) {
            HStack(spacing: 7) {
                ForEach([Color.red, .orange, .yellow, .green, .blue, .purple, .black, .white], id: \.self) { swatch in
                    Button { binding.wrappedValue = swatch; colorOpen = false } label: {
                        Circle().fill(swatch).frame(width: 22, height: 22)
                            .overlay(Circle().strokeBorder(.primary.opacity(0.16)))
                    }.buttonStyle(.plain).accessibilityLabel(swatch.description)
                }
            }
            HStack {
                Text("Custom color")
                Spacer()
                ColorPicker("Custom color", selection: binding, supportsOpacity: false).labelsHidden()
            }
        }.padding(16).frame(width: 257).inspectorSurface()
    }

    private var widthOptions: some View {
        VStack(spacing: 12) {
            HStack {
                Text([.blur, .pixelate].contains(tool) ? "Strength" : "Size").font(.headline)
                Spacer()
                Text("\(Int(session.weight.rounded()))").monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: Binding(get: { session.weight }, set: { value in
                session.weight = value
                session.restyle(group: resizeGroup) { $0.width = max(1, value / (session.canvas?.scale ?? 1)) }
            }), in: 1...16, step: 1) { editing in
                if !editing { resizeGroup = UUID() }
            }
            .accessibilityLabel("Size")
            .onDisappear { resizeGroup = UUID() }
            if [.line, .arrow, .box, .ellipse].contains(tool) {
                HStack {
                    Text("Dashed line")
                    Spacer()
                    Toggle("Dashed line", isOn: Binding(get: { session.dashed }, set: { value in
                        session.dashed = value
                        session.restyle { $0.dashed = value }
                    })).labelsHidden().toggleStyle(.switch).controlSize(.small)
                }
            }
        }.padding(16).frame(width: 224).inspectorSurface()
    }
}
