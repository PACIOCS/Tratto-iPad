import SwiftUI
import UIKit

// Pannelli dell'editor: barra di formattazione del testo sopra la tastiera, riascolto, finestra di zoom,
// gestione delle pagine, scelta della nota affiancata e tavolozza rapida della Pencil.

// MARK: - Barra di formattazione

struct TextFormatBar: View {
    @ObservedObject var model: EditorModel
    @ObservedObject var state: TextBarState
    @Environment(\.trattoGlassMode) private var glassMode

    var body: some View {
        let t = model.text
        let c = model.canvas
        let st = c.textStyle
        let font = min(TextItem.fontNames.count - 1, Int((st >> 8) & 15))
        let _ = state.rev
        HStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    // carattere
                    Button { model.pop = .textFont } label: {
                        HStack(spacing: 4) {
                            Text(TextItem.fontNames[font]).font(Font(Renderer.font(style: st & TextItem.fontMask, size: 14)))
                                .foregroundColor(LC.ink).lineLimit(1)
                            Spacer(minLength: 0)
                            IconView("chevron_down", size: 18, color: LC.muted)
                        }
                        .padding(.leading, 12).padding(.trailing, 8)
                        .frame(minWidth: 120).frame(height: 40)
                        .background(RoundedRectangle(cornerRadius: 10).fill(LC.ink.opacity(0.06)))
                    }
                    .buttonStyle(PressStyle(radius: 10))
                    .accessibilityLabel("Carattere: " + TextItem.fontNames[font])
                    .popover(isPresented: model.popBinding(.textFont)) {
                        MenuBox(width: 220) {
                            ForEach(0..<TextItem.fontNames.count, id: \.self) { i in
                                MenuRow(title: TextItem.fontNames[i], on: font == i,
                                        font: Font(Renderer.font(style: Int32(i) << 8, size: 16))) {
                                    model.pop = nil
                                    t.setFont(i)
                                }
                            }
                        }
                        .compactPopover()
                    }
                    Spacer().frame(width: 8)
                    // grandezza in punti
                    HStack(spacing: 0) {
                        EIcon(icon: "minus", label: "Testo più piccolo") { model.stepTextSize(-1) }
                        Text("\(t.shownSizePt)").font(.tMedium(14)).foregroundColor(LC.ink).frame(minWidth: 32)
                        EIcon(icon: "plus", label: "Testo più grande") { model.stepTextSize(1) }
                    }
                    .frame(height: 40)
                    .background(RoundedRectangle(cornerRadius: 10).fill(LC.ink.opacity(0.06)))
                    Spacer().frame(width: 8)
                    // colore
                    SwatchDot(color: c.shownColor(c.penColor))
                        .onTapGesture { model.pop = .textColor }
                        .accessibilityLabel("Colore del testo")
                        .popover(isPresented: model.popBinding(.textColor)) {
                            PaletteMenu(model: model, current: c.penColor) { col in model.setCurrentColor(col) }.compactPopover()
                        }
                    sep
                    toggle("bold", TextItem.bold, "Grassetto")
                    toggle("italic", TextItem.italic, "Corsivo")
                    toggle("underline", TextItem.underline, "Sottolineato")
                    toggle("strike", TextItem.strike, "Barrato")
                    toggle("highlighter", TextItem.highlight, "Evidenzia")
                    sep
                    list("checklist", "☐ ", "Lista di controllo")
                    list("bullets", "• ", "Elenco puntato")
                    list("numbers", "1. ", "Elenco numerato")
                    sep
                    EIcon(icon: "indent", label: "Aumenta rientro") { t.indent(true) }
                    EIcon(icon: "outdent", label: "Riduci rientro") { t.indent(false) }
                    sep
                    let al = Int((st >> TextItem.alignShift) & 3)
                    EIcon(icon: al == 1 ? "align_center" : al == 2 ? "align_right" : "align_left", label: "Allineamento") {
                        t.cycleAlign()
                    }
                }
                .padding(.horizontal, 8)
            }
            Rectangle().fill(LC.line).frame(width: 1, height: 28)
            done
        }
        .frame(height: 52)
        .modifier(BarSurface(glass: glassMode == .glass))
    }

    /// «Fatto»: su iOS 26 è il pulsante principale di vetro.
    @ViewBuilder private var done: some View {
        if glassMode == .glass {
            Button { model.text.commit() } label: { IconView("check", size: 22, color: .white).frame(width: 28, height: 28) }
                .trattoPrimaryButton()
                .accessibilityLabel("Fatto")
                .padding(.leading, 6).padding(.trailing, 6)
        } else {
            EIcon(icon: "check", label: "Fatto") { model.text.commit() }
                .padding(.leading, 4).padding(.trailing, 8)
        }
    }

    /// Su iOS 26 la barra galleggia come una capsula di vetro sopra la tastiera; altrimenti è una barra piena.
    private struct BarSurface: ViewModifier {
        let glass: Bool
        func body(content: Content) -> some View {
            if glass {
                content.trattoGlass(.rounded(26), interactive: true)
                    .padding(.horizontal, 8).padding(.bottom, 6)
            } else {
                content
                    .trattoGlass(.rect, lift: .none, border: false)
                    .overlay(alignment: .top) { Hairline() }
                    .shadow(color: .black.opacity(0.12), radius: 8, y: -2)
            }
        }
    }

    private var sep: some View { Rectangle().fill(LC.line).frame(width: 1, height: 28).padding(.horizontal, 8) }

    private func toggle(_ icon: String, _ bit: Int32, _ label: String) -> some View {
        EIcon(icon: icon, label: label, active: model.text.bitActive(bit)) { model.text.toggleBit(bit) }
    }

    private func list(_ icon: String, _ prefix: String, _ label: String) -> some View {
        EIcon(icon: icon, label: label, active: model.text.listActive(prefix)) { model.text.toggleList(prefix) }
    }
}

// MARK: - Riascolto

struct PlayerBar: View {
    @ObservedObject var model: EditorModel
    @ObservedObject var audio: AudioController
    let compact: Bool

    var body: some View {
        HStack(spacing: 0) {
            EIcon(icon: audio.isPlaying ? "pause" : "play", label: audio.isPlaying ? "Pausa" : "Riproduci") { audio.playPause() }
            Button { model.pop = .recordings } label: {
                HStack(spacing: 4) {
                    Text(audio.playing.map { model.recordingName($0) } ?? "Registrazione")
                        .font(.tMedium(14)).foregroundColor(LC.ink).lineLimit(1)
                    IconView("chevron_down", size: 18, color: LC.muted)
                }
                .padding(8)
            }
            .buttonStyle(PressStyle(radius: 10))
            .popover(isPresented: model.popBinding(.recordings)) { RecordingsMenu(model: model, audio: audio).compactPopover() }
            Slider(value: Binding(get: { Double(audio.positionMs) },
                                  set: { audio.seek(toMs: Int64($0), play: false) }),
                   in: 0...Double(max(1, audio.durationMs)))
                .tint(LC.accent)
            Text(timeString(audio.positionMs) + " / " + timeString(audio.durationMs))
                .font(.tMono(12)).foregroundColor(LC.muted).padding(.horizontal, 8).fixedSize()
            if !compact {
                Text("Tocca l'inchiostro per riascoltare").font(.t(12)).foregroundColor(LC.muted)
                    .padding(.horizontal, 8).lineLimit(1).fixedSize()
            }
            EIcon(icon: "close", label: "Chiudi il riascolto") { model.togglePlayer() }
        }
        .padding(.horizontal, 8).padding(.vertical, 2)
        .frame(minHeight: 48)
        .trattoGlass(.rect, interactive: false, lift: .none, surface: LC.bg, border: false)
        .overlay(alignment: .bottom) { Hairline() }
    }
}

// MARK: - Finestra di zoom

struct ZoomPadRep: UIViewRepresentable {
    let model: EditorModel
    func makeUIView(context: Context) -> ZoomPadView {
        let v = model.zoomPad ?? ZoomPadView(canvas: model.canvas)
        model.zoomPad = v
        return v
    }
    func updateUIView(_ v: ZoomPadView, context: Context) {}
}

struct ZoomPanel: View {
    @ObservedObject var model: EditorModel
    let maxHeight: CGFloat
    @State private var startH: CGFloat?
    @State private var auto = true

    var body: some View {
        VStack(spacing: 0) {
            // maniglia: trascinandola cambia l'altezza
            ZStack {
                Rectangle().fill(LC.bar)
                Capsule().fill(LC.faint).frame(width: 40, height: 4)
            }
            .frame(height: 20)
            .overlay(alignment: .top) { Hairline() }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { v in
                    if startH == nil { startH = model.zoomH }
                    model.zoomH = max(140, min(maxHeight, (startH ?? 240) - v.translation.height))
                    model.zoomPad?.fitAspect()
                    model.zoomPad?.setNeedsDisplay()
                }
                .onEnded { _ in startH = nil; ToolPrefs.set("zoomH", Double(model.zoomH)) })
            .accessibilityLabel("Ridimensiona la finestra di zoom")
            HStack(spacing: 0) {
                ZoomPadRep(model: model)
                ScrollView {
                    VStack(spacing: 0) {
                        EIcon(icon: "arrow_right", label: "Avanti") { model.zoomPad?.advance() }
                        EIcon(icon: "arrow_return", label: "A capo") { model.zoomPad?.newLine() }
                        EIcon(icon: "chevron_left", label: "Indietro") { model.zoomPad?.back() }
                        EIcon(icon: "check", label: "Avanzamento automatico", active: auto) {
                            auto.toggle()
                            model.zoomPad?.autoAdvance = auto
                            model.showToast(auto ? "Avanzamento automatico attivo" : "Avanzamento automatico disattivato")
                        }
                    }
                    .padding(4)
                }
                .frame(width: 56)
                VStack(spacing: 0) {
                    EIcon(icon: "plus", label: "Ingrandisci") { model.zoomPad?.setZoomWidth(model.canvas.zoomBox.width * 0.8) }
                    EIcon(icon: "minus", label: "Rimpicciolisci") { model.zoomPad?.setZoomWidth(model.canvas.zoomBox.width * 1.25) }
                    EIcon(icon: "chevron_down", label: "Riga sotto") { model.zoomPad?.moveVertical(1) }
                    Spacer(minLength: 0)
                }
                .padding(4)
                .frame(width: 52)
            }
            .background(LC.bar)
        }
        .frame(height: model.zoomH)
        .onAppear { auto = model.zoomPad?.autoAdvance ?? true }
    }
}

// MARK: - Pagine

struct PagesSheet: View {
    @ObservedObject var model: EditorModel
    @Environment(\.dismiss) private var dismiss
    @State private var thumbs: [ObjectIdentifier: (Int, UIImage)] = [:]
    @State private var gen = 0

    var body: some View {
        let pages = model.pages
        let cur = model.canvas.currentPage
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Tocca una pagina per le opzioni").font(.t(14)).foregroundColor(LC.muted)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8, alignment: .top)], spacing: 8) {
                        ForEach(Array(pages.enumerated()), id: \.offset) { i, p in
                            cell(i, p, current: i == cur, count: pages.count)
                        }
                    }
                }
                .padding(16)
            }
            .trattoSheetBackground(LC.surface)
            .navigationTitle("Pagine (\(pages.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Chiudi") { dismiss() }.foregroundColor(LC.ink) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Aggiungi pagina") { model.addPageAtEnd(); gen += 1 }.foregroundColor(LC.accent)
                }
            }
        }
        .task(id: "\(gen)-\(pages.count)") { await render() }
    }

    private func cell(_ i: Int, _ p: Page, current: Bool, count: Int) -> some View {
        let inv = model.canvas.inverted(p)
        let paper = inv ? Renderer.invertColor(p.paper) : p.paper
        let h = min(104 * p.h / p.w, 220)
        let img = thumbs[ObjectIdentifier(p)].flatMap { $0.0 == p.version ? $0.1 : nil }
        return Menu {
            Section("Pagina \(i + 1)") {
                Button { dismiss(); model.canvas.scrollToPage(i) } label: { Label { Text("Vai alla pagina") } icon: { menuIcon("arrow_right") } }
                Button { model.insertPage(after: i); gen += 1 } label: { Label { Text("Inserisci pagina dopo") } icon: { menuIcon("plus") } }
                Button { model.canvas.duplicatePage(i); gen += 1 } label: { Label { Text("Duplica") } icon: { menuIcon("duplicate") } }
                if i > 0 {
                    Button { model.canvas.movePage(i, i - 1); gen += 1 } label: { Label { Text("Sposta prima") } icon: { menuIcon("chevron_left") } }
                }
                if i < count - 1 {
                    Button { model.canvas.movePage(i, i + 1); gen += 1 } label: { Label { Text("Sposta dopo") } icon: { menuIcon("chevron_right") } }
                }
            }
            Button { model.canvas.clearPage(i); gen += 1 } label: { Label { Text("Svuota pagina") } icon: { menuIcon("eraser") } }
            if count > 1 {
                Button(role: .destructive) {
                    dismiss()
                    later {
                        model.confirm("Eliminare la pagina \(i + 1)?", "Puoi annullare con il pulsante Annulla.", "Elimina") {
                            model.canvas.deletePage(i)
                        }
                    }
                } label: { Label { Text("Elimina pagina") } icon: { menuIcon("trash") } }
            }
        } label: {
            VStack(spacing: 4) {
                ZStack {
                    RoundedRectangle(cornerRadius: 4).fill(Color(argb: paper))
                    if let img { Image(uiImage: img).resizable().scaledToFit().padding(2) }
                }
                .frame(width: 104, height: h)
                .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(current ? LC.accent : LC.line, lineWidth: current ? 2.5 : 1))
                Text("\(i + 1)").font(.t(12)).foregroundColor(current ? LC.accent : LC.muted)
            }
            .padding(8)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Pagina \(i + 1)")
    }

    /// Miniature disegnate a poco a poco, senza bloccare il pannello.
    private func render() async {
        for p in model.pages {
            if Task.isCancelled { return }
            let id = ObjectIdentifier(p)
            if let t = thumbs[id], t.0 == p.version { continue }
            await Task.yield()
            let inv = model.canvas.inverted(p)
            let img: UIImage?
            if model.isWhiteboard {
                img = CanvasView.pageImage(p, note: model.note, pixelWidth: 208, background: model.background?.closure,
                                           region: CanvasView.contentRect(of: p), inverted: inv)
            } else {
                img = CanvasView.pageImage(p, note: model.note, pixelWidth: 208, background: model.background?.closure, inverted: inv)
            }
            if let img { thumbs[id] = (p.version, img) }
        }
    }
}

// MARK: - Nota affiancata

struct SideNotePicker: View {
    let current: String
    let pick: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var notes: [Note] = []

    var body: some View {
        NavigationStack {
            List {
                if notes.isEmpty {
                    Text("Non ci sono altre note").font(.t(14)).foregroundColor(LC.muted)
                }
                ForEach(notes, id: \.id) { n in
                    Button {
                        dismiss()
                        pick(n.id)
                    } label: {
                        HStack(spacing: 12) {
                            IconView(n.whiteboard ? "board" : "sheet_lines", size: 20, color: LC.muted)
                            Text(n.title).font(.t(16)).foregroundColor(LC.ink).lineLimit(1)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .navigationTitle("Apri accanto")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() }.foregroundColor(LC.ink) } }
        }
        .onAppear {
            Store.shared.waitForPendingWrites()
            notes = Store.shared.listNotes().filter { $0.id != current }
        }
    }
}

// MARK: - Tavolozza rapida della Pencil

/// Tavolozza radiale vicino alla punta (squeeze della Pencil Pro o doppio tocco): strumenti in alto, colori recenti
/// in basso, spessori al centro. Un tocco sceglie e chiude; toccando fuori si chiude.
struct QuickPalette: View {
    @ObservedObject var model: EditorModel
    let point: CGPoint
    let bounds: CGSize
    @State private var shown = false
    @Namespace private var glassNS

    private let radius: CGFloat = 118
    private let ring: CGFloat = 86

    var body: some View {
        let c = model.canvas
        let cx = max(radius + 8, min(bounds.width - radius - 8, point.x))
        let cy = max(radius + 8, min(bounds.height - radius - 8, point.y))
        let tools: [(String, String, CanvasView.Tool)] = [("pen", "Penna", .pen), ("highlighter", "Evidenziatore", .highlighter),
                                                         ("eraser", "Gomma", .eraser), ("lasso", "Lazo", .lasso),
                                                         ("text", "Testo", .text), ("laser", "Puntatore laser", .laser)]
        let colors = Array(model.recentColors.prefix(6))
        ZStack {
            Color.black.opacity(0.001)
                .contentShape(Rectangle())
                .onTapGesture { close() }
            ZStack {
                Color.clear
                    .frame(width: 2 * radius, height: 2 * radius)
                    .trattoGlass(.circle, interactive: true, lift: .high)
                    .trattoGlassID("palette", in: glassNS)
                ForEach(0..<tools.count, id: \.self) { i in
                    let a = (-165 + Double(i) * 30) * .pi / 180
                    EIcon(icon: tools[i].0, label: tools[i].1, active: c.tool == tools[i].2,
                          badge: tools[i].2 == .pen ? model.uiInk(c.penColor) : tools[i].2 == .highlighter ? model.uiInk(c.hlColor) : nil) {
                        model.selectTool(tools[i].2)
                        close()
                    }
                    .offset(x: ring * cos(a), y: ring * sin(a))
                }
                ForEach(0..<colors.count, id: \.self) { i in
                    let a = (165 - Double(i) * 30) * .pi / 180
                    SwatchDot(color: c.shownColor(colors[i]), selected: colors[i] == model.currentColor)
                        .onTapGesture {
                            if c.tool != .pen && c.tool != .highlighter && c.tool != .text { model.selectTool(.pen) }
                            model.setCurrentColor(colors[i])
                            close()
                        }
                        .offset(x: ring * cos(a), y: ring * sin(a))
                        .accessibilityLabel("Colore recente \(i + 1)")
                }
                widthRow
            }
            .scaleEffect(shown ? 1 : 0.6)
            .opacity(shown ? 1 : 0)
            .position(x: cx, y: cy)
        }
        .onAppear { withAnimation(.easeOut(duration: 0.16)) { shown = true } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tavolozza rapida")
    }

    @ViewBuilder private var widthRow: some View {
        let c = model.canvas
        switch c.tool {
        case .pen, .highlighter:
            let ws = c.tool == .pen ? model.penWidths : model.hlWidths
            let cur = c.tool == .pen ? c.penWidth : c.hlWidth
            HStack(spacing: 4) {
                ForEach(0..<ws.count, id: \.self) { i in
                    WidthDotView(index: i, selected: ws[i] == cur)
                        .onTapGesture { model.setWidth(ws[i]); close() }
                        .accessibilityLabel("Spessore \(i + 1)")
                }
            }
        case .eraser:
            let sel = model.eraserSizeIndex
            HStack(spacing: 0) {
                ForEach([1, 2, 3], id: \.self) { i in
                    WidthDotView(index: i, selected: i == sel, ring: true)
                        .onTapGesture { c.eraserSize = EditorModel.eraserSizes[i]; model.bump(); close() }
                }
            }
        default:
            IconView(c.tool == .lasso ? "lasso" : c.tool == .text ? "text" : "laser", size: 24, color: LC.muted)
        }
    }

    private func close() {
        withAnimation(.easeIn(duration: 0.12)) { shown = false }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 120_000_000)
            model.palette = nil
        }
    }
}
