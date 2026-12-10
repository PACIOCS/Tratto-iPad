import CoreImage
import SwiftUI
import UIKit

/// Area principale della libreria: intestazione (titolo, ricerca, selezione, ordinamento, nuova nota),
/// barra della selezione multipla e griglia delle note.
struct NotesPane: View {
    @ObservedObject var model: LibraryModel
    /// iPhone o finestra stretta.
    var narrow: Bool

    var body: some View {
        GeometryReader { geo in
            let singleRow = !narrow && geo.size.width >= 760
            let shown = model.shown
            let ids = shown.map { $0.note.id }
            VStack(spacing: 0) {
                header(singleRow: singleRow, ids: ids)
                ZStack {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: narrow ? 156 : 200), spacing: narrow ? 16 : 20)],
                                  spacing: narrow ? 16 : 20) {
                            ForEach(shown, id: \.note.id) { item in
                                NoteCard(model: model, note: item.note, snippet: item.snippet)
                            }
                        }
                        .padding(.horizontal, narrow ? 16 : 32)
                        .padding(.top, 16).padding(.bottom, 32)
                    }
                    .scrollDismissesKeyboard(.immediately)
                    if let e = model.emptyText(shownEmpty: shown.isEmpty) {
                        Text(e).font(.t(16)).foregroundColor(LC.muted).multilineTextAlignment(.center).padding(32)
                    }
                }
            }
        }
        .background(LC.bg)
    }

    // MARK: intestazione

    @ViewBuilder
    private func header(singleRow: Bool, ids: [String]) -> some View {
        VStack(spacing: 0) {
            if model.selecting {
                SelectionBar(model: model, narrow: narrow, ids: ids).frame(height: 48)
                    .padding(.horizontal, 4)
                    .trattoGlass(.capsule, interactive: true)
            } else {
                HStack(spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(model.sectionName(model.section))
                            .font(.tMedium(narrow ? 20 : 24)).foregroundColor(LC.ink).lineLimit(1)
                        if !narrow && model.loadedOnce {
                            let c = model.countIn(model.section)
                            Text(c == 1 ? "1 nota" : "\(c) note").font(.t(14)).foregroundColor(LC.muted)
                        }
                    }
                    Spacer(minLength: 8)
                    if singleRow { SearchField(text: $model.query).frame(width: 280).padding(.leading, 16) }
                    if narrow {
                        IconButtonView(icon: "check", label: "Seleziona") { model.enterSelection() }.padding(.leading, 4)
                    } else {
                        Button { model.enterSelection() } label: { OutlineLabel(text: "Seleziona") }
                            .buttonStyle(PressStyle(radius: 10)).padding(.leading, 8)
                    }
                    IconButtonView(icon: "sort", label: "Ordina") { model.cycleSort() }
                        .padding(.leading, narrow ? 4 : 8)
                    NewNoteButton(model: model).padding(.leading, 8)
                }
                .frame(height: 48)
            }
            if !singleRow {
                SearchField(text: $model.query).padding(.top, 12)
            }
        }
        .padding(.horizontal, narrow ? 16 : 32)
        .padding(.top, narrow ? 8 : 24)
        .padding(.bottom, 8)
    }
}

/// Campo di ricerca con bordo (sui titoli; la ricerca nella scrittura passa da LibraryHooks.contentMatch).
struct SearchField: View {
    @Binding var text: String
    var body: some View {
        HStack(spacing: 8) {
            IconView("search", size: 18, color: LC.muted)
            TextField("", text: $text, prompt: Text("Cerca nelle note").foregroundColor(LC.muted))
                .font(.t(14)).foregroundColor(LC.ink)
                .submitLabel(.search)
                .autocorrectionDisabled()
            if !text.isEmpty {
                Button { text = "" } label: { IconView("close", size: 14, color: LC.muted) }
                    .accessibilityLabel("Cancella la ricerca")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 40)
        .trattoGlass(.capsule, interactive: true, lift: .none)
    }
}

/// Pulsante principale «Nuova nota» con un chevron accanto che apre le altre opzioni di creazione.
struct NewNoteButton: View {
    @ObservedObject var model: LibraryModel

    var body: some View {
        HStack(spacing: 1) {
            Button { model.newNoteTapped() } label: {
                HStack(spacing: 8) {
                    IconView("plus", size: 18, color: LC.onAccent)
                    Text("Nuova nota").font(.tMedium(14)).foregroundColor(LC.onAccent).lineLimit(1).fixedSize()
                }
                .padding(.leading, 12).padding(.trailing, 16)
                .frame(height: 40)
                .background(UnevenCorners(tl: 10, tr: 0, br: 0, bl: 10).fill(LC.accent))
            }
            .buttonStyle(PressStyle(radius: 10))
            Menu {
                MenuItem("Nuova nota", "pen") { model.sheet = .newNote }
                MenuItem("Nuova lavagna infinita", "board") { model.sheet = .newWhiteboard }
                Divider()
                MenuItem("Importa PDF", "pdf") { model.importKind = .pdf }
                if LibraryHooks.scanView != nil {
                    MenuItem("Scansiona documento", "scan") { model.sheet = .scan }
                }
            } label: {
                IconView("chevron_down", size: 18, color: LC.onAccent)
                    .frame(width: 36, height: 40)
                    .background(UnevenCorners(tl: 0, tr: 10, br: 10, bl: 0).fill(LC.accent))
            }
            .accessibilityLabel("Altre opzioni di creazione")
        }
    }
}

/// Rettangolo con raggi diversi per angolo (UnevenRoundedRectangle è solo da iOS 17).
struct UnevenCorners: Shape {
    var tl: CGFloat, tr: CGFloat, br: CGFloat, bl: CGFloat
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + tl, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - tr, y: r.minY))
        if tr > 0 { p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.minY + tr), radius: tr) }
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - br))
        if br > 0 { p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.maxX - br, y: r.maxY), radius: br) }
        p.addLine(to: CGPoint(x: r.minX + bl, y: r.maxY))
        if bl > 0 { p.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.maxY - bl), radius: bl) }
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + tl))
        if tl > 0 { p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.minX + tl, y: r.minY), radius: tl) }
        p.closeSubpath()
        return p
    }
}

/// Barra contestuale della selezione: sostituisce la prima riga dell'intestazione.
/// Se i pulsanti con il testo non ci stanno, passa alle sole icone.
struct SelectionBar: View {
    @ObservedObject var model: LibraryModel
    var narrow: Bool
    var ids: [String]

    var body: some View {
        HStack(spacing: 0) {
            IconButtonView(icon: "close", label: "Annulla") { model.exitSelection() }
            Text(model.selectionTitle)
                .font(.tMedium(narrow ? 16 : 20))
                .foregroundColor(model.selected.isEmpty ? LC.muted : LC.ink)
                .lineLimit(1)
                .padding(.leading, 8)
                .layoutPriority(1)
            Spacer(minLength: 8)
            if narrow {
                actions(iconsOnly: true)
            } else {
                ViewThatFits(in: .horizontal) {
                    actions(iconsOnly: false)
                    actions(iconsOnly: true)
                }
            }
        }
    }

    @ViewBuilder
    private func actions(iconsOnly: Bool) -> some View {
        let all = model.allShownSelected(ids)
        HStack(spacing: iconsOnly ? 4 : 8) {
            action(all ? "Deseleziona tutte" : "Seleziona tutte", "check", LC.ink, iconsOnly) { model.toggleSelectAll(ids) }
            action("Sposta nella cartella…", "folder", LC.ink, iconsOnly) { model.withSelection { model.sheet = .moveNotes($0) } }
            action("Duplica", "duplicate", LC.ink, iconsOnly) { model.withSelection { model.duplicate($0) } }
            action("Esporta PDF", "share", LC.ink, iconsOnly) { model.withSelection { model.exportPDF($0) } }
            action("Elimina", "trash", LC.danger, iconsOnly) { model.withSelection { model.alert = .deleteNotes($0) } }
            if !iconsOnly {
                Button { model.exitSelection() } label: { OutlineLabel(text: "Annulla") }.buttonStyle(PressStyle(radius: 10))
            }
        }
    }

    @ViewBuilder
    private func action(_ label: String, _ icon: String, _ color: Color, _ iconsOnly: Bool, _ run: @escaping () -> Void) -> some View {
        if iconsOnly {
            IconButtonView(icon: icon, color: color, label: label, action: run)
        } else {
            Button(action: run) { OutlineLabel(text: label, icon: icon, color: color) }.buttonStyle(PressStyle(radius: 10))
        }
    }
}

// MARK: - Scheda della nota

struct NoteCard: View {
    @ObservedObject var model: LibraryModel
    let note: Note
    let snippet: String?

    var body: some View {
        let sel = model.selecting && model.selected.contains(note.id)
        VStack(spacing: 0) {
            NoteThumb(note: note, stamp: model.thumbStamps[note.id] ?? 0,
                      margin: model.folderColor(of: note.subject),
                      selectMode: model.selecting, checked: sel)
            Hairline()
            VStack(alignment: .leading, spacing: 0) {
                Text(note.title).font(.tMedium(14)).foregroundColor(LC.ink).lineLimit(1)
                // trovata nel contenuto: l'estratto prende il posto della data
                Text(snippet ?? LibraryModel.cardDate.string(from: Date(timeIntervalSince1970: Double(note.modified) / 1000)))
                    .font(.t(12)).foregroundColor(LC.muted).lineLimit(1).padding(.top, 4)
                HStack(spacing: 0) {
                    Text(note.whiteboard ? "Lavagna" : (max(1, note.pageCount) == 1 ? "1 pagina" : "\(max(1, note.pageCount)) pagine"))
                        .font(.t(12)).foregroundColor(LC.muted).lineLimit(1)
                    Spacer(minLength: 0)
                    if !note.recordings.isEmpty {
                        IconView("mic", size: 18, color: LC.muted).padding(.leading, 8).accessibilityLabel("Con registrazioni")
                    }
                    if note.hasPdf {
                        Text("PDF").font(.tMono(12)).foregroundColor(LC.muted).padding(.leading, 8)
                    }
                    if !model.selecting {
                        Menu { NoteMenu(model: model, note: note) } label: {
                            IconView("more", size: 20, color: LC.muted).frame(width: 32, height: 32).contentShape(Rectangle())
                        }
                        .padding(.leading, 4).padding(.trailing, -8)
                        .accessibilityLabel("Altre azioni")
                    }
                }
                .frame(height: 24)
                .padding(.top, 4)
            }
            .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 12)
        }
        .background(LC.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(sel ? LC.accent : LC.line, lineWidth: sel ? 2 : 1))
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onTapGesture {
            if model.selecting { model.toggleSelected(note) } else { model.open(note.id) }
        }
        .onDrag {
            model.dragging = .notes(model.notesForDrag(note))
            return NSItemProvider(object: note.title as NSString)
        }
        .modifier(NoteContextMenu(model: model, note: note, enabled: !model.selecting))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(model.selecting ? note.title + (sel ? ", selezionata" : ", non selezionata") : note.title)
        .accessibilityAddTraits(.isButton)
    }
}

/// Menu contestuale (pressione lunga) solo fuori dalla selezione multipla.
private struct NoteContextMenu: ViewModifier {
    @ObservedObject var model: LibraryModel
    let note: Note
    let enabled: Bool
    func body(content: Content) -> some View {
        if enabled { content.contextMenu { NoteMenu(model: model, note: note) } } else { content }
    }
}

/// Menu della nota.
struct NoteMenu: View {
    @ObservedObject var model: LibraryModel
    let note: Note

    var body: some View {
        Section(note.title.isEmpty ? "Nota" : note.title) {
            MenuItem("Rinomina", "text") { model.promptText = note.title; model.alert = .renameNote(note) }
            MenuItem("Sposta nella cartella…", "folder") { model.sheet = .moveNotes([note]) }
            MenuItem("Duplica", "duplicate") { model.duplicate([note]) }
            MenuItem("Esporta PDF", "pdf") { model.exportPDF([note]) }
            MenuItem("Condividi come file .tratto", "share") { model.shareTratto(note) }
            MenuItem("Seleziona", "check") { model.enterSelection(note.id) }
        }
        Divider()
        MenuItem("Elimina", "trash", danger: true) { model.alert = .deleteNotes([note]) }
    }
}

// MARK: - Miniatura

/// Area della miniatura: mostra thumb.png oppure un segnaposto con carta e modello.
struct NoteThumb: View {
    static let aspect: CGFloat = 1.30
    let note: Note
    let stamp: Double
    /// Colore della cartella: la riga di margine di un quaderno.
    let margin: ARGB?
    let selectMode: Bool
    let checked: Bool

    @Environment(\.colorScheme) private var scheme
    @State private var image: UIImage?
    @State private var loadedKey = ""

    private var invert: Bool { scheme == .dark && Settings.darkPages && !PaperColor.isDark(note.paper) }
    private var key: String { stamp == 0 ? "" : "\(note.id)@\(stamp)\(invert ? "@inv" : "")" }

    var body: some View {
        Color.clear
            .aspectRatio(1 / NoteThumb.aspect, contentMode: .fit)
            .overlay(GeometryReader { g in content(g.size) })
            .clipped()
            .overlay(alignment: .leading) {
                if let margin { Rectangle().fill(Color(argb: margin)).frame(width: 2).padding(.leading, 12) }
            }
            .overlay(alignment: .topTrailing) {
                if selectMode {
                    ZStack {
                        if checked {
                            Circle().fill(LC.accent)
                            IconView("check", size: 16, color: LC.onAccent)
                        } else {
                            Circle().fill(LC.surface.opacity(0.88))
                            Circle().strokeBorder(LC.muted, lineWidth: 1.5)
                        }
                    }
                    .frame(width: 24, height: 24)
                    .padding(12)
                }
            }
            .task(id: key) { await load() }
    }

    @ViewBuilder
    private func content(_ size: CGSize) -> some View {
        ZStack(alignment: .top) {
            LC.workspace
            if let image, loadedKey == key, !key.isEmpty {
                let bh = image.size.height * size.width / max(1, image.size.width)
                Image(uiImage: image).resizable()
                    .frame(width: size.width, height: bh)
                    .offset(y: bh >= size.height ? 0 : (size.height - bh) / 2)
            } else {
                Placeholder(note: note).modifier(InvertIf(on: invert))
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private func load() async {
        let k = key
        guard !k.isEmpty else { image = nil; loadedKey = ""; return }
        if let c = ThumbCache.shared.get(k) { image = c; loadedKey = k; return }
        let url = note.file("thumb.png"), inv = invert
        let img = await Task.detached(priority: .utility) { () -> UIImage? in
            guard let i = UIImage(contentsOfFile: url.path) else { return nil }
            let prepared = i.preparingForDisplay() ?? i
            return inv ? ThumbCache.darkPage(prepared) : prepared
        }.value
        if let img { ThumbCache.shared.put(k, img) }
        if k == key { image = img; loadedKey = k }
    }
}

/// Inversione «pagine scure» per il segnaposto disegnato (l'immagine è già invertita in cache).
private struct InvertIf: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.colorInvert().hueRotation(.degrees(180)) } else { content }
    }
}

/// Segnaposto: la carta con il suo modello (disegnato dalla cartella Paper se collegata).
private struct Placeholder: View {
    let note: Note

    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            if note.whiteboard {
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(argb: note.paper)))
                let s = w / 1000
                ctx.withCGContext { cg in
                    cg.scaleBy(x: s, y: s)
                    drawTemplate(cg, CGSize(width: 1000, height: size.height / s))
                }
            } else {
                let si = note.sizeIndex >= 0 && note.sizeIndex < Page.sizes.count ? note.sizeIndex : 0
                let ps = Page.sizes[si]
                let s = w / ps.width
                let bh = ps.height * s
                let top = bh >= size.height ? 0 : (size.height - bh) / 2
                ctx.withCGContext { cg in
                    cg.translateBy(x: 0, y: top)
                    cg.scaleBy(x: s, y: s)
                    cg.setFillColor(CGColor.argb(note.paper))
                    cg.fill(CGRect(origin: .zero, size: ps))
                    if !note.hasPdf { drawTemplate(cg, ps) }
                }
            }
        }
    }

    private func drawTemplate(_ cg: CGContext, _ size: CGSize) {
        if let draw = LibraryHooks.drawTemplate {
            draw(cg, note.template, size, note.paper)
            return
        }
        // ripiego finché i modelli non sono collegati: righe leggere ogni 8 mm
        guard note.template != TemplateID.blank else { return }
        let lineColor: ARGB = PaperColor.isDark(note.paper) ? 0x40FFFFFF : 0x33000000
        cg.setStrokeColor(CGColor.argb(lineColor))
        cg.setLineWidth(1.2)
        var y: CGFloat = Page.mm * 24
        while y < size.height {
            cg.move(to: CGPoint(x: 0, y: y)); cg.addLine(to: CGPoint(x: size.width, y: y))
            y += Page.mm * 8
        }
        cg.strokePath()
    }
}

/// Cache delle miniature (equivalente della LruCache di Android).
final class ThumbCache {
    static let shared = ThumbCache()
    private let cache = NSCache<NSString, UIImage>()
    init() { cache.totalCostLimit = 96 * 1024 * 1024 }

    func get(_ k: String) -> UIImage? { cache.object(forKey: k as NSString) }
    func put(_ k: String, _ i: UIImage) {
        let cost = Int(i.size.width * i.size.height * i.scale * i.scale * 4)
        cache.setObject(i, forKey: k as NSString, cost: cost)
    }

    /// Filtro della modalità scura delle pagine (CanvasView.invertFilter di Android):
    /// negativo, poi rotazione di tinta per mantenere i colori, poi contrasto ammorbidito.
    static let ciContext = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])

    static func darkPage(_ img: UIImage) -> UIImage {
        guard let cg = img.cgImage else { return img }
        let inv: [[CGFloat]] = [[-1, 0, 0, 0, 255], [0, -1, 0, 0, 255], [0, 0, -1, 0, 255], [0, 0, 0, 1, 0]]
        let hue: [[CGFloat]] = [[-0.574, 1.43, 0.144, 0, 0], [0.426, 0.43, 0.144, 0, 0], [0.426, 1.43, -0.856, 0, 0], [0, 0, 0, 1, 0]]
        let soft: [[CGFloat]] = [[0.86, 0, 0, 0, 30], [0, 0.86, 0, 0, 30], [0, 0, 0.86, 0, 32], [0, 0, 0, 1, 0]]
        let m = concat(concat(inv, hue), soft)
        let input = CIImage(cgImage: cg)
        guard let f = CIFilter(name: "CIColorMatrix") else { return img }
        f.setValue(input, forKey: kCIInputImageKey)
        f.setValue(CIVector(x: m[0][0], y: m[0][1], z: m[0][2], w: m[0][3]), forKey: "inputRVector")
        f.setValue(CIVector(x: m[1][0], y: m[1][1], z: m[1][2], w: m[1][3]), forKey: "inputGVector")
        f.setValue(CIVector(x: m[2][0], y: m[2][1], z: m[2][2], w: m[2][3]), forKey: "inputBVector")
        f.setValue(CIVector(x: m[3][0], y: m[3][1], z: m[3][2], w: m[3][3]), forKey: "inputAVector")
        f.setValue(CIVector(x: m[0][4] / 255, y: m[1][4] / 255, z: m[2][4] / 255, w: m[3][4] / 255), forKey: "inputBiasVector")
        // stesso contesto della tela: niente conversione in spazio lineare, altrimenti il nero diventa grigio
        guard let out = f.outputImage, let res = ThumbCache.ciContext.createCGImage(out, from: input.extent) else { return img }
        return UIImage(cgImage: res, scale: img.scale, orientation: img.imageOrientation)
    }

    /// Matrice che applica prima `a` e poi `b` (ColorMatrix.postConcat).
    private static func concat(_ a: [[CGFloat]], _ b: [[CGFloat]]) -> [[CGFloat]] {
        var c = Array(repeating: Array(repeating: CGFloat(0), count: 5), count: 4)
        for i in 0..<4 {
            for j in 0..<5 {
                var v: CGFloat = 0
                for k in 0..<4 { v += b[i][k] * a[k][j] }
                c[i][j] = v + (j == 4 ? b[i][4] : 0)
            }
        }
        return c
    }
}
