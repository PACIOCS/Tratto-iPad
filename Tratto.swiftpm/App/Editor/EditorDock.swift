import SwiftUI
import UIKit

// La dock degli strumenti (toolCard di EditorActivity): strumenti, riga con tipo di tratto, colori e spessori,
// fascia delle opzioni. Si trascina e si aggancia in uno degli 8 posti; mentre si sposta lo schermo si scurisce.

/// Posti d'aggancio della dock.
enum DockSpot {
    static let top = 0, bottom = 1, left = 2, right = 3, bottomLeft = 4, bottomRight = 5, leftLow = 6, rightLow = 7
    static let count = 8
    static let names = ["In alto", "In basso", "A sinistra in alto", "A destra in alto", "In basso a sinistra",
                        "In basso a destra", "A sinistra in basso", "A destra in basso"]

    static func vertical(_ d: Int) -> Bool { d == left || d == right || d == leftLow || d == rightLow }
    static func atBottom(_ d: Int) -> Bool { d == bottom || d == bottomLeft || d == bottomRight }
    static func onLeft(_ d: Int) -> Bool { d == left || d == leftLow }
}

/// Misure della dock per lo spazio disponibile (layoutToolCard): su schermi larghi sta fra i pulsanti in alto,
/// su quelli stretti va sotto e prende tutta la larghezza.
struct DockGeometry {
    let size: CGSize
    static let gap: CGFloat = 12
    static let sideW: CGFloat = 5 * 44 + 8 + 2
    var W: CGFloat { size.width }
    var H: CGFloat { size.height }
    var g: CGFloat { DockGeometry.gap }
    var below: CGFloat { g + 52 + 8 }
    var oneRow: Bool { W - 2 * (DockGeometry.sideW + 2 * g) >= 520 }
    var cardTop: CGFloat { oneRow ? g : below }

    func maxLength(_ d: Int) -> CGFloat {
        if DockSpot.vertical(d) { return max(120, H - below - g) }
        if d == DockSpot.top { return max(200, oneRow ? W - 2 * (DockGeometry.sideW + 2 * g) : W - 2 * g) }
        return max(200, W - 2 * g)
    }

    /// Aggancio della dock ferma: allineamento e margini nel palco. Non dipende dalla grandezza misurata della
    /// dock, così non esce mai dallo schermo quando cambia altezza (riga delle opzioni aperta o chiusa).
    func anchor(_ d: Int) -> (Alignment, EdgeInsets) {
        switch d {
        case DockSpot.bottom: return (.bottom, EdgeInsets(top: 0, leading: g, bottom: g, trailing: g))
        case DockSpot.bottomLeft: return (.bottomLeading, EdgeInsets(top: 0, leading: g, bottom: g, trailing: 0))
        case DockSpot.bottomRight: return (.bottomTrailing, EdgeInsets(top: 0, leading: 0, bottom: g, trailing: g))
        case DockSpot.left: return (.topLeading, EdgeInsets(top: below, leading: g, bottom: g, trailing: 0))
        case DockSpot.right: return (.topTrailing, EdgeInsets(top: below, leading: 0, bottom: g, trailing: g))
        case DockSpot.leftLow: return (.bottomLeading, EdgeInsets(top: below, leading: g, bottom: g, trailing: 0))
        case DockSpot.rightLow: return (.bottomTrailing, EdgeInsets(top: below, leading: 0, bottom: g, trailing: g))
        default: return (.top, EdgeInsets(top: cardTop, leading: g, bottom: 0, trailing: g))
        }
    }

    /// Centro della dock (grande `s`) nel posto d.
    func center(_ d: Int, _ s: CGSize) -> CGPoint {
        let bottomY = H - g - s.height / 2
        switch d {
        case DockSpot.bottom: return CGPoint(x: W / 2, y: bottomY)
        case DockSpot.bottomLeft: return CGPoint(x: g + s.width / 2, y: bottomY)
        case DockSpot.bottomRight: return CGPoint(x: W - g - s.width / 2, y: bottomY)
        case DockSpot.left: return CGPoint(x: g + s.width / 2, y: below + s.height / 2)
        case DockSpot.right: return CGPoint(x: W - g - s.width / 2, y: below + s.height / 2)
        case DockSpot.leftLow: return CGPoint(x: g + s.width / 2, y: max(below + s.height / 2, bottomY))
        case DockSpot.rightLow: return CGPoint(x: W - g - s.width / 2, y: max(below + s.height / 2, bottomY))
        default: return CGPoint(x: W / 2, y: cardTop + s.height / 2)
        }
    }

    /// Zone che si illuminano mentre si trascina la dock.
    var zones: [CGRect] {
        let thick: CGFloat = 48
        let lenH = min(W * 0.46, 420)
        let lenS = max(40, min(220, (W - lenH) / 2 - 2 * g))
        let avail = H - below - g
        let lenV = max(60, min(avail * 0.42, 360))
        var z = [CGRect](repeating: .zero, count: DockSpot.count)
        z[DockSpot.top] = CGRect(x: (W - lenH) / 2, y: g, width: lenH, height: thick)
        z[DockSpot.bottom] = CGRect(x: (W - lenH) / 2, y: H - g - thick, width: lenH, height: thick)
        z[DockSpot.bottomLeft] = CGRect(x: g, y: H - g - thick, width: lenS, height: thick)
        z[DockSpot.bottomRight] = CGRect(x: W - g - lenS, y: H - g - thick, width: lenS, height: thick)
        z[DockSpot.left] = CGRect(x: g, y: below, width: thick, height: lenV)
        z[DockSpot.right] = CGRect(x: W - g - thick, y: below, width: thick, height: lenV)
        z[DockSpot.leftLow] = CGRect(x: g, y: H - g - thick - lenV, width: thick, height: lenV)
        z[DockSpot.rightLow] = CGRect(x: W - g - thick, y: H - g - thick - lenV, width: thick, height: lenV)
        return z
    }

    /// Posto più vicino al dito.
    func nearest(_ p: CGPoint) -> Int {
        var best = 0
        var bd = CGFloat.greatestFiniteMagnitude
        for (i, r) in zones.enumerated() {
            let dx = max(0, max(r.minX - p.x, p.x - r.maxX)), dy = max(0, max(r.minY - p.y, p.y - r.maxY))
            let d = dx * dx + dy * dy
            if d < bd { bd = d; best = i }
        }
        return best
    }
}

struct DockSizeKey: PreferenceKey {
    static var defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) { value = nextValue() }
}

struct StripHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

struct CoreWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

// MARK: - Dock

struct DockView: View {
    @ObservedObject var model: EditorModel
    /// Posto per l'orientamento (durante il trascinamento quello della zona sotto il dito).
    let spot: Int
    let maxLength: CGFloat
    let dragging: Bool
    let onDrag: (DragGesture.Value) -> Void
    let onDragEnd: (DragGesture.Value) -> Void
    @State private var coreWidth: CGFloat = 0
    @Environment(\.trattoGlassMode) private var glassMode
    @Namespace private var glassNS

    private var vertical: Bool { DockSpot.vertical(spot) }
    private var showQuick: Bool { model.quickOpen && !dragging }
    private var showOptions: Bool { model.optionsOpen && model.quickOpen && !dragging && !vertical }

    var body: some View {
        content
            .shadow(color: .black.opacity(dragging ? 0.22 : 0), radius: dragging ? 12 : 0, y: dragging ? 4 : 0)
            .scaleEffect(dragging ? 1.04 : 1)
            .fixedSize()
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 14, coordinateSpace: .named("stage"))
            .onChanged(onDrag)
            .onEnded(onDragEnd)
    }

    @ViewBuilder private var content: some View {
        if vertical {
            HStack(spacing: 0) {
                if DockSpot.onLeft(spot) {
                    strip
                    if showQuick { Rectangle().fill(LC.line).frame(width: 1); quick }
                } else {
                    if showQuick { quick; Rectangle().fill(LC.line).frame(width: 1) }
                    strip
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
            .simultaneousGesture(dragGesture)
            .trattoGlass(.rounded(20), lift: .low)
        } else if glassMode == .glass {
            // Liquid Glass: strumenti e opzioni sono due vetri che si separano e si fondono
            TrattoGlassGroup(spacing: 8) {
                VStack(spacing: 8) {
                    if DockSpot.atBottom(spot) {
                        if showOptions { glassOptions }
                        glassCore
                    } else {
                        glassCore
                        if showOptions { glassOptions }
                    }
                }
            }
        } else {
            VStack(spacing: 0) {
                if DockSpot.atBottom(spot) {
                    if showOptions { options; Rectangle().fill(LC.line).frame(width: coreWidth, height: 1) }
                    core
                } else {
                    core
                    if showOptions { Rectangle().fill(LC.line).frame(width: coreWidth, height: 1); options }
                }
            }
            .padding(.horizontal, 4)
            .trattoGlass(.rounded(20), lift: .low)
        }
    }

    private var glassCore: some View {
        core.padding(.horizontal, 4)
            .trattoGlass(.rounded(24), interactive: true)
            .trattoGlassID("core", in: glassNS)
    }

    private var glassOptions: some View {
        options.padding(.horizontal, 4)
            .trattoGlass(.rounded(24))
            .trattoGlassID("options", in: glassNS)
    }

    /// Strumenti e colori: da qui si trascina la dock.
    private var core: some View {
        VStack(spacing: 0) {
            if DockSpot.atBottom(spot) {
                if showQuick { quick; Rectangle().fill(LC.line).frame(height: 1) }
                strip
            } else {
                strip
                if showQuick { Rectangle().fill(LC.line).frame(height: 1); quick }
            }
        }
        .fixedSize()
        .background(GeometryReader { g in Color.clear.preference(key: CoreWidthKey.self, value: g.size.width) })
        .onPreferenceChange(CoreWidthKey.self) { coreWidth = $0 }
        .contentShape(Rectangle())
        .simultaneousGesture(dragGesture)
    }

    private var strip: some View {
        ToolStrip(model: model, vertical: vertical, maxLength: maxLength)
            .padding(vertical ? .horizontal : .vertical, 4)
            .background(GeometryReader { g in Color.clear.preference(key: StripHeightKey.self, value: g.size.height) })
    }

    private var quick: some View {
        QuickRow(model: model, vertical: vertical, maxLength: maxLength)
            .padding(vertical ? .horizontal : .vertical, 4)
    }

    private var options: some View {
        OptionsPanel(model: model)
            .frame(width: max(200, coreWidth))
    }
}

// MARK: - Strumenti

struct ToolStrip: View {
    @ObservedObject var model: EditorModel
    let vertical: Bool
    let maxLength: CGFloat

    var body: some View {
        let c = model.canvas
        FlowLayout(vertical: vertical, maxLength: maxLength) {
            tool("pen", "Penna", .pen, badge: model.uiInk(c.penColor))
            tool("highlighter", "Evidenziatore", .highlighter, badge: model.uiInk(c.hlColor))
            tool("eraser", "Gomma", .eraser)
            tool("lasso", "Lazo", .lasso)
            tool("text", "Testo", .text)
            EIcon(icon: "plus", label: "Inserisci", active: model.pop == .insert) { model.pop = .insert }
                .popover(isPresented: model.popBinding(.insert)) { InsertMenu(model: model).compactPopover() }
            EIcon(icon: "mic", label: model.audio.isRecording ? "Ferma la registrazione" : "Registra audio",
                  active: model.audio.isRecording) { model.toggleRecording() }
            DockSep(vertical: vertical)
            EIcon(icon: "shapes", label: "Riconoscimento forme", active: c.shapeAuto) { model.toggleShapes() }
            EIcon(icon: "ruler", label: "Righello", active: c.rulerOn) { model.toggleRuler() }
            tool("laser", "Puntatore laser", .laser)
        }
    }

    private func tool(_ icon: String, _ label: String, _ t: CanvasView.Tool, badge: ARGB? = nil) -> some View {
        EIcon(icon: icon, label: label, active: model.canvas.tool == t, badge: badge,
              action: { model.tapTool(t) }, longPress: { model.longPressTool(t) })
    }
}

// MARK: - Riga sotto gli strumenti: tipo di tratto, colori, spessori

struct QuickRow: View {
    @ObservedObject var model: EditorModel
    let vertical: Bool
    let maxLength: CGFloat

    var body: some View {
        let c = model.canvas
        let t = c.tool
        FlowLayout(vertical: vertical, maxLength: maxLength) {
            if t == .pen {
                styleBox
                DockSep(vertical: vertical)
            }
            if t == .laser {
                ForEach(0..<EditorModel.laserColors.count, id: \.self) { i in
                    SwatchDot(color: EditorModel.laserColors[i], selected: i == model.laserColorIdx)
                        .onTapGesture { model.setLaserColor(i) }
                        .accessibilityLabel("Colore del laser \(i + 1)")
                }
            } else if t == .pen || t == .highlighter || t == .text {
                let sw = model.currentSwatches
                let cur = model.currentColor
                ForEach(0..<sw.count, id: \.self) { i in
                    SwatchDot(color: c.shownColor(sw[i]), selected: sw[i] == cur)
                        .onTapGesture {
                            if sw[i] == model.currentColor { model.pop = .swatch(i) } else { model.setCurrentColor(sw[i]) }
                        }
                        .onLongPressGesture(minimumDuration: 0.45) { model.pop = .swatch(i) }
                        .popover(isPresented: model.popBinding(.swatch(i))) {
                            PaletteMenu(model: model, current: sw[i]) { col in model.setSwatch(i, col) }.compactPopover()
                        }
                        .accessibilityLabel("Colore \(i + 1)")
                        .accessibilityAddTraits(sw[i] == cur ? .isSelected : [])
                }
                EIcon(icon: "palette", label: "Altri colori") { model.pop = .palette }
                    .popover(isPresented: model.popBinding(.palette)) {
                        PaletteMenu(model: model, current: model.currentColor) { col in model.setCurrentColor(col) }.compactPopover()
                    }
            }
            DockSep(vertical: vertical)
            widths
            EIcon(icon: "settings", label: "Altre opzioni dello strumento", active: model.optionsOpen) {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { model.setOptionsOpen(!model.optionsOpen) }
            }
        }
    }

    /// Anteprima del tipo di tratto: toccandola si sceglie fra i tipi.
    private var styleBox: some View {
        let c = model.canvas
        return Button { model.pop = .style } label: {
            StrokeSample(style: c.penStyle, color: c.penStyle == Stroke.Style.neon ? 0xFF00B8D4 : model.uiInk(c.penColor),
                         width: 4, points: 24)
                .frame(width: vertical ? 40 : 64, height: vertical ? 28 : 32)
                .background(RoundedRectangle(cornerRadius: 8).fill(LC.surface))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(LC.line, lineWidth: 1))
                .padding(vertical ? .vertical : .horizontal, 4)
                .frame(width: vertical ? 40 : nil, height: vertical ? nil : 40)
        }
        .buttonStyle(PressStyle(radius: 8))
        .accessibilityLabel("Tipo di tratto: " + Stroke.Style.names[Int(c.penStyle)])
        .popover(isPresented: model.popBinding(.style)) { StylePickerMenu(model: model).compactPopover() }
    }

    @ViewBuilder private var widths: some View {
        let c = model.canvas
        switch c.tool {
        case .pen, .highlighter:
            let ws = c.tool == .pen ? model.penWidths : model.hlWidths
            let cur = c.tool == .pen ? c.penWidth : c.hlWidth
            ForEach(0..<ws.count, id: \.self) { i in
                WidthDotView(index: i, selected: ws[i] == cur)
                    .onTapGesture {
                        let now = c.tool == .pen ? c.penWidth : c.hlWidth
                        if ws[i] == now { model.pop = .width(i) } else { model.setWidth(ws[i]) }
                    }
                    .onLongPressGesture(minimumDuration: 0.45) { model.pop = .width(i) }
                    .popover(isPresented: model.popBinding(.width(i))) { WidthMenu(model: model, index: i).compactPopover() }
                    .accessibilityLabel("Spessore \(i + 1)")
            }
        case .eraser:
            let sel = model.eraserSizeIndex
            ForEach(0..<EditorModel.eraserSizes.count, id: \.self) { i in
                WidthDotView(index: i, selected: i == sel, ring: true)
                    .onTapGesture { c.eraserSize = EditorModel.eraserSizes[i]; model.bump() }
                    .accessibilityLabel("Gomma \(i + 1) di \(EditorModel.eraserSizes.count)")
            }
        case .lasso:
            // due modalità sempre a vista: a mano libera o a rettangolo
            EIcon(icon: "free_select", label: "Selezione libera", active: !c.lassoRect) { c.lassoRect = false; model.bump() }
            EIcon(icon: "rect_select", label: "Selezione rettangolare", active: c.lassoRect) { c.lassoRect = true; model.bump() }
            if !vertical {
                Text(c.lassoRect ? "Rettangolo" : "Libera").font(.t(14)).foregroundColor(LC.muted)
                    .padding(.leading, 4).padding(.trailing, 8).frame(height: 40)
            }
        case .text:
            let f = Int((c.textStyle >> 8) & 15)
            Button { model.setOptionsOpen(true) } label: {
                Text(TextItem.fontNames[min(f, TextItem.fontNames.count - 1)] + (vertical ? "" : " · \(Int(c.textSize))"))
                    .font(.t(14)).foregroundColor(LC.muted).lineLimit(1).fixedSize()
                    .padding(.horizontal, 8).frame(height: 40)
            }
            .buttonStyle(PressStyle(radius: 8))
        default:
            EmptyView()
        }
    }
}

// MARK: - Fascia delle opzioni dello strumento

struct OptionsPanel: View {
    @ObservedObject var model: EditorModel

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) { content }
                .padding(.horizontal, 16)
                .frame(height: 56)
        }
        .frame(height: 56)
        .onAppear { model.optionsPage = model.canvas.currentPage }
    }

    private func fmt1(_ v: CGFloat) -> String { String(format: "%.1f", locale: Locale(identifier: "it_IT"), Double(v)) }

    @ViewBuilder private var content: some View {
        let c = model.canvas
        switch c.tool {
        case .pen:
            OptLabel("Spessore")
            Slider(value: Binding(get: { Double(c.penWidth) }, set: { c.penWidth = max(0.5, CGFloat($0)); model.bump() }),
                   in: 0.5...30, step: 0.1).tint(LC.accent).frame(width: 160)
            OptValue(fmt1(c.penWidth))
            OptSep()
            OptChip(label: "Pressione", on: c.pressureOn) {
                c.pressureOn.toggle(); Settings.pressure = c.pressureOn; model.bump()
            }
            OptChip(label: "Forme automatiche", on: c.shapeAuto) {
                c.shapeAuto.toggle(); Settings.shapeAuto = c.shapeAuto; model.bump()
            }
            OptHint("Tieni ferma la penna a fine tratto per una forma pulita")
        case .highlighter:
            OptChip(label: "Linea retta automatica", on: c.hlStraight) { c.hlStraight.toggle(); model.bump() }
            OptSep()
            OptLabel("Spessore")
            Slider(value: Binding(get: { Double(c.hlWidth) }, set: { c.hlWidth = max(2, CGFloat($0)); model.bump() }),
                   in: 2...60, step: 0.1).tint(LC.accent).frame(width: 160)
            OptValue(fmt1(c.hlWidth))
            OptSep()
            OptHint("Resta sotto l'inchiostro. Tieni ferma la penna per raddrizzare il tratto")
        case .eraser:
            let modes: [(String, CanvasView.EraserMode)] = [("Parziale", .partial), ("Tratto intero", .stroke), ("Solo evidenziatore", .highlighter)]
            ForEach(0..<modes.count, id: \.self) { i in
                OptChip(label: modes[i].0, on: c.eraserMode == modes[i].1) { c.eraserMode = modes[i].1; model.bump() }
            }
            OptSep()
            OptLabel("Grandezza")
            let sel = model.eraserSizeIndex
            ForEach(0..<EditorModel.eraserSizes.count, id: \.self) { i in
                WidthDotView(index: i, selected: i == sel, ring: true)
                    .onTapGesture { c.eraserSize = EditorModel.eraserSizes[i]; model.bump() }
            }
            Slider(value: Binding(get: { Double(c.eraserSize) }, set: { c.eraserSize = max(4, CGFloat($0).rounded()); model.bump() }),
                   in: 4...80).tint(LC.accent).frame(width: 120)
            OptValue("\(Int(c.eraserSize.rounded()))")
            OptSep()
            OptChip(label: "Cancella la pagina", color: LC.danger) {
                model.confirm("Cancellare la pagina?", "Tutto il contenuto della pagina corrente verrà eliminato (puoi annullare).",
                              "Cancella") { c.clearPage(c.currentPage) }
            }
            OptHint("Con il doppio tocco della Pencil passi alla gomma e torni indietro")
        case .lasso:
            OptChip(label: "Libera", on: !c.lassoRect) { c.lassoRect = false; model.bump() }
            OptChip(label: "Rettangolare", on: c.lassoRect) { c.lassoRect = true; model.bump() }
            OptSep()
            OptChip(label: model.isWhiteboard ? "Seleziona tutto" : "Seleziona tutta la pagina") { c.selectAllOnPage() }
            if CanvasView.hasClipboard { OptChip(label: "Incolla") { c.paste() } }
        case .text:
            textOptions
        case .laser:
            OptHint("Il tratto del puntatore scompare da solo dopo un istante: scegli il colore nella barra")
        }
    }

    @ViewBuilder private var textOptions: some View {
        let c = model.canvas
        let pages = model.pages
        let zp = pages.isEmpty ? nil : pages[min(c.currentPage, pages.count - 1)]
        let zs = (zp != nil && !model.isWhiteboard && zp!.pdfIndex < 0)
            ? Templates.zones(zp!.template, w: zp!.w, h: zp!.h) : []
        if zs.isEmpty {
            OptHint("Tocca la pagina dove vuoi scrivere")
            OptSep()
        } else {
            OptLabel("Scrivi nel modello")
            ForEach(0..<zs.count, id: \.self) { i in
                OptChip(label: zs[i].name) {
                    c.insertTextInZone(CanvasView.TextZone(rect: zs[i].rect, lineTop: zs[i].lineTop, step: zs[i].step))
                }
            }
            OptChip(label: "Testo libero", on: c.textFree) { c.textFree.toggle(); model.bump() }
            OptSep()
        }
        let curFont = Int((c.textStyle >> 8) & 15)
        ForEach(0..<TextItem.fontNames.count, id: \.self) { f in
            OptChip(label: TextItem.fontNames[f], on: curFont == f,
                    font: Font(Renderer.font(style: Int32(f) << 8, size: 14))) {
                c.textStyle = (c.textStyle & ~TextItem.fontMask) | (Int32(f) << 8)
                model.applyTextStyle()
            }
        }
        OptSep()
        EIcon(icon: "minus", label: "Testo più piccolo") {
            c.textSize = max(10, c.textSize - 2); model.applyTextStyle()
        }
        OptValue("\(Int(c.textSize))")
        EIcon(icon: "plus", label: "Testo più grande") {
            c.textSize = min(120, c.textSize + 2); model.applyTextStyle()
        }
        OptSep()
        let bits: [(Int32, String, String)] = [(TextItem.bold, "bold", "Grassetto"), (TextItem.italic, "italic", "Corsivo"),
                                               (TextItem.underline, "underline", "Sottolineato")]
        ForEach(0..<bits.count, id: \.self) { i in
            EIcon(icon: bits[i].1, label: bits[i].2, active: c.textStyle & bits[i].0 != 0) {
                c.textStyle ^= bits[i].0
                model.applyTextStyle()
            }
        }
    }
}

// MARK: - Schermo scuro con i posti della dock

struct DockShade: View {
    let zones: [CGRect]
    let selected: Int
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.opacity(scheme == .dark ? 0.6 : 0.4).ignoresSafeArea()
            ForEach(0..<zones.count, id: \.self) { i in
                let on = i == selected
                RoundedRectangle(cornerRadius: 24)
                    .fill(on ? LC.accent.opacity(0.25) : Color.white.opacity(scheme == .dark ? 0.12 : 0.2))
                    .overlay(RoundedRectangle(cornerRadius: 24)
                        .strokeBorder(on ? LC.accent : Color.white.opacity(scheme == .dark ? 0.25 : 0.5), lineWidth: on ? 2 : 1))
                    .frame(width: zones[i].width, height: zones[i].height)
                    .offset(x: zones[i].minX, y: zones[i].minY)
            }
        }
        .allowsHitTesting(false)
    }
}
