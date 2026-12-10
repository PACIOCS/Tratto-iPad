import CoreGraphics
import CoreText
import UIKit

/// Modelli di carta: righe, quadretti, quaderni di scuola, lavagna, organizzazione, studio, musica ecc.
/// Porting 1:1 di Templates.java. Tutto è disegnato in unità pagina (larghezza 1000 = 210 mm, vedi `Page.mm`).
/// Gli id (TemplateID) sono salvati nelle note: non vanno mai rinumerati, solo aggiunti in coda.
enum Templates {
    private typealias T = TemplateID

    /// Tutti i modelli, nell'ordine in cui mostrarli in un elenco piatto.
    static let order: [Int32] = [T.blank, T.lines, T.narrow, T.wide, T.margin, T.grid4, T.grid5, T.grid10, T.dots,
                                 T.dotsBig, T.milli, T.iso, T.cornell, T.school1, T.school2, T.school3, T.music,
                                 T.calligraphy, T.todo, T.planner, T.lines7, T.college, T.twoCol, T.letter, T.fairCopy,
                                 T.grid2, T.grid7, T.math, T.engineer, T.boardGrid, T.dots3, T.isoDots, T.hex, T.polar,
                                 T.axes, T.schoolColor, T.timetable, T.flashcard, T.mindmap, T.checklist, T.shopping,
                                 T.day, T.weekV, T.month, T.habit, T.budget, T.meeting, T.diary, T.bullet, T.musicClef,
                                 T.tab, T.staffTab, T.storyboard, T.comic, T.comicStrip, T.sketch]

    static func name(_ t: Int32) -> String {
        switch t {
        case T.blank: return "Bianca"
        case T.lines: return "Righe"
        case T.narrow: return "Righe strette"
        case T.wide: return "Righe larghe"
        case T.margin: return "Righe con margine"
        case T.grid4: return "Quadretti 4 mm"
        case T.grid5: return "Quadretti 5 mm"
        case T.grid10: return "Quadretti 1 cm"
        case T.dots: return "Puntini"
        case T.dotsBig: return "Puntini larghi"
        case T.milli: return "Millimetrata"
        case T.iso: return "Isometrica"
        case T.cornell: return "Cornell"
        case T.school1: return "Quaderno di 1ª"
        case T.school2: return "Quaderno di 2ª"
        case T.school3: return "Quaderno di 3ª-5ª"
        case T.music: return "Pentagramma"
        case T.calligraphy: return "Calligrafia"
        case T.todo: return "Lista cose da fare"
        case T.planner: return "Planner settimanale"
        case T.lines7: return "Righe 7 mm"
        case T.college: return "Righe universitarie"
        case T.grid2: return "Quadretti 2 mm"
        case T.grid7: return "Quadretti 7 mm"
        case T.math: return "Quadretti con margine"
        case T.dots3: return "Puntini 3 mm"
        case T.engineer: return "Carta ingegneristica"
        case T.hex: return "Esagonale"
        case T.polar: return "Polare"
        case T.axes: return "Assi cartesiani"
        case T.twoCol: return "Doppia colonna"
        case T.musicClef: return "Pentagramma con chiave"
        case T.tab: return "Tablatura chitarra"
        case T.letter: return "Carta da lettera"
        case T.diary: return "Diario"
        case T.meeting: return "Verbale riunione"
        case T.day: return "Planner giornaliero"
        case T.weekV: return "Settimana in colonne"
        case T.month: return "Calendario mensile"
        case T.habit: return "Habit tracker"
        case T.budget: return "Tabella spese"
        case T.shopping: return "Lista della spesa"
        case T.checklist: return "Checklist"
        case T.storyboard: return "Storyboard"
        case T.comic: return "Fumetto"
        case T.flashcard: return "Flashcard"
        case T.bullet: return "Bullet journal"
        case T.timetable: return "Orario scolastico"
        case T.mindmap: return "Mappa concettuale"
        case T.schoolColor: return "Righe colorate (1ª)"
        case T.fairCopy: return "Bella copia"
        case T.boardGrid: return "Griglia leggera"
        case T.isoDots: return "Puntini isometrici"
        case T.staffTab: return "Pentagramma e tablatura"
        case T.comicStrip: return "Strisce a fumetti"
        case T.sketch: return "Schizzo con didascalia"
        default: return "?"
        }
    }

    // MARK: - Colori della carta

    // Colori carta: si aggiungono SOLO in coda, l'ordine esistente non cambia.
    static let paperBoardGreen: ARGB = 0xFF2E4A3B, paperBoardBlack: ARGB = 0xFF25282C,
               paperBoardBordeaux: ARGB = 0xFF3B2B2B, paperBoardBlue: ARGB = 0xFF1F3A55, paperSlate: ARGB = 0xFF3B4146

    static let papers: [ARGB] = [0xFFFFFFFF, 0xFFFBF7EC, 0xFFFFF6C7, 0xFFEAF3FB, 0xFFFCEEF0, 0xFFEAF6EE,
                                 0xFFEFEFEF, 0xFFE3D3B5, paperBoardGreen, paperBoardBlack, 0xFF1C2333, paperBoardBordeaux,
                                 paperBoardBlue, paperSlate]
    static let paperNames = ["Bianca", "Avorio", "Gialla", "Azzurra", "Rosa", "Menta",
                             "Grigia", "Kraft", "Lavagna verde", "Lavagna nera", "Notte", "Lavagna bordeaux",
                             "Lavagna blu", "Ardesia"]

    /// Colore del legno della cornice delle lavagne (usato anche nei pallini del selettore).
    static let frameWood: ARGB = 0xFF7A5131

    static func isDark(_ c: ARGB) -> Bool { PaperColor.isDark(c) }

    /// Vero per i colori "lavagna" (con cornice di legno).
    static func isBoard(_ paper: ARGB) -> Bool {
        paper == paperBoardGreen || paper == paperBoardBlack || paper == paperBoardBordeaux
            || paper == paperBoardBlue || paper == paperSlate
    }

    // MARK: - Categorie e preset

    static let categories = ["Base", "Righe", "Quadretti e puntini", "Scuola", "Lavagna",
                             "Organizzazione", "Studio", "Musica", "Creatività"]
    /// Indice della categoria "Lavagna" (preset con carta lavagna).
    static let catBoard = 4

    private static let catIDs: [[Int32]] = [
        [T.blank, T.lines, T.margin, T.grid5, T.grid10, T.dots, T.cornell, T.todo],
        [T.lines, T.narrow, T.lines7, T.wide, T.margin, T.college, T.twoCol, T.letter, T.fairCopy, T.calligraphy],
        [T.grid2, T.grid4, T.grid5, T.grid7, T.grid10, T.math, T.milli, T.engineer, T.boardGrid, T.dots3, T.dots,
         T.dotsBig, T.iso, T.isoDots, T.hex, T.polar, T.axes],
        [T.school1, T.schoolColor, T.school2, T.school3, T.grid10, T.math, T.fairCopy, T.timetable],
        [], // Lavagna: vedi boardPresets
        [T.todo, T.checklist, T.shopping, T.day, T.planner, T.weekV, T.month, T.habit, T.budget, T.meeting,
         T.diary, T.bullet],
        [T.cornell, T.flashcard, T.mindmap, T.twoCol, T.college, T.axes, T.timetable],
        [T.music, T.musicClef, T.tab, T.staffTab],
        [T.blank, T.storyboard, T.comic, T.comicStrip, T.sketch, T.calligraphy, T.bullet, T.dotsBig, T.isoDots, T.hex],
    ]

    /// Un modello già pronto: modello + colore carta (nil = mantieni il colore scelto).
    struct Preset: Hashable {
        let name: String
        let template: Int32
        let paper: ARGB?
    }

    private static let boardPresets: [Preset] = [
        Preset(name: "Lavagna verde", template: T.blank, paper: paperBoardGreen),
        Preset(name: "Lavagna nera", template: T.blank, paper: paperBoardBlack),
        Preset(name: "Lavagna blu", template: T.blank, paper: paperBoardBlue),
        Preset(name: "Lavagna bordeaux", template: T.blank, paper: paperBoardBordeaux),
        Preset(name: "Ardesia", template: T.blank, paper: paperSlate),
        Preset(name: "Lavagna da insegnante", template: T.boardGrid, paper: paperBoardGreen),
        Preset(name: "Lavagna a quadretti", template: T.grid10, paper: paperBoardGreen),
        Preset(name: "Lavagna a righe", template: T.wide, paper: paperBoardBlack),
        Preset(name: "Lavagna con pentagramma", template: T.musicClef, paper: paperBoardGreen),
        Preset(name: "Lavagna con assi", template: T.axes, paper: paperBoardBlack),
        Preset(name: "Lavagna a puntini", template: T.dotsBig, paper: paperBoardBlue),
        Preset(name: "Lavagna di 1ª", template: T.school1, paper: paperBoardGreen),
        Preset(name: "Lavagna esagonale", template: T.hex, paper: paperSlate),
    ]

    /// Id dei modelli di una categoria (per "Lavagna" quelli dei preset, anche ripetuti).
    static func inCategory(_ categoryIndex: Int) -> [Int32] {
        guard categories.indices.contains(categoryIndex) else { return [] }
        if categoryIndex == catBoard { return boardPresets.map(\.template) }
        return catIDs[categoryIndex]
    }

    /// Preset di una categoria: per le categorie normali paper = nil (mantieni la carta scelta).
    static func presets(_ categoryIndex: Int) -> [Preset] {
        guard categories.indices.contains(categoryIndex) else { return [] }
        if categoryIndex == catBoard { return boardPresets }
        return catIDs[categoryIndex].map { Preset(name: name($0), template: $0, paper: nil) }
    }

    /// Categoria iniziale per un modello: le lavagne vanno in "Lavagna", poi la prima che lo contiene.
    static func categoryOf(_ template: Int32, paper: ARGB) -> Int {
        if isBoard(paper), boardPresets.contains(where: { $0.template == template }) { return catBoard }
        for i in categories.indices where i != catBoard {
            if catIDs[i].contains(template) { return i }
        }
        return 0
    }

    // MARK: - Righe per il testo da tastiera

    /// Righe su cui appoggiare il testo da tastiera: (prima riga, passo) in unità pagina, oppure nil.
    /// Vale per i fogli a righe e per quadretti e puntini. Sulla lavagna il motivo parte da 0.
    static func lineGrid(_ t: Int32, pageH: CGFloat, whiteboard: Bool) -> (top: CGFloat, step: CGFloat)? {
        let mm = Page.mm
        var lines: CGFloat = 0, grid: CGFloat = 0
        switch t {
        case T.lines, T.margin: lines = 8
        case T.narrow: lines = 6
        case T.wide: lines = 10
        case T.lines7: lines = 7
        case T.school3: lines = 9
        case T.college: return whiteboard ? nil : (28 * mm + 7.1 * mm, 7.1 * mm)
        case T.fairCopy: return whiteboard ? nil : (30 * mm, 8 * mm)
        case T.grid4: grid = 4
        case T.grid5, T.dots, T.milli, T.isoDots: grid = 5
        case T.grid7: grid = 7
        case T.grid10, T.dotsBig, T.boardGrid: grid = 10
        case T.grid2: grid = 6
        case T.dots3: grid = 6
        case T.engineer: grid = 4
        default: break
        }
        if lines > 0 { return (whiteboard ? 0 : 22 * mm, lines * mm) }
        if grid > 0 {
            let step = grid * mm
            let base = (t == T.grid2 ? 2 : t == T.dots3 ? 3 : grid) * mm
            let top = whiteboard ? 0 : pageH.truncatingRemainder(dividingBy: base) / 2
            return (top, step)
        }
        return nil
    }

    // MARK: - Zone per il testo

    /// Zona di un modello in cui scrivere (es. nel Cornell titolo, parole chiave, appunti, riassunto).
    /// Se step > 0 il testo si appoggia alle righe lineTop + k·step (k ≥ 1) dentro la zona.
    struct Zone {
        let name: String
        let rect: CGRect
        let lineTop: CGFloat
        let step: CGFloat

        init(_ name: String, _ l: CGFloat, _ t: CGFloat, _ r: CGFloat, _ b: CGFloat, _ lineTop: CGFloat, _ step: CGFloat) {
            self.name = name
            rect = CGRect(x: l, y: t, width: r - l, height: b - t)
            self.lineTop = lineTop
            self.step = step
        }
    }

    /// Zone di testo del modello per una pagina w×h; lista vuota se il modello non ne ha.
    static func zones(_ t: Int32, w: CGFloat, h: CGFloat) -> [Zone] {
        var z: [Zone] = []
        let mm = Page.mm
        switch t {
        case T.cornell:
            let head = 30 * mm, foot = h - 55 * mm, cue = 60 * mm
            z.append(Zone("Titolo", 0, 0, w, head, head - 10 * mm, 10 * mm))
            z.append(Zone("Parole chiave", 0, head, cue, foot, head, 8 * mm))
            z.append(Zone("Appunti", cue, head, w, foot, head, 8 * mm))
            z.append(Zone("Riassunto", 0, foot, w, h, foot + 8 * mm, 8 * mm))
        case T.twoCol:
            let m = 10 * mm, top = 24 * mm, g = 8 * mm, colW = (w - 2 * m - g) / 2
            z.append(Zone("Titolo", m + 14 * mm, 6 * mm, w * 0.62, 20 * mm, 16.8 * mm - 10 * mm, 10 * mm))
            z.append(Zone("Data", w * 0.66 + 11 * mm, 6 * mm, w - m, 20 * mm, 16.8 * mm - 10 * mm, 10 * mm))
            z.append(Zone("Colonna sinistra", m, top, m + colW, h - 10 * mm, top, 8 * mm))
            z.append(Zone("Colonna destra", w - m - colW, top, w - m, h - 10 * mm, top, 8 * mm))
        case T.sketch:
            let m = 12 * mm, step = 8 * mm, fb = h - m - 4 * step - 16 * mm
            z.append(Zone("Disegno", m, m, w - m, fb, 0, 0))
            z.append(Zone("Titolo", m + 14 * mm, fb, w * 0.66, fb + 12 * mm, fb + 10.8 * mm - 10 * mm, 10 * mm))
            z.append(Zone("Didascalia", m, fb + 12 * mm, w - m, h - m, fb + 12 * mm, step))
        case T.diary:
            let m = 10 * mm
            z.append(Zone("Data", m + 16 * mm, 10 * mm, m + 70 * mm, 21 * mm, 18.8 * mm - 10 * mm, 10 * mm))
            z.append(Zone("Pagina di diario", m, 38 * mm, w - m, h - 10 * mm, 38 * mm, 8 * mm))
        case T.letter:
            let m = 25 * mm
            z.append(Zone("Luogo e data", w - m - 62 * mm, 24 * mm, w - m, 35 * mm, 33 * mm - 9 * mm, 9 * mm))
            z.append(Zone("Testo", m, 41 * mm, w - m, h - 34 * mm, 41 * mm, 9 * mm))
            z.append(Zone("Firma", w - m - 62 * mm, h - 28 * mm, w - m, h - 14 * mm, h - 16 * mm - 9 * mm, 9 * mm))
        case T.flashcard:
            let m = 12 * mm, gap = 14 * mm, cardH = (h - 2 * m - gap) / 2
            for i in 0..<2 {
                let y = m + CGFloat(i) * (cardH + gap)
                let n = i == 0 ? " 1" : " 2"
                z.append(Zone("Domanda" + n, m + 4 * mm, y + 13 * mm, w / 2 - 4 * mm, y + cardH - 6 * mm, 0, 0))
                z.append(Zone("Risposta" + n, w / 2 + 4 * mm, y + 13 * mm, w - m - 4 * mm, y + cardH - 6 * mm, 0, 0))
            }
        default: break
        }
        return z
    }

    /// Zona che contiene il punto, oppure nil.
    static func zoneAt(_ t: Int32, w: CGFloat, h: CGFloat, point: CGPoint) -> Zone? {
        zones(t, w: w, h: h).first { $0.rect.contains(point) }
    }

    /// Vero se il modello è un motivo ripetibile all'infinito (adatto alla lavagna infinita).
    static func isTileable(_ t: Int32) -> Bool {
        switch t {
        case T.blank, T.lines, T.narrow, T.wide, T.lines7,
             T.grid2, T.grid4, T.grid5, T.grid7, T.grid10, T.milli, T.engineer, T.boardGrid,
             T.dots, T.dots3, T.dotsBig, T.iso, T.isoDots, T.hex:
            return true
        default:
            return false
        }
    }

    // MARK: - Disegno

    /// Moltiplicatore degli spessori, alzato durante l'esportazione perché le righe non spariscano nel PDF.
    static var strokeBoost: CGFloat = 1
    /// Passo minimo in unità pagina sulla lavagna infinita (alzato in esportazione, quando viene rimpicciolita).
    static var minStep: CGFloat = 0

    /// Disegna carta + modello di una pagina in unità pagina (la scala la applica chi chiama).
    /// - origin: angolo in alto a sinistra della pagina nel sistema del contesto.
    /// - whiteboard: lavagna infinita (nil = deducila dalla grandezza, ≥ `Note.whiteboardSize`): disegna solo il
    ///   motivo ripetibile nella parte visibile (rettangolo di clip), senza cornice né grana.
    /// - grain: grana leggera sulle carte scure (come Renderer.drawBackground su Android); le anteprime non la usano.
    /// Le pagine normali disegnano anche la cornice di legno delle lavagne.
    static func draw(_ ctx: CGContext, template: Int32, paper: ARGB, size: CGSize, origin: CGPoint = .zero,
                     whiteboard: Bool? = nil, grain: Bool = true) {
        let w = size.width, h = size.height
        guard w > 0, h > 0 else { return }
        ctx.saveGState()
        defer { ctx.restoreGState() }
        ctx.translateBy(x: origin.x, y: origin.y)
        let page = CGRect(x: 0, y: 0, width: w, height: h)
        let vis = ctx.boundingBoxOfClipPath.intersection(page)
        guard !vis.isNull, !vis.isEmpty else { return }
        ctx.setFillColor(CGColor.argb(paper))
        ctx.fill(vis)
        if whiteboard ?? (max(w, h) >= Note.whiteboardSize) {
            drawRegion(ctx, template: template, paper: paper, region: vis)
            return
        }
        if grain && isDark(paper) { drawGrain(ctx, rect: vis) }
        drawPattern(ctx, template: template, paper: paper, w: w, h: h)
        if isBoard(paper) { drawFrame(ctx, w: w, h: h, paper: paper) }
    }

    /// Solo il modello (righe, quadretti, intestazioni…), senza riempire la carta. Come Templates.draw su Android.
    static func drawPattern(_ ctx: CGContext, template: Int32, paper: ARGB, w: CGFloat, h: CGFloat) {
        let p = Pittore(ctx, paper: paper)
        p.draw(template, w, h)
        p.flush()
    }

    /// Cornice di legno (~5 mm) per le carte lavagna; non fa nulla per le altre carte. Da chiamare dopo il modello.
    static func drawFrame(_ ctx: CGContext, w: CGFloat, h: CGFloat, paper: ARGB) {
        guard isBoard(paper) else { return }
        let p = Pittore(ctx, paper: paper)
        p.frame(w, h)
        p.flush()
    }

    /// Disegna solo la parte del motivo infinito che interseca region (unità pagina, motivo ancorato in 0,0).
    /// Non riempie lo sfondo. Per modelli non ripetibili non disegna nulla.
    /// Da molto lontano i dettagli fini vengono omessi o diradati per restare veloce.
    static func drawRegion(_ ctx: CGContext, template: Int32, paper: ARGB, region: CGRect) {
        guard !region.isNull, !region.isEmpty, isTileable(template), template != T.blank else { return }
        let p = Pittore(ctx, paper: paper)
        p.region(template, region)
        p.flush()
    }

    /// Grana da lavagna sulle carte scure: rumore bianco molto leggero ripetuto (256 unità), come su Android.
    static func drawGrain(_ ctx: CGContext, rect: CGRect) {
        guard let img = grainImage else { return }
        ctx.saveGState()
        ctx.clip(to: rect)
        ctx.interpolationQuality = .none
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: 256, height: 256), byTiling: true)
        ctx.restoreGState()
    }

    /// noise(256, 21, 0, 40, 0.5) di Renderer.java, già moltiplicato per il colore 0x16FFFFFF.
    private static let grainImage: CGImage? = {
        let size = 256
        var rnd = JavaRandom(21)
        var px = [UInt8](repeating: 0, count: size * size * 4)
        for i in 0..<(size * size) {
            let a: Int32 = rnd.nextFloat() < 0.5 ? 0 : rnd.nextInt(41)
            let v = UInt8((Int(a) * 0x16 + 127) / 255)
            px[i * 4] = v; px[i * 4 + 1] = v; px[i * 4 + 2] = v; px[i * 4 + 3] = v
        }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(px) as CFData)
        else { return nil }
        return CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4,
                       space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }()
}

// MARK: - java.util.Random (stessa grana di Android)

private struct JavaRandom {
    private var seed: Int64
    private static let mask: Int64 = (1 << 48) - 1

    init(_ s: Int64) { seed = (s ^ 0x5DEECE66D) & JavaRandom.mask }

    mutating func next(_ bits: Int) -> Int32 {
        seed = (seed &* 0x5DEECE66D &+ 0xB) & JavaRandom.mask
        return Int32(truncatingIfNeeded: seed >> (48 - bits))
    }

    mutating func nextFloat() -> Float { Float(next(24)) / Float(1 << 24) }

    mutating func nextInt(_ bound: Int32) -> Int32 {
        var r = next(31)
        let m = bound - 1
        if bound & m == 0 { return Int32(truncatingIfNeeded: (Int64(bound) * Int64(r)) >> 31) }
        var u = r
        while true {
            r = u % bound
            if u &- r &+ m >= 0 { break }
            u = next(31)
        }
        return r
    }
}

// MARK: - Pittore: stato di disegno (la Paint "line" di Android) e tutti i modelli

/// Raccoglie i segmenti con lo stesso stile e li disegna in blocco (come drawLines su Android):
/// ogni cambio di colore/spessore/tratteggio o ogni altro disegno svuota prima i segmenti in attesa.
private final class Pittore {
    private typealias T = TemplateID
    enum Al { case left, center, right }

    let c: CGContext
    let mm = Page.mm
    let dark: Bool
    let cPaper: ARGB, cLine: ARGB, cStrong: ARGB, cFaint: ARGB, cRed: ARGB, cText: ARGB, cTitle: ARGB, cTint: ARGB

    var color: ARGB = 0 { willSet { flush() } }
    /// Spessore già moltiplicato per strokeBoost.
    var width: CGFloat = 1 { willSet { flush() } }
    var dash: [CGFloat] = [] { willSet { flush() } }
    /// Estremi e giunzioni arrotondati (altrimenti BUTT e MITER come Android).
    var round = false { willSet { flush() } }

    private var segs: [CGPoint] = []

    init(_ c: CGContext, paper: ARGB) {
        self.c = c
        dark = PaperColor.isDark(paper)
        cPaper = paper
        cLine = dark ? 0x5CFFFFFF : 0xFFB9C9DB
        cStrong = dark ? 0x8CFFFFFF : 0xFF8FA8C4
        cFaint = dark ? 0x26FFFFFF : 0x66B9C9DB
        cRed = dark ? 0xCCFF9A9A : 0xFFE58C8C
        cText = dark ? 0x99FFFFFF : 0xFF8592A3
        cTitle = dark ? 0xCCFFFFFF : 0xFF5E7089
        cTint = dark ? 0x12FFFFFF : 0x1F8FA8C4
        segs.reserveCapacity(1024)
    }

    // MARK: primitive

    func sw(_ v: CGFloat) -> CGFloat { v * Templates.strokeBoost }

    func pen(_ col: ARGB, _ w: CGFloat) {
        color = col; width = sw(w); dash = []; round = false
    }

    func dashed(_ col: ARGB, _ w: CGFloat, _ on: CGFloat, _ off: CGFloat) {
        pen(col, w)
        dash = [on, off]
    }

    private func applyStroke() {
        c.setStrokeColor(CGColor.argb(color))
        c.setLineWidth(width)
        c.setLineCap(round ? .round : .butt)
        c.setLineJoin(round ? .round : .miter)
        c.setLineDash(phase: 0, lengths: dash)
    }

    func flush() {
        if segs.count >= 2 {
            applyStroke()
            c.strokeLineSegments(between: segs)
        }
        segs.removeAll(keepingCapacity: true)
    }

    func ln(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat) {
        segs.append(CGPoint(x: x0, y: y0))
        segs.append(CGPoint(x: x1, y: y1))
        if segs.count > 40000 { flush() }
    }

    private func rr(_ l: CGFloat, _ t: CGFloat, _ r: CGFloat, _ b: CGFloat, _ rad: CGFloat) -> CGPath {
        let rc = CGRect(x: l, y: t, width: r - l, height: b - t).standardized
        let k = min(rad, rc.width / 2, rc.height / 2)
        return k > 0 ? CGPath(roundedRect: rc, cornerWidth: k, cornerHeight: k, transform: nil) : CGPath(rect: rc, transform: nil)
    }

    func strokePath(_ p: CGPath) {
        flush()
        applyStroke()
        c.addPath(p)
        c.strokePath()
    }

    /// Rettangolo (arrotondato se rad > 0) col tratto corrente.
    func rect(_ l: CGFloat, _ t: CGFloat, _ r: CGFloat, _ b: CGFloat, _ rad: CGFloat) {
        strokePath(rr(l, t, r, b, rad))
    }

    func circle(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) {
        strokePath(CGPath(ellipseIn: CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r), transform: nil))
    }

    func tint(_ l: CGFloat, _ t: CGFloat, _ r: CGFloat, _ b: CGFloat, _ col: ARGB, _ rad: CGFloat) {
        flush()
        c.setFillColor(CGColor.argb(col))
        c.addPath(rr(l, t, r, b, rad))
        c.fillPath()
    }

    func fillCircle(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, _ col: ARGB) {
        flush()
        c.setFillColor(CGColor.argb(col))
        c.fillEllipse(in: CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r))
    }

    /// Puntini pieni di diametro d. Se sullo schermo sono più piccoli di ~1,5 pixel diventano quadratini
    /// (indistinguibili e molto più veloci, utile sulla lavagna infinita vista da lontano).
    func points(_ pts: [CGPoint], _ col: ARGB, diameter d: CGFloat) {
        flush()
        guard !pts.isEmpty, d > 0 else { return }
        c.setFillColor(CGColor.argb(col))
        let m = c.userSpaceToDeviceSpaceTransform
        let px = d * sqrt(abs(m.a * m.d - m.b * m.c))
        if px < 1.5 {
            let s = d * 0.886, hs = s / 2
            var rects: [CGRect] = []
            rects.reserveCapacity(min(pts.count, 20000))
            for p in pts {
                rects.append(CGRect(x: p.x - hs, y: p.y - hs, width: s, height: s))
                if rects.count >= 20000 { c.fill(rects); rects.removeAll(keepingCapacity: true) }
            }
            if !rects.isEmpty { c.fill(rects) }
        } else {
            let r = d / 2
            var path = CGMutablePath(), n = 0
            for p in pts {
                path.addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: d, height: d))
                n += 1
                if n >= 8000 { c.addPath(path); c.fillPath(); path = CGMutablePath(); n = 0 }
            }
            if n > 0 { c.addPath(path); c.fillPath() }
        }
    }

    /// Testo in unità pagina (size in unità) con la linea di base in y. Restituisce la larghezza.
    @discardableResult
    func text(_ s: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ al: Al, _ weight: UIFont.Weight,
              _ col: ARGB) -> CGFloat {
        flush()
        let font = UIFont.systemFont(ofSize: size, weight: weight)
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor.argb(col),
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: attrs))
        let tw = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        let x0 = al == .center ? x - tw / 2 : al == .right ? x - tw : x
        c.saveGState()
        c.textMatrix = .identity
        c.translateBy(x: x0, y: y)
        c.scaleBy(x: 1, y: -1)
        c.textPosition = .zero
        CTLineDraw(line, c)
        c.restoreGState()
        return tw
    }

    func text(_ s: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ al: Al, _ medium: Bool, _ col: ARGB) {
        text(s, x, y, size, al, medium ? .medium : .regular, col)
    }

    // MARK: helper comuni

    @discardableResult
    func label(_ s: String, _ x: CGFloat, _ y: CGFloat) -> CGFloat {
        text(s, x, y, 3.2 * mm, .left, .regular, cText)
    }

    /// Etichetta seguita da una riga da compilare fino a x1.
    func field(_ s: String, _ x: CGFloat, _ y: CGFloat, _ x1: CGFloat) {
        let tw = label(s, x, y)
        pen(cLine, 1.0)
        ln(x + tw + 2 * mm, y + 0.8 * mm, x1, y + 0.8 * mm)
    }

    func title(_ s: String, _ x: CGFloat, _ y: CGFloat) {
        text(s, x, y, 5.5 * mm, .left, true, cTitle)
    }

    /// Intestazione di sezione con riga forte sotto; restituisce la y della riga.
    func section(_ s: String, _ x0: CGFloat, _ x1: CGFloat, _ y: CGFloat) -> CGFloat {
        text(s, x0, y, 3.6 * mm, .left, true, cTitle)
        pen(cStrong, 1.3)
        ln(x0, y + 2 * mm, x1, y + 2 * mm)
        return y + 2 * mm
    }

    /// Righe ogni step da y0 (esclusa) fino a y1.
    func rows(_ x0: CGFloat, _ x1: CGFloat, _ y0: CGFloat, _ y1: CGFloat, _ step: CGFloat) {
        var y = y0 + step
        while y <= y1 + 0.5 { ln(x0, y, x1, y); y += step }
    }

    func checkbox(_ x: CGFloat, _ yBase: CGFloat, _ size: CGFloat) {
        pen(cStrong, 1.1)
        rect(x, yBase - size, x + size, yBase, size * 0.22)
    }

    /// Iniziali dei giorni in cerchietti (da cerchiare a mano), allineate a destra su xRight.
    func dayCircles(_ xRight: CGFloat, _ y: CGFloat) {
        let d = ["L", "M", "M", "G", "V", "S", "D"]
        let r = 2.9 * mm, step = 7.2 * mm
        let x = xRight - r - 6 * step
        for i in 0..<7 {
            let cx = x + CGFloat(i) * step
            pen(cLine, 1.0)
            circle(cx, y - 1.1 * mm, r)
            text(d[i], cx, y, 2.8 * mm, .center, true, cText)
        }
    }

    private func kRange(_ a: CGFloat, _ b: CGFloat) -> StrideThrough<Int> {
        stride(from: Int(a.rounded(.up)), through: Int(b.rounded(.down)), by: 1)
    }

    /// Linee di griglia con passo step passanti per (ox, oy), solo nel rettangolo. skip > 0 salta ogni skip-esima.
    func gridLines(_ l: CGFloat, _ t: CGFloat, _ r: CGFloat, _ b: CGFloat, _ step: CGFloat,
                   _ ox: CGFloat, _ oy: CGFloat, _ skip: Int) {
        for k in kRange((l - ox) / step, (r - ox) / step) {
            if skip > 0 && k % skip == 0 { continue }
            let x = ox + CGFloat(k) * step
            ln(x, t, x, b)
        }
        for k in kRange((t - oy) / step, (b - oy) / step) {
            if skip > 0 && k % skip == 0 { continue }
            let y = oy + CGFloat(k) * step
            ln(l, y, r, y)
        }
    }

    func hLinesIn(_ l: CGFloat, _ t: CGFloat, _ r: CGFloat, _ b: CGFloat, _ step: CGFloat, _ oy: CGFloat) {
        for k in kRange((t - oy) / step, (b - oy) / step) {
            let y = oy + CGFloat(k) * step
            ln(l, y, r, y)
        }
    }

    var dotColor: ARGB { dark ? 0x80FFFFFF : 0xFF9DB0C6 }

    func dotsIn(_ l: CGFloat, _ t: CGFloat, _ r: CGFloat, _ b: CGFloat, _ step: CGFloat, _ ox: CGFloat, _ oy: CGFloat,
                _ radius: CGFloat, _ col: ARGB) {
        var pts: [CGPoint] = []
        let xs = kRange((l - ox) / step, (r - ox) / step), ys = kRange((t - oy) / step, (b - oy) / step)
        for j in ys {
            let y = oy + CGFloat(j) * step
            for i in xs { pts.append(CGPoint(x: ox + CGFloat(i) * step, y: y)) }
        }
        points(pts, col, diameter: sw(radius * 2))
    }

    func isoDotsIn(_ l: CGFloat, _ t: CGFloat, _ r: CGFloat, _ b: CGFloat, _ step: CGFloat, _ ox: CGFloat, _ oy: CGFloat,
                   _ radius: CGFloat) {
        let rowH = step * 0.8660254
        var pts: [CGPoint] = []
        for j in kRange((t - oy) / rowH, (b - oy) / rowH) {
            let y = oy + CGFloat(j) * rowH
            let off = ox + (j & 1 != 0 ? step / 2 : 0)
            for i in kRange((l - off) / step, (r - off) / step) { pts.append(CGPoint(x: off + CGFloat(i) * step, y: y)) }
        }
        points(pts, dotColor, diameter: sw(radius * 2))
    }

    /// Esagoni con vertice in alto, lato s; ogni spigolo è disegnato una sola volta.
    func hexIn(_ l: CGFloat, _ t: CGFloat, _ r: CGFloat, _ b: CGFloat, _ s: CGFloat, _ ox: CGFloat, _ oy: CGFloat) {
        let hw = s * 1.7320508, rowH = 1.5 * s, cs = s * 0.8660254, half = s / 2
        flush()
        c.saveGState()
        c.clip(to: CGRect(x: l, y: t, width: r - l, height: b - t))
        let j0 = Int(((t - oy) / rowH).rounded(.down)) - 1, j1 = Int(((b - oy) / rowH).rounded(.up)) + 1
        for j in j0...max(j0, j1) {
            let cy = oy + CGFloat(j) * rowH
            let off = ox + (j & 1 != 0 ? hw / 2 : 0)
            let i0 = Int(((l - off) / hw).rounded(.down)) - 1, i1 = Int(((r - off) / hw).rounded(.up)) + 1
            for i in i0...max(i0, i1) {
                let cx = off + CGFloat(i) * hw
                ln(cx - cs, cy + half, cx - cs, cy - half)   // lato sinistro
                ln(cx - cs, cy - half, cx, cy - s)           // in alto a sinistra
                ln(cx, cy - s, cx + cs, cy - half)           // in alto a destra
            }
        }
        flush()
        c.restoreGState()
    }

    /// Griglia isometrica infinita (verticali + diagonali a ±30°) nel rettangolo.
    func isoIn(_ l: CGFloat, _ t: CGFloat, _ r: CGFloat, _ b: CGFloat, _ step: CGFloat) {
        let tn: CGFloat = 0.57735026
        let dx = step / 0.8660254, sy = step / 0.8660254
        flush()
        c.saveGState()
        c.clip(to: CGRect(x: l, y: t, width: r - l, height: b - t))
        for i in kRange(l / dx, r / dx) { ln(CGFloat(i) * dx, t, CGFloat(i) * dx, b) }
        var k0 = Int(((t - r * tn) / sy).rounded(.down)), k1 = Int(((b - l * tn) / sy).rounded(.up))
        for k in stride(from: k0, through: k1, by: 1) {
            ln(l, CGFloat(k) * sy + l * tn, r, CGFloat(k) * sy + r * tn)
        }
        k0 = Int(((t + l * tn) / sy).rounded(.down)); k1 = Int(((b + r * tn) / sy).rounded(.up))
        for k in stride(from: k0, through: k1, by: 1) {
            ln(l, CGFloat(k) * sy - l * tn, r, CGFloat(k) * sy - r * tn)
        }
        flush()
        c.restoreGState()
    }

    // MARK: modelli originali

    func draw(_ t: Int32, _ w: CGFloat, _ h: CGFloat) {
        let lc = cLine, lcStrong = cStrong, lcFaint = cFaint, red = cRed
        pen(lc, 1.1)
        let top = 22 * mm
        switch t {
        case T.blank: break
        case T.lines: hLines(w, h, top, 8 * mm, 0)
        case T.narrow: hLines(w, h, top, 6 * mm, 0)
        case T.wide: hLines(w, h, top, 10 * mm, 0)
        case T.margin:
            hLines(w, h, top, 8 * mm, 0)
            color = red
            ln(25 * mm, 0, 25 * mm, h)
        case T.grid4: grid(w, h, 4 * mm)
        case T.grid5: grid(w, h, 5 * mm)
        case T.grid10: grid(w, h, 10 * mm)
        case T.dots: dots(w, h, 5 * mm)
        case T.dotsBig: dots(w, h, 10 * mm)
        case T.milli:
            color = dark ? 0x1EFFFFFF : 0x44E58C5A; width = sw(0.5); gridRaw(w, h, mm)
            color = dark ? 0x40FFFFFF : 0x88E58C5A; width = sw(0.8); gridRaw(w, h, 5 * mm)
            color = dark ? 0x70FFFFFF : 0xCCE58C5A; width = sw(1.2); gridRaw(w, h, 10 * mm)
        case T.iso: iso(w, h, 6 * mm)
        case T.cornell:
            let head = 30 * mm, foot = h - 55 * mm, cue = 60 * mm
            hLinesRange(0, w, head, foot, 8 * mm)
            color = lcStrong; width = sw(1.6)
            ln(0, head, w, head)
            ln(cue, head, cue, foot)
            ln(0, foot, w, foot)
            color = lc; width = sw(1.1)
            hLinesRange(0, w, foot + 8 * mm, h - 4 * mm, 8 * mm)
        case T.school1: school1(w, h, lc, lcStrong)
        case T.school2: school2(w, h, lc, lcFaint)
        case T.school3:
            hLines(w, h, top, 9 * mm, 0)
            color = red
            ln(22 * mm, 0, 22 * mm, h)
            ln(w - 12 * mm, 0, w - 12 * mm, h)
        case T.music: music(w, h, lcStrong)
        case T.calligraphy: calligraphy(w, h, lc, lcFaint)
        case T.todo: todo(w, h, lc, lcStrong)
        case T.planner: planner(w, h, lc, lcStrong)
        default: drawMore(t, w, h)
        }
        pen(lc, 1.1)
    }

    func hLines(_ w: CGFloat, _ h: CGFloat, _ top: CGFloat, _ step: CGFloat, _ left: CGFloat) {
        var y = top
        while y < h - 6 { ln(left, y, w, y); y += step }
    }

    func hLinesRange(_ x0: CGFloat, _ x1: CGFloat, _ y0: CGFloat, _ y1: CGFloat, _ step: CGFloat) {
        var y = y0 + step
        while y < y1 - 2 { ln(x0, y, x1, y); y += step }
    }

    func grid(_ w: CGFloat, _ h: CGFloat, _ step: CGFloat) {
        width = sw(0.9)
        gridRaw(w, h, step)
        width = sw(1.1)
    }

    func gridRaw(_ w: CGFloat, _ h: CGFloat, _ step: CGFloat) {
        var x = w.truncatingRemainder(dividingBy: step) / 2
        while x <= w { ln(x, 0, x, h); x += step }
        var y = h.truncatingRemainder(dividingBy: step) / 2
        while y <= h { ln(0, y, w, y); y += step }
    }

    func dots(_ w: CGFloat, _ h: CGFloat, _ step: CGFloat) {
        var pts: [CGPoint] = []
        let ox = w.truncatingRemainder(dividingBy: step) / 2, oy = h.truncatingRemainder(dividingBy: step) / 2
        var y = oy
        while y <= h {
            var x = ox
            while x <= w { pts.append(CGPoint(x: x, y: y)); x += step }
            y += step
        }
        points(pts, dotColor, diameter: 3.2)
    }

    func iso(_ w: CGFloat, _ h: CGFloat, _ step: CGFloat) {
        width = sw(0.8)
        let cos30 = cos(CGFloat.pi / 6), tan30 = tan(CGFloat.pi / 6)
        let dx = step / cos30
        var x: CGFloat = 0
        while x <= w { ln(x, 0, x, h); x += dx }
        let span = w * tan30
        let stepY = step / cos30
        var y = -span
        while y <= h + span {
            ln(0, y, w, y + span)
            ln(0, y, w, y - span)
            y += stepY
        }
        width = sw(1.1)
    }

    /// Quaderno di prima: fasce con riga centrale evidenziata per lettere minuscole.
    func school1(_ w: CGFloat, _ h: CGFloat, _ lc: ARGB, _ strong: ARGB) {
        var y = 20 * mm
        let zone = 4.5 * mm, gap = 5 * mm
        let band = (lc & 0x00FFFFFF) | 0x22000000
        while y + 3 * zone < h - 10 {
            tint(0, y + zone, w, y + 2 * zone, band, 0)
            color = lc
            ln(0, y, w, y)
            ln(0, y + 3 * zone, w, y + 3 * zone)
            color = strong
            ln(0, y + zone, w, y + zone)
            ln(0, y + 2 * zone, w, y + 2 * zone)
            y += 3 * zone + gap
        }
    }

    /// Quaderno di seconda: coppie di righe ravvicinate con interlinea più ampia.
    func school2(_ w: CGFloat, _ h: CGFloat, _ lc: ARGB, _ faint: ARGB) {
        var y = 22 * mm
        while y + 4 * mm < h - 10 {
            color = faint
            ln(0, y, w, y)
            color = lc
            ln(0, y + 4 * mm, w, y + 4 * mm)
            ln(0, y + 8 * mm, w, y + 8 * mm)
            y += 13 * mm
        }
        color = 0xFFE58C8C
        ln(18 * mm, 0, 18 * mm, h)
    }

    func music(_ w: CGFloat, _ h: CGFloat, _ lc: ARGB) {
        color = lc
        width = sw(1.0)
        let staff = 2.2 * mm, x0 = 12 * mm, x1 = w - 12 * mm
        var y = 25 * mm
        while y + 4 * staff < h - 15 * mm {
            for i in 0..<5 { ln(x0, y + CGFloat(i) * staff, x1, y + CGFloat(i) * staff) }
            ln(x0, y, x0, y + 4 * staff)
            ln(x1, y, x1, y + 4 * staff)
            y += 4 * staff + 13 * mm
        }
        width = sw(1.1)
    }

    func calligraphy(_ w: CGFloat, _ h: CGFloat, _ lc: ARGB, _ faint: ARGB) {
        var y = 20 * mm
        let xh = 5 * mm
        while y + 4 * xh < h - 10 {
            color = faint
            ln(0, y, w, y)
            ln(0, y + 3 * xh, w, y + 3 * xh)
            color = lc
            ln(0, y + xh, w, y + xh)
            ln(0, y + 2 * xh, w, y + 2 * xh)
            // guide oblique a 55°
            color = faint
            let dx = (3 * xh) / tan(55 * CGFloat.pi / 180)
            var x = -dx
            while x < w { ln(x, y + 3 * xh, x + dx, y); x += 9 * mm }
            y += 4 * xh + 3 * mm
        }
    }

    func todo(_ w: CGFloat, _ h: CGFloat, _ lc: ARGB, _ strong: ARGB) {
        let step = 10 * mm, top = 30 * mm
        color = strong
        width = sw(1.6)
        ln(12 * mm, top - 2 * mm, w - 12 * mm, top - 2 * mm)
        width = sw(1.1)
        var y = top + step
        while y < h - 10 * mm {
            color = lc
            ln(24 * mm, y, w - 12 * mm, y)
            color = strong
            rect(13 * mm, y - 6.5 * mm, 19 * mm, y - 0.5 * mm, 1.2 * mm)
            y += step
        }
    }

    func planner(_ w: CGFloat, _ h: CGFloat, _ lc: ARGB, _ strong: ARGB) {
        let days = ["Lunedì", "Martedì", "Mercoledì", "Giovedì", "Venerdì", "Sabato", "Domenica", "Note"]
        let top = 25 * mm, m = 10 * mm
        let colW = (w - 2 * m) / 2, rowH = (h - top - m) / 4
        for i in 0..<8 {
            let x = m + CGFloat(i % 2) * colW, y = top + CGFloat(i / 2) * rowH
            color = strong
            rect(x + 1.5 * mm, y + 1.5 * mm, x + colW - 1.5 * mm, y + rowH - 1.5 * mm, 2 * mm)
            // Android: grassetto finto sul carattere normale
            text(days[i], x + 5 * mm, y + 8 * mm, 4.2 * mm, .left, .bold, strong)
            color = lc
            var ly = y + 17 * mm
            while ly < y + rowH - 4 * mm { ln(x + 5 * mm, ly, x + colW - 5 * mm, ly); ly += 8 * mm }
        }
    }

    // MARK: nuovi modelli

    func drawMore(_ t: Int32, _ w: CGFloat, _ h: CGFloat) {
        switch t {
        case T.lines7: pen(cLine, 1.1); hLines(w, h, 22 * mm, 7 * mm, 0)
        case T.college: college(w, h)
        case T.grid2:
            let big = 10 * mm, ox = w.truncatingRemainder(dividingBy: big) / 2, oy = h.truncatingRemainder(dividingBy: big) / 2
            pen(cFaint, 0.6); gridLines(0, 0, w, h, 2 * mm, ox, oy, 5)
            pen(cLine, 0.9); gridLines(0, 0, w, h, big, ox, oy, 0)
        case T.grid7: pen(cLine, 0.9); gridRaw(w, h, 7 * mm)
        case T.math: math(w, h)
        case T.dots3:
            let s = 3 * mm
            dotsIn(0, 0, w, h, s, w.truncatingRemainder(dividingBy: s) / 2, h.truncatingRemainder(dividingBy: s) / 2, 1.15, dotColor)
        case T.engineer: engineer(w, h)
        case T.hex: pen(cLine, 0.9); hexIn(0, 0, w, h, 5 * mm, w / 2, h / 2)
        case T.polar: polar(w, h)
        case T.axes: axes(w, h)
        case T.twoCol: twoCol(w, h)
        case T.musicClef: musicClef(w, h)
        case T.tab: tab(w, h)
        case T.letter: letter(w, h)
        case T.diary: diary(w, h)
        case T.meeting: meeting(w, h)
        case T.day: day(w, h)
        case T.weekV: weekV(w, h)
        case T.month: month(w, h)
        case T.habit: habit(w, h)
        case T.budget: budget(w, h)
        case T.shopping: shopping(w, h)
        case T.checklist: checklist(w, h)
        case T.storyboard: storyboard(w, h)
        case T.comic: comic(w, h)
        case T.comicStrip: comicStrip(w, h)
        case T.flashcard: flashcard(w, h)
        case T.bullet: bullet(w, h)
        case T.timetable: timetable(w, h)
        case T.mindmap: mindmap(w, h)
        case T.schoolColor: schoolColor(w, h)
        case T.fairCopy: fairCopy(w, h)
        case T.boardGrid:
            let big = 50 * mm, ox = w.truncatingRemainder(dividingBy: big) / 2, oy = h.truncatingRemainder(dividingBy: big) / 2
            pen(cFaint, 0.8); gridLines(0, 0, w, h, 10 * mm, ox, oy, 5)
            pen(cLine, 1.0); gridLines(0, 0, w, h, big, ox, oy, 0)
        case T.isoDots:
            let s = 5 * mm
            isoDotsIn(0, 0, w, h, s, w.truncatingRemainder(dividingBy: s) / 2, 6 * mm, 1.5)
        case T.staffTab: staffTab(w, h)
        case T.sketch: sketch(w, h)
        default: break
        }
    }

    func college(_ w: CGFloat, _ h: CGFloat) {
        let head = 28 * mm, mx = 30 * mm, step = 7.1 * mm
        field("Argomento", mx + 3 * mm, 19 * mm, w - 62 * mm)
        field("Data", w - 56 * mm, 19 * mm, w - 10 * mm)
        pen(cLine, 1.1)
        var y = head + step
        while y < h - 8 * mm { ln(0, y, w, y); y += step }
        pen(cStrong, 1.5)
        ln(0, head, w, head)
        pen(cRed, 1.1)
        ln(mx, 0, mx, h)
    }

    func math(_ w: CGFloat, _ h: CGFloat) {
        let s = 5 * mm, l = 20 * mm, t = 15 * mm
        let r = l + ((w - 10 * mm - l) / s).rounded(.down) * s
        let b = t + ((h - 12 * mm - t) / s).rounded(.down) * s
        pen(cLine, 0.9)
        gridLines(l, t, r, b, s, l, t, 0)
        pen(cStrong, 1.4)
        rect(l, t, r, b, 0)
        pen(cRed, 1.4)
        ln(l, 0, l, h)
    }

    func engineer(_ w: CGFloat, _ h: CGFloat) {
        let m = 8 * mm, top = 22 * mm, cell = 4 * mm
        field("Progetto", m, 15 * mm, w * 0.55)
        field("Data", w * 0.58, 15 * mm, w * 0.82)
        field("Pag.", w * 0.85, 15 * mm, w - m)
        let nx = ((w - 2 * m) / cell).rounded(.down), ny = ((h - top - 8 * mm) / cell).rounded(.down)
        let l = (w - nx * cell) / 2, r = l + nx * cell, b = top + ny * cell
        let fine: ARGB = dark ? 0x2EFFFFFF : 0x7090C4A0, heavy: ARGB = dark ? 0x70FFFFFF : 0xFF86B896
        pen(fine, 0.6); gridLines(l, top, r, b, cell, l, top, 5)
        pen(heavy, 1.0); gridLines(l, top, r, b, cell * 5, l, top, 0)
        pen(heavy, 1.5); rect(l, top, r, b, 0)
    }

    func polar(_ w: CGFloat, _ h: CGFloat) {
        let cx = w / 2, cy = h / 2, R = min(w, h) / 2 - 12 * mm
        var i = 1
        while CGFloat(i) * 5 * mm <= R + 0.5 {
            pen(i % 5 == 0 ? cLine : cFaint, i % 5 == 0 ? 1.1 : 0.8)
            circle(cx, cy, CGFloat(i) * 5 * mm)
            i += 1
        }
        for a in stride(from: 0, to: 360, by: 15) {
            let rad = CGFloat(a) * .pi / 180
            let co = cos(rad), si = sin(rad)
            pen(a % 45 == 0 ? cLine : cFaint, a % 45 == 0 ? 1.0 : 0.8)
            ln(cx + co * 5 * mm, cy - si * 5 * mm, cx + co * R, cy - si * R)
            if a % 30 == 0 {
                let lr = R + 4.5 * mm
                text("\(a)°", cx + co * lr, cy - si * lr + 1.1 * mm, 2.8 * mm, .center, false, cText)
            }
        }
        fillCircle(cx, cy, 1.2 * mm, cStrong)
    }

    func axes(_ w: CGFloat, _ h: CGFloat) {
        let s = 5 * mm, e = 7 * mm
        // origine al centro, su una linea della griglia
        let cx = (w / 2 / s).rounded() * s, cy = (h / 2 / s).rounded() * s
        pen(cFaint, 0.8); gridLines(0, 0, w, h, s, cx, cy, 2)
        pen(cLine, 0.9); gridLines(0, 0, w, h, 2 * s, cx, cy, 0)
        pen(cStrong, 1.8)
        ln(e, cy, w - e, cy)
        ln(cx, h - e, cx, e)
        let a = 2.6 * mm
        ln(w - e, cy, w - e - a, cy - a * 0.6); ln(w - e, cy, w - e - a, cy + a * 0.6)
        ln(cx, e, cx - a * 0.6, e + a); ln(cx, e, cx + a * 0.6, e + a)
        let ts = 2.5 * mm
        for i in 1..<100 {
            let d = CGFloat(i) * 2 * s
            var any = false
            pen(cStrong, 1.2)
            if cx + d < w - e - 5 * mm {
                any = true
                ln(cx + d, cy - 1.2 * mm, cx + d, cy + 1.2 * mm)
                text("\(i)", cx + d, cy + 5 * mm, ts, .center, false, cText)
            }
            if cx - d > e + 3 * mm {
                any = true
                ln(cx - d, cy - 1.2 * mm, cx - d, cy + 1.2 * mm)
                text("−\(i)", cx - d, cy + 5 * mm, ts, .center, false, cText)
            }
            if cy - d > e + 5 * mm {
                any = true
                ln(cx - 1.2 * mm, cy - d, cx + 1.2 * mm, cy - d)
                text("\(i)", cx - 2 * mm, cy - d + 0.9 * mm, ts, .right, false, cText)
            }
            if cy + d < h - e - 3 * mm {
                any = true
                ln(cx - 1.2 * mm, cy + d, cx + 1.2 * mm, cy + d)
                text("−\(i)", cx - 2 * mm, cy + d + 0.9 * mm, ts, .right, false, cText)
            }
            if !any { break }
        }
        text("x", w - e - 1 * mm, cy - 3 * mm, 3.6 * mm, .right, true, cTitle)
        text("y", cx + 3 * mm, e + 3 * mm, 3.6 * mm, .left, true, cTitle)
        text("O", cx - 2 * mm, cy + 5 * mm, ts, .right, false, cText)
    }

    func twoCol(_ w: CGFloat, _ h: CGFloat) {
        let m = 10 * mm, top = 24 * mm, g = 8 * mm, colW = (w - 2 * m - g) / 2, step = 8 * mm
        field("Titolo", m, 16 * mm, w * 0.62)
        field("Data", w * 0.66, 16 * mm, w - m)
        pen(cStrong, 1.4)
        ln(m, top, w - m, top)
        pen(cLine, 1.1)
        rows(m, m + colW, top, h - 10 * mm, step)
        rows(w - m - colW, w - m, top, h - 10 * mm, step)
        pen(cStrong, 1.0)
        ln(w / 2, top + 4 * mm, w / 2, h - 12 * mm)
    }

    /// Chiave di violino stilizzata; sp = distanza tra le righe, (x, y) = riga più alta del pentagramma.
    func clef(_ x: CGFloat, _ y: CGFloat, _ sp: CGFloat) {
        func pt(_ a: CGFloat, _ b: CGFloat) -> CGPoint { CGPoint(x: x + a * sp, y: y + b * sp) }
        let p = CGMutablePath()
        p.move(to: pt(0.1, 3.05))
        p.addCurve(to: pt(0.25, 2.1), control1: pt(-0.45, 2.95), control2: pt(-0.35, 2.15))
        p.addCurve(to: pt(0.3, 3.75), control1: pt(1.05, 2.05), control2: pt(1.25, 3.55))
        p.addCurve(to: pt(-0.45, 1.75), control1: pt(-0.75, 3.95), control2: pt(-1.15, 2.6))
        p.addCurve(to: pt(0.7, -0.75), control1: pt(0.15, 1.05), control2: pt(0.85, 0.35))
        p.addCurve(to: pt(0, -0.6), control1: pt(0.6, -1.55), control2: pt(0.05, -1.5))
        p.addLine(to: pt(0.55, 4.7))
        p.addCurve(to: pt(-0.35, 5.0), control1: pt(0.6, 5.35), control2: pt(-0.15, 5.55))
        pen(cStrong, 0.17 * sp)
        round = true
        strokePath(p)
        pen(cStrong, 1.0)
        fillCircle(x - 0.22 * sp, y + 4.95 * sp, 0.3 * sp, cStrong)
    }

    func staff(_ x0: CGFloat, _ x1: CGFloat, _ y: CGFloat, _ sp: CGFloat, _ lines: Int) {
        for i in 0..<lines { ln(x0, y + CGFloat(i) * sp, x1, y + CGFloat(i) * sp) }
        ln(x0, y, x0, y + CGFloat(lines - 1) * sp)
        ln(x1, y, x1, y + CGFloat(lines - 1) * sp)
    }

    func musicClef(_ w: CGFloat, _ h: CGFloat) {
        let sp = 2.2 * mm, x0 = 12 * mm, x1 = w - 12 * mm, gap = 15 * mm
        let start = x0 + 14 * mm, mw = (x1 - start) / 4
        var y = 28 * mm
        while y + 5.6 * sp < h - 12 * mm {
            pen(cStrong, 1.0)
            staff(x0, x1, y, sp, 5)
            for i in 1..<4 { ln(start + CGFloat(i) * mw, y, start + CGFloat(i) * mw, y + 4 * sp) }
            clef(x0 + 5.5 * mm, y, sp)
            y += 4 * sp + gap
        }
    }

    func tabLabel(_ x: CGFloat, _ y: CGFloat, _ sp: CGFloat) {
        let ts = min(sp * 1.45, 3.6 * mm)
        let l = ["T", "A", "B"]
        for i in 0..<3 {
            text(l[i], x, y + (0.5 + 1.65 * CGFloat(i)) * sp + ts * 0.38, ts, .center, true, cText)
        }
    }

    func tab(_ w: CGFloat, _ h: CGFloat) {
        let sp = 2.8 * mm, x0 = 12 * mm, x1 = w - 12 * mm, gap = 13 * mm
        let start = x0 + 9 * mm, mw = (x1 - start) / 4
        var y = 26 * mm
        while y + 5 * sp < h - 12 * mm {
            pen(cStrong, 1.0)
            staff(x0, x1, y, sp, 6)
            pen(cLine, 1.0)
            for i in 1..<4 { ln(start + CGFloat(i) * mw, y, start + CGFloat(i) * mw, y + 5 * sp) }
            tabLabel(x0 + 4.5 * mm, y, sp)
            y += 5 * sp + gap
        }
    }

    func staffTab(_ w: CGFloat, _ h: CGFloat) {
        let sp = 2.2 * mm, tsp = 2.6 * mm, x0 = 12 * mm, x1 = w - 12 * mm
        var y = 28 * mm
        let sysH = 4 * sp + 5 * mm + 5 * tsp
        while y + sysH < h - 10 * mm {
            let ty = y + 4 * sp + 5 * mm
            pen(cStrong, 1.0)
            staff(x0, x1, y, sp, 5)
            staff(x0, x1, ty, tsp, 6)
            pen(cStrong, 1.6)
            ln(x0, y, x0, ty + 5 * tsp)
            clef(x0 + 5.5 * mm, y, sp)
            tabLabel(x0 + 5 * mm, ty, tsp)
            let start = x0 + 14 * mm, mw = (x1 - start) / 3
            pen(cLine, 1.0)
            for i in 1..<3 { ln(start + CGFloat(i) * mw, y, start + CGFloat(i) * mw, ty + 5 * tsp) }
            y += sysH + 14 * mm
        }
    }

    func letter(_ w: CGFloat, _ h: CGFloat) {
        let m = 25 * mm
        pen(cLine, 0.8)
        ln(m, 14 * mm, w - m, 14 * mm)
        ln(m, 15.2 * mm, w - m, 15.2 * mm)
        text("Luogo e data", w - m, 26 * mm, 2.8 * mm, .right, false, cText)
        pen(cLine, 1.0)
        ln(w - m - 62 * mm, 33 * mm, w - m, 33 * mm)
        pen(dark ? 0x40FFFFFF : 0xB3B9C9DB, 1.0)
        let bottom = h - 34 * mm
        var y = 50 * mm
        while y <= bottom { ln(m, y, w - m, y); y += 9 * mm }
        pen(cLine, 1.0)
        ln(w - m - 62 * mm, h - 16 * mm, w - m, h - 16 * mm)
        text("Firma", w - m, h - 11 * mm, 2.8 * mm, .right, false, cText)
    }

    func diary(_ w: CGFloat, _ h: CGFloat) {
        let m = 10 * mm, top = 38 * mm
        pen(cStrong, 1.2)
        rect(m, 8 * mm, w - m, top - 3 * mm, 3 * mm)
        field("Data", m + 5 * mm, 18 * mm, m + 70 * mm)
        dayCircles(w - m - 5 * mm, 18 * mm)
        let tw = label("Umore", m + 5 * mm, 29 * mm)
        pen(cLine, 1.0)
        for i in 0..<5 { circle(m + 5 * mm + tw + 5 * mm + CGFloat(i) * 7 * mm, 28 * mm, 2.4 * mm) }
        field("Meteo", w * 0.5, 29 * mm, w - m - 5 * mm)
        pen(cLine, 1.1)
        rows(m, w - m, top, h - 10 * mm, 8 * mm)
    }

    func meeting(_ w: CGFloat, _ h: CGFloat) {
        let m = 12 * mm, r = w - m, step = 8 * mm
        let compact = h < w * 1.2
        title("Verbale riunione", m, 20 * mm)
        field("Data", m, 31 * mm, m + 55 * mm)
        field("Ora", m + 62 * mm, 31 * mm, m + 98 * mm)
        field("Luogo", m + 105 * mm, 31 * mm, r)
        var y = section("Partecipanti", m, r, 43 * mm)
        pen(cLine, 1.0)
        let part: CGFloat = compact ? 1 : 2
        rows(m, r, y, y + part * step, step)
        y = section("Ordine del giorno", m, r, y + part * step + 9 * mm)
        let odg = compact ? 2 : 4
        for i in 1...odg {
            let ly = y + CGFloat(i) * step
            text("\(i).", m + 1 * mm, ly - 1.5 * mm, 3 * mm, .left, false, cText)
            pen(cLine, 1.0)
            ln(m + 7 * mm, ly, r, ly)
        }
        let act = compact ? 3 : 6
        let ty = h - 12 * mm - CGFloat(act + 1) * step
        let ny = section("Note", m, r, y + CGFloat(odg) * step + 9 * mm)
        pen(cLine, 1.0)
        rows(m, r, ny, ty - 14 * mm, step)
        _ = section("Azioni", m, r, ty - 4 * mm)
        let cChk = r - 10 * mm, cDue = cChk - 25 * mm, cWho = cDue - 35 * mm, tb = ty + CGFloat(act + 1) * step
        tint(m, ty, r, ty + step, cTint, 0)
        let hy = ty + step - 2.5 * mm
        text("Azione", m + 2 * mm, hy, 3 * mm, .left, true, cText)
        text("Chi", cWho + 2 * mm, hy, 3 * mm, .left, true, cText)
        text("Entro", cDue + 2 * mm, hy, 3 * mm, .left, true, cText)
        text("✓", (cChk + r) / 2, hy, 3 * mm, .center, true, cText)
        pen(cLine, 1.0)
        for i in 1...act { ln(m, ty + CGFloat(i) * step, r, ty + CGFloat(i) * step) }
        ln(cWho, ty, cWho, tb)
        ln(cDue, ty, cDue, tb)
        ln(cChk, ty, cChk, tb)
        pen(cStrong, 1.2)
        rect(m, ty, r, tb, 0)
        for i in 1...act { checkbox((cChk + r) / 2 - 2 * mm, ty + CGFloat(i + 1) * step - 2 * mm, 4 * mm) }
    }

    func day(_ w: CGFloat, _ h: CGFloat) {
        let m = 10 * mm, top = 28 * mm, bottom = h - 10 * mm
        field("Data", m, 18 * mm, m + 70 * mm)
        dayCircles(w - m, 18 * mm)
        let split = m + (w - 2 * m) * 0.6, tcol = m + 13 * mm
        let n = 16
        let rowH = (bottom - top) / CGFloat(n)
        for i in 0...n {
            let y = top + CGFloat(i) * rowH
            let edge = i == 0 || i == n
            pen(edge ? cStrong : cLine, edge ? 1.3 : 1.0)
            ln(m, y, split, y)
            if i < n {
                text("\(7 + i):00", m + 1 * mm, y + min(4 * mm, rowH * 0.6), min(3 * mm, rowH * 0.45), .left, false, cText)
                dashed(cFaint, 0.9, 1.5 * mm, 1.5 * mm)
                ln(tcol, y + rowH / 2, split, y + rowH / 2)
            }
        }
        pen(cLine, 1.0)
        ln(tcol, top, tcol, bottom)
        let x0 = split + 7 * mm, x1 = w - m, step = 8 * mm
        var y = section("Priorità", x0, x1, top + 4 * mm)
        for i in 1...3 {
            let ly = y + CGFloat(i) * step
            checkbox(x0, ly - 1.5 * mm, 4 * mm)
            pen(cLine, 1.0)
            ln(x0 + 6 * mm, ly, x1, ly)
        }
        let notesH = max(3 * step, (bottom - top) * 0.3)
        let todoEnd = bottom - notesH - 10 * mm
        y = section("Da fare", x0, x1, y + 3 * step + 10 * mm)
        var ly = y + step
        while ly <= todoEnd {
            checkbox(x0, ly - 1.5 * mm, 4 * mm)
            pen(cLine, 1.0)
            ln(x0 + 6 * mm, ly, x1, ly)
            ly += step
        }
        y = section("Note", x0, x1, max(todoEnd + 10 * mm, y + step + 10 * mm))
        pen(cLine, 1.0)
        rows(x0, x1, y, bottom, step)
    }

    func weekV(_ w: CGFloat, _ h: CGFloat) {
        let d = ["Lun", "Mar", "Mer", "Gio", "Ven", "Sab", "Dom"]
        let m = 8 * mm, top = 26 * mm, headH = 9 * mm
        let notes = h > w * 1.2
        let bottom = notes ? h - 48 * mm : h - 10 * mm
        field("Settimana", m, 17 * mm, w * 0.55)
        field("Mese", w * 0.6, 17 * mm, w - m)
        let colW = (w - 2 * m) / 7
        tint(m, top, w - m, top + headH, cTint, 0)
        for i in 0..<7 {
            let x = m + CGFloat(i) * colW
            if i >= 5 { tint(x, top + headH, x + colW, bottom, dark ? 0x0AFFFFFF : 0x0F8FA8C4, 0) }
            text(d[i], x + colW / 2, top + headH - 2.8 * mm, 3.2 * mm, .center, true, cTitle)
            pen(cLine, 0.9)
            var y = top + headH + 7 * mm
            while y < bottom - 2 * mm { ln(x + 1.8 * mm, y, x + colW - 1.8 * mm, y); y += 7 * mm }
            if i > 0 { pen(cLine, 1.1); ln(x, top, x, bottom) }
        }
        pen(cStrong, 1.3)
        ln(m, top + headH, w - m, top + headH)
        rect(m, top, w - m, bottom, 0)
        if notes {
            let y = section("Note", m, w - m, bottom + 10 * mm)
            pen(cLine, 1.0)
            rows(m, w - m, y, h - 10 * mm, 8 * mm)
        }
    }

    func month(_ w: CGFloat, _ h: CGFloat) {
        let d = ["L", "M", "M", "G", "V", "S", "D"]
        let m = 10 * mm, top = 26 * mm, headH = 8 * mm
        let notes = h > w * 1.2
        let bottom = notes ? h - 50 * mm : h - 10 * mm
        field("Mese", m, 18 * mm, w * 0.6)
        field("Anno", w * 0.65, 18 * mm, w - m)
        let cw = (w - 2 * m) / 7, ch = (bottom - top - headH) / 6
        tint(m, top, w - m, top + headH, cTint, 0)
        tint(m + 5 * cw, top + headH, w - m, bottom, dark ? 0x0AFFFFFF : 0x0F8FA8C4, 0)
        for i in 0..<7 {
            text(d[i], m + (CGFloat(i) + 0.5) * cw, top + headH - 2.4 * mm, 3.4 * mm, .center, true, cTitle)
        }
        pen(cLine, 1.0)
        for i in 1..<7 { ln(m + CGFloat(i) * cw, top, m + CGFloat(i) * cw, bottom) }
        for j in 1..<6 { ln(m, top + headH + CGFloat(j) * ch, w - m, top + headH + CGFloat(j) * ch) }
        // angolino per il numero del giorno
        pen(cFaint, 0.9)
        for j in 0..<6 {
            for i in 0..<7 {
                let x = m + CGFloat(i) * cw, y = top + headH + CGFloat(j) * ch
                rect(x + 1.5 * mm, y + 1.5 * mm, x + 8 * mm, y + 7 * mm, 1.2 * mm)
            }
        }
        pen(cStrong, 1.3)
        ln(m, top + headH, w - m, top + headH)
        rect(m, top, w - m, bottom, 0)
        if notes {
            let y = section("Note", m, w - m, bottom + 10 * mm)
            pen(cLine, 1.0)
            rows(m, w - m, y, h - 10 * mm, 8 * mm)
        }
    }

    func habit(_ w: CGFloat, _ h: CGFloat) {
        let m = 8 * mm, top = 24 * mm, nameW = 42 * mm, headH = 7 * mm, rowH = 8 * mm
        field("Mese", m, 16 * mm, w * 0.5)
        field("Obiettivo", w * 0.54, 16 * mm, w - m)
        let x0 = m + nameW, colW = (w - m - x0) / 31
        let n = max(0, Int(((h - 10 * mm - top - headH) / rowH).rounded(.down)))
        let bottom = top + headH + CGFloat(n) * rowH
        tint(m, top, w - m, top + headH, cTint, 0)
        text("Abitudine", m + 2 * mm, top + headH - 2.2 * mm, 3 * mm, .left, true, cTitle)
        let ns = min(colW * 0.55, 2.4 * mm)
        for i in 0..<31 {
            text("\(i + 1)", x0 + (CGFloat(i) + 0.5) * colW, top + headH - 2.3 * mm, ns, .center, false, cText)
        }
        pen(cFaint, 0.9)
        for i in 1..<31 { ln(x0 + CGFloat(i) * colW, top, x0 + CGFloat(i) * colW, bottom) }
        pen(cLine, 1.0)
        for i in stride(from: 7, to: 31, by: 7) { ln(x0 + CGFloat(i) * colW, top, x0 + CGFloat(i) * colW, bottom) }
        if n > 1 { for j in 1..<n { ln(m, top + headH + CGFloat(j) * rowH, w - m, top + headH + CGFloat(j) * rowH) } }
        pen(cStrong, 1.3)
        ln(m, top + headH, w - m, top + headH)
        ln(x0, top, x0, bottom)
        rect(m, top, w - m, bottom, 0)
    }

    func budget(_ w: CGFloat, _ h: CGFloat) {
        let m = 10 * mm, top = 32 * mm, headH = 9 * mm, rowH = 8 * mm
        title("Entrate e uscite", m, 18 * mm)
        field("Mese", m, 27 * mm, w * 0.5)
        field("Saldo iniziale", w * 0.54, 27 * mm, w - m)
        let r = w - m, cOut = r - 28 * mm, cIn = cOut - 28 * mm, cDesc = m + 22 * mm
        let n = Int(((h - 12 * mm - top - headH) / rowH).rounded(.down)) - 1
        let bodyEnd = top + headH + CGFloat(n) * rowH, bottom = bodyEnd + rowH
        tint(m, top, r, top + headH, cTint, 0)
        let ty = top + headH - 2.8 * mm, ts = 3.2 * mm
        text("Data", m + 2 * mm, ty, ts, .left, true, cTitle)
        text("Descrizione", cDesc + 2 * mm, ty, ts, .left, true, cTitle)
        text("Entrate", cIn + 2 * mm, ty, ts, .left, true, cTitle)
        text("Uscite", cOut + 2 * mm, ty, ts, .left, true, cTitle)
        pen(cLine, 1.0)
        if n > 1 { for j in 1..<n { ln(m, top + headH + CGFloat(j) * rowH, r, top + headH + CGFloat(j) * rowH) } }
        ln(cDesc, top, cDesc, bodyEnd)
        ln(cIn, top, cIn, bottom)
        ln(cOut, top, cOut, bottom)
        tint(cIn, bodyEnd, r, bottom, cTint, 0)
        text("Totale", cIn - 3 * mm, bottom - 2.6 * mm, ts, .right, true, cTitle)
        pen(cStrong, 1.3)
        ln(m, top + headH, r, top + headH)
        ln(m, bodyEnd, r, bodyEnd)
        rect(m, top, r, bottom, 0)
    }

    func shopping(_ w: CGFloat, _ h: CGFloat) {
        let m = 12 * mm, g = 10 * mm, colW = (w - 2 * m - g) / 2, step = 9 * mm, top = 30 * mm
        title("Lista della spesa", m, 20 * mm)
        pen(cStrong, 1.4)
        ln(m, top - 3 * mm, w - m, top - 3 * mm)
        for k in 0..<2 {
            let x = m + CGFloat(k) * (colW + g)
            var y = top + step
            while y < h - 10 * mm {
                checkbox(x, y - 1.2 * mm, 4.2 * mm)
                pen(cLine, 1.0)
                ln(x + 7 * mm, y, x + colW, y)
                y += step
            }
        }
    }

    func checklist(_ w: CGFloat, _ h: CGFloat) {
        let m = 12 * mm, step = 10 * mm, top = 28 * mm
        field("Titolo", m, 18 * mm, w * 0.65)
        field("Data", w * 0.69, 18 * mm, w - m)
        pen(cStrong, 1.4)
        ln(m, top, w - m, top)
        var i = 1
        var y = top + step
        while y < h - 10 * mm {
            text("\(i)", m + 5 * mm, y - 2 * mm, 2.8 * mm, .right, false, cText)
            pen(cStrong, 1.1)
            circle(m + 10.5 * mm, y - 3.4 * mm, 2.4 * mm)
            pen(cLine, 1.0)
            ln(m + 16 * mm, y, w - m, y)
            y += step
            i += 1
        }
    }

    func storyboard(_ w: CGFloat, _ h: CGFloat) {
        let m = 10 * mm, g = 7 * mm, top = 26 * mm
        field("Progetto", m, 17 * mm, w * 0.66)
        field("Pag.", w * 0.7, 17 * mm, w - m)
        let land = w > h
        let cols = land ? 3 : 2, rws = land ? 2 : 3
        let cellW = (w - 2 * m - CGFloat(cols - 1) * g) / CGFloat(cols)
        let cellH = (h - top - 8 * mm - CGFloat(rws - 1) * g) / CGFloat(rws)
        let lineStep = 6.5 * mm, below = 2 * lineStep + 2 * mm
        let fh = min(cellW * 9 / 16, cellH - 5 * mm - below), fw = fh * 16 / 9
        var k = 1
        for j in 0..<rws {
            for i in 0..<cols {
                let x = m + CGFloat(i) * (cellW + g) + (cellW - fw) / 2, y = top + CGFloat(j) * (cellH + g)
                text("Scena \(k)", x, y + 3.4 * mm, 2.8 * mm, .left, true, cText)
                pen(cStrong, 1.4)
                rect(x, y + 5 * mm, x + fw, y + 5 * mm + fh, 1.5 * mm)
                pen(cLine, 1.0)
                let ly = y + 5 * mm + fh
                for l in 1...2 { ln(x, ly + CGFloat(l) * lineStep, x + fw, ly + CGFloat(l) * lineStep) }
                k += 1
            }
        }
    }

    /// Vignetta a quadrilatero (per i tagli obliqui).
    func panel(_ x0t: CGFloat, _ x1t: CGFloat, _ x0b: CGFloat, _ x1b: CGFloat, _ t: CGFloat, _ b: CGFloat) {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: x0t, y: t))
        p.addLine(to: CGPoint(x: x1t, y: t))
        p.addLine(to: CGPoint(x: x1b, y: b))
        p.addLine(to: CGPoint(x: x0b, y: b))
        p.closeSubpath()
        strokePath(p)
    }

    func comic(_ w: CGFloat, _ h: CGFloat) {
        let m = 10 * mm, g = 4 * mm, ww = w - 2 * m
        let land = w > h
        let rh: [CGFloat] = land ? [1, 1.1] : [1, 1.25, 0.9, 1.05]
        let sum = rh.reduce(0, +)
        let avail = h - 2 * m - CGFloat(rh.count - 1) * g
        var y = m
        pen(cStrong, 2.2)
        for r in 0..<rh.count {
            let b = y + avail * rh[r] / sum
            let kind = land ? (r == 0 ? 3 : 4) : r
            switch kind {
            case 0: // due vignette separate da un taglio obliquo
                let sx = m + ww * 0.58, d = 6 * mm
                panel(m, sx + d - g / 2, m, sx - d - g / 2, y, b)
                panel(sx + d + g / 2, m + ww, sx - d + g / 2, m + ww, y, b)
            case 1: rect(m, y, m + ww, b, 0) // vignetta panoramica
            case 2: // tre vignette
                let pw = (ww - 2 * g) / 3
                for i in 0..<3 { rect(m + CGFloat(i) * (pw + g), y, m + CGFloat(i) * (pw + g) + pw, b, 0) }
            case 3: // stretta + larga
                let sx = m + ww * 0.38
                rect(m, y, sx - g / 2, b, 0)
                rect(sx + g / 2, y, m + ww, b, 0)
            default: // larga + due sovrapposte
                let sx = m + ww * 0.6, mid = (y + b) / 2
                rect(m, y, sx - g / 2, b, 0)
                rect(sx + g / 2, y, m + ww, mid - g / 2, 0)
                rect(sx + g / 2, mid + g / 2, m + ww, b, 0)
            }
            y = b + g
        }
    }

    func comicStrip(_ w: CGFloat, _ h: CGFloat) {
        let m = 10 * mm, g = 4 * mm, top = 24 * mm
        field("Titolo", m, 16 * mm, w * 0.66)
        field("Autore", w * 0.7, 16 * mm, w - m)
        let strips = w > h ? 3 : 4
        let sg = 9 * mm, sh = (h - top - m - CGFloat(strips - 1) * sg) / CGFloat(strips), pw = (w - 2 * m - 2 * g) / 3
        pen(cStrong, 2.0)
        for s in 0..<strips {
            let y = top + CGFloat(s) * (sh + sg)
            for i in 0..<3 { rect(m + CGFloat(i) * (pw + g), y, m + CGFloat(i) * (pw + g) + pw, y + sh, 0) }
        }
    }

    func flashcard(_ w: CGFloat, _ h: CGFloat) {
        let m = 12 * mm, gap = 14 * mm, cardH = (h - 2 * m - gap) / 2
        for i in 0..<2 {
            let y = m + CGFloat(i) * (cardH + gap)
            pen(cStrong, 1.4)
            rect(m, y, w - m, y + cardH, 4 * mm)
            dashed(cLine, 1.1, 2.5 * mm, 1.8 * mm)
            ln(w / 2, y + 4 * mm, w / 2, y + cardH - 4 * mm)
            text("Domanda", m + 6 * mm, y + 9 * mm, 3.2 * mm, .left, true, cText)
            text("Risposta", w / 2 + 6 * mm, y + 9 * mm, 3.2 * mm, .left, true, cText)
            text("piega", w / 2, y + cardH - 1.4 * mm, 2.4 * mm, .center, false, cText)
        }
        dashed(cFaint, 1.0, 2 * mm, 2 * mm)
        let cy = m + cardH + gap / 2
        ln(4 * mm, cy, w - 4 * mm, cy)
        dash = []
    }

    func bullet(_ w: CGFloat, _ h: CGFloat) {
        let s = 5 * mm, ox = w.truncatingRemainder(dividingBy: s) / 2, oy = h.truncatingRemainder(dividingBy: s) / 2
        dotsIn(0, 0, w, h, s, ox, oy, 1.4, dotColor)
        // legenda in alto a destra, allineata ai puntini
        let bw = 10 * s, bh = 7 * s
        let r = ox + ((w - ox - 2 * s) / s).rounded(.down) * s, l = r - bw, t = oy + 2 * s, b = t + bh
        tint(l, t, r, b, cPaper, 2 * mm)
        pen(cLine, 1.1)
        rect(l, t, r, b, 2 * mm)
        text("Legenda", l + 3 * mm, t + 5.5 * mm, 3 * mm, .left, true, cTitle)
        let names = ["Compito", "Evento", "Nota", "Fatto", "Rimandato"]
        let ts = 2.6 * mm, sx = l + 4.5 * mm
        for i in 0..<5 {
            let y = t + 10.5 * mm + CGFloat(i) * 4.6 * mm, cy = y - 0.9 * mm
            pen(cTitle, 1.3)
            round = true // Android: solo estremi arrotondati
            switch i {
            case 0: fillCircle(sx, cy, 0.8 * mm, cTitle)
            case 1: circle(sx, cy, 1.2 * mm)
            case 2: ln(sx - 1.3 * mm, cy, sx + 1.3 * mm, cy)
            case 3:
                ln(sx - 1.1 * mm, cy - 1.1 * mm, sx + 1.1 * mm, cy + 1.1 * mm)
                ln(sx - 1.1 * mm, cy + 1.1 * mm, sx + 1.1 * mm, cy - 1.1 * mm)
            default:
                ln(sx - 0.9 * mm, cy - 1.2 * mm, sx + 0.9 * mm, cy)
                ln(sx + 0.9 * mm, cy, sx - 0.9 * mm, cy + 1.2 * mm)
            }
            text(names[i], sx + 4 * mm, y, ts, .left, false, cText)
        }
    }

    func timetable(_ w: CGFloat, _ h: CGFloat) {
        let d = ["Lun", "Mar", "Mer", "Gio", "Ven", "Sab"]
        let m = 10 * mm, top = 30 * mm, headH = 10 * mm, hourW = 16 * mm
        title("Orario scolastico", m, 20 * mm)
        field("Classe", w * 0.62, 20 * mm, w - m)
        let avail = h - top - headH - 12 * mm
        let notes = avail > 6 * 18 * mm + 40 * mm
        let rowH = notes ? min(26 * mm, (avail - 40 * mm) / 6) : avail / 6
        let bottom = top + headH + 6 * rowH, colW = (w - 2 * m - hourW) / 6
        tint(m, top, w - m, top + headH, cTint, 0)
        tint(m, top + headH, m + hourW, bottom, cTint, 0)
        for i in 0..<6 {
            text(d[i], m + hourW + (CGFloat(i) + 0.5) * colW, top + headH - 3.2 * mm, 3.4 * mm, .center, true, cTitle)
        }
        for j in 0..<6 {
            text("\(j + 1)ª", m + hourW / 2, top + headH + CGFloat(j) * rowH + rowH / 2 + 1.3 * mm, 3.6 * mm,
                 .center, true, cTitle)
        }
        pen(cLine, 1.0)
        for i in 1..<6 { ln(m + hourW + CGFloat(i) * colW, top, m + hourW + CGFloat(i) * colW, bottom) }
        for j in 1..<6 { ln(m, top + headH + CGFloat(j) * rowH, w - m, top + headH + CGFloat(j) * rowH) }
        pen(cStrong, 1.4)
        ln(m, top + headH, w - m, top + headH)
        ln(m + hourW, top, m + hourW, bottom)
        rect(m, top, w - m, bottom, 2 * mm)
        if notes {
            let y = section("Compiti e note", m, w - m, bottom + 12 * mm)
            pen(cLine, 1.0)
            rows(m, w - m, y, h - 10 * mm, 8 * mm)
        }
    }

    func mindmap(_ w: CGFloat, _ h: CGFloat) {
        let s = 10 * mm
        dotsIn(0, 0, w, h, s, w.truncatingRemainder(dividingBy: s) / 2, h.truncatingRemainder(dividingBy: s) / 2, 1.3,
               dark ? 0x4DFFFFFF : 0xB39DB0C6)
        let cx = w / 2, cy = h / 2, rx = 34 * mm, ry = 19 * mm
        let oval = CGRect(x: cx - rx, y: cy - ry, width: 2 * rx, height: 2 * ry)
        flush()
        c.setFillColor(CGColor.argb(cPaper))
        c.fillEllipse(in: oval)
        dashed(cLine, 1.3, 3 * mm, 2 * mm)
        strokePath(CGPath(ellipseIn: oval, transform: nil))
        text("Tema centrale", cx, cy + 1.2 * mm, 3.4 * mm, .center, false, cText)
        // accenni di rami
        dashed(cFaint, 1.2, 2 * mm, 2 * mm)
        for a in stride(from: 30, to: 360, by: 60) {
            let rad = CGFloat(a) * .pi / 180
            let co = cos(rad), si = sin(rad)
            ln(cx + co * (rx + 3 * mm), cy - si * (ry + 3 * mm), cx + co * (rx + 22 * mm), cy - si * (ry + 22 * mm))
        }
        dash = []
    }

    func schoolColor(_ w: CGFloat, _ h: CGFloat) {
        var y = 20 * mm
        let zone = 5 * mm, gap = 5 * mm
        let sky: ARGB = dark ? 0x1F7FBFFF : 0x335AA9E6, grass: ARGB = dark ? 0x1F8BE0A0 : 0x3357B36A
        while y + 3 * zone < h - 10 {
            tint(0, y, w, y + zone, sky, 0)
            tint(0, y + 2 * zone, w, y + 3 * zone, grass, 0)
            pen(cLine, 1.0)
            ln(0, y, w, y)
            ln(0, y + 3 * zone, w, y + 3 * zone)
            pen(cStrong, 1.2)
            ln(0, y + zone, w, y + zone)
            ln(0, y + 2 * zone, w, y + 2 * zone)
            y += 3 * zone + gap
        }
        pen(cRed, 1.1)
        ln(15 * mm, 0, 15 * mm, h)
    }

    func fairCopy(_ w: CGFloat, _ h: CGFloat) {
        let ml = 25 * mm, mr = w - 12 * mm, head = 22 * mm
        field("Nome", ml + 4 * mm, 14 * mm, w * 0.62)
        field("Data", w * 0.66, 14 * mm, mr - 2 * mm)
        pen(cLine, 1.1)
        var y = head + 8 * mm
        while y < h - 8 * mm { ln(0, y, w, y); y += 8 * mm }
        pen(cRed, 1.1)
        ln(0, head, w, head)
        ln(0, head + 1.4 * mm, w, head + 1.4 * mm)
        ln(ml, 0, ml, h)
        ln(ml + 1.4 * mm, 0, ml + 1.4 * mm, h)
        ln(mr, 0, mr, h)
    }

    func sketch(_ w: CGFloat, _ h: CGFloat) {
        let m = 12 * mm, step = 8 * mm
        let fb = h - m - 4 * step - 16 * mm
        pen(cStrong, 1.5)
        rect(m, m, w - m, fb, 2 * mm)
        field("Titolo", m, fb + 10 * mm, w * 0.66)
        field("Data", w * 0.7, fb + 10 * mm, w - m)
        pen(cLine, 1.0)
        rows(m, w - m, fb + 12 * mm, h - m, step)
    }

    // MARK: cornice lavagna

    func frame(_ w: CGFloat, _ h: CGFloat) {
        let f = 5 * mm
        let p = CGMutablePath()
        p.addRect(CGRect(x: 0, y: 0, width: w, height: h))
        p.addRect(CGRect(x: f, y: f, width: w - 2 * f, height: h - 2 * f))
        flush()
        // ombra della cornice sulla lavagna (luce dall'alto a sinistra)
        c.setFillColor(CGColor.argb(0x38000000))
        c.fill(CGRect(x: f, y: f, width: w - 2 * f, height: 1.6 * mm))
        c.fill(CGRect(x: f, y: f, width: 1.2 * mm, height: h - 2 * f))
        c.setFillColor(CGColor.argb(Templates.frameWood))
        c.addPath(p)
        c.fillPath(using: .evenOdd)
        // venature: linee sottili lungo i lati, un po' più chiare / più scure
        c.saveGState()
        c.addPath(p)
        c.clip(using: .evenOdd)
        let off: [CGFloat] = [0.9, 1.7, 2.4, 3.3, 4.1]
        let col: [ARGB] = [0x24FFE2B8, 0x1C000000, 0x18FFE2B8, 0x22000000, 0x14FFE2B8]
        for i in 0..<off.count {
            pen(col[i], 0.6 + CGFloat(i % 2) * 0.3)
            let o = off[i] * mm
            ln(0, o, w, o); ln(0, h - o, w, h - o)
            ln(o, 0, o, h); ln(w - o, 0, w - o, h)
        }
        flush()
        c.restoreGState()
        // giunzioni a 45° negli angoli
        pen(0x55000000, 0.9)
        ln(0, 0, f, f); ln(w, 0, w - f, f); ln(0, h, f, h - f); ln(w, h, w - f, h - f)
        // bordo esterno scuro, smusso interno chiaro, filo scuro sulla lavagna
        pen(0xFF4B3019, 1.4)
        rect(0.7, 0.7, w - 0.7, h - 0.7, 0)
        pen(0xFFB98A57, 1.2)
        rect(f - 0.7, f - 0.7, w - f + 0.7, h - f + 0.7, 0)
        pen(0xFF5A3A20, 0.8)
        rect(f, f, w - f, h - f, 0)
        pen(cLine, 1.1)
    }

    // MARK: lavagna infinita

    /// Passo raddoppiato finché le ripetizioni visibili superano max (livello di dettaglio da lontano).
    private func lod(_ span: CGFloat, _ step: CGFloat, _ max: CGFloat) -> CGFloat {
        var s = step
        while span / s > max || s < Templates.minStep { s *= 2 }
        return s
    }

    func region(_ t: Int32, _ region: CGRect) {
        let l = region.minX, tp = region.minY, r = region.maxX, b = region.maxY
        let span = max(r - l, b - tp)
        switch t {
        case T.lines, T.narrow, T.wide, T.lines7:
            let s = CGFloat(t == T.lines ? 8 : t == T.narrow ? 6 : t == T.wide ? 10 : 7) * mm
            pen(cLine, 1.1)
            hLinesIn(l, tp, r, b, lod(b - tp, s, 600), 0)
        case T.grid4, T.grid5, T.grid7, T.grid10:
            let s = CGFloat(t == T.grid4 ? 4 : t == T.grid5 ? 5 : t == T.grid7 ? 7 : 10) * mm
            pen(cLine, 0.9)
            gridLines(l, tp, r, b, lod(span, s, 500), 0, 0, 0)
        case T.grid2:
            if span / (2 * mm) <= 500 { pen(cFaint, 0.6); gridLines(l, tp, r, b, 2 * mm, 0, 0, 5) }
            pen(cLine, 0.9); gridLines(l, tp, r, b, lod(span, 10 * mm, 500), 0, 0, 0)
        case T.milli:
            if span / mm <= 500 {
                pen(dark ? 0x1EFFFFFF : 0x44E58C5A, 0.5); gridLines(l, tp, r, b, mm, 0, 0, 5)
            }
            if span / (5 * mm) <= 500 {
                pen(dark ? 0x40FFFFFF : 0x88E58C5A, 0.8); gridLines(l, tp, r, b, 5 * mm, 0, 0, 2)
            }
            pen(dark ? 0x70FFFFFF : 0xCCE58C5A, 1.2); gridLines(l, tp, r, b, lod(span, 10 * mm, 500), 0, 0, 0)
        case T.engineer:
            let fine: ARGB = dark ? 0x2EFFFFFF : 0x7090C4A0, heavy: ARGB = dark ? 0x70FFFFFF : 0xFF86B896
            if span / (4 * mm) <= 500 { pen(fine, 0.6); gridLines(l, tp, r, b, 4 * mm, 0, 0, 5) }
            pen(heavy, 1.0); gridLines(l, tp, r, b, lod(span, 20 * mm, 500), 0, 0, 0)
        case T.boardGrid:
            if span / (10 * mm) <= 500 { pen(cFaint, 0.8); gridLines(l, tp, r, b, 10 * mm, 0, 0, 5) }
            pen(cLine, 1.0); gridLines(l, tp, r, b, lod(span, 50 * mm, 500), 0, 0, 0)
        case T.dots, T.dots3, T.dotsBig:
            let s = CGFloat(t == T.dots ? 5 : t == T.dots3 ? 3 : 10) * mm
            dotsIn(l, tp, r, b, lod(span, s, 400), 0, 0, t == T.dots3 ? 1.15 : 1.6, dotColor)
        case T.isoDots:
            isoDotsIn(l, tp, r, b, lod(span, 5 * mm, 400), 0, 0, 1.5)
        case T.iso:
            pen(cLine, 0.8)
            isoIn(l, tp, r, b, lod(span, 6 * mm, 300))
        case T.hex:
            pen(cLine, 0.9)
            hexIn(l, tp, r, b, lod(span, 5 * mm, 250), 0, 0)
        default: break
        }
        pen(cLine, 1.1)
    }
}
