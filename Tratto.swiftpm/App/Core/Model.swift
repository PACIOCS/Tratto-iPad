import CoreGraphics
import Foundation

// Modello dei dati: porting 1:1 di Item/Stroke/TextItem/ImageItem/Page/Note di Tratto Android.
// Coordinate in unità pagina (larghezza 1000). I colori sono ARGB a 32 bit come su Android,
// così content.bin e meta.json restano compatibili tra le due app.

typealias ARGB = UInt32

class Item {
    static let typeStroke: UInt8 = 1, typeText: UInt8 = 2, typeImage: UInt8 = 3
    var type: UInt8 { fatalError("abstract") }
    var bounds: CGRect { fatalError("abstract") }
    func copy() -> Item { fatalError("abstract") }
    func restore(from other: Item) { fatalError("abstract") }
    func transform(_ m: CGAffineTransform, scale: CGFloat) { fatalError("abstract") }
}

// MARK: - Tratto

final class Stroke: Item {
    enum Tool { static let pen: UInt8 = 0, highlighter: UInt8 = 1 }
    enum Style {
        static let ballpoint: UInt8 = 0, fountain: UInt8 = 1, brush: UInt8 = 2, marker: UInt8 = 3, pencil: UInt8 = 4,
                   chalk: UInt8 = 5, rainbow: UInt8 = 6, galaxy: UInt8 = 7, glitter: UInt8 = 8, neon: UInt8 = 9
        static let names = ["Biro", "Stilografica", "Pennello", "Pennarello", "Matita", "Gesso",
                            "Arcobaleno", "Galassia", "Glitter", "Neon"]
    }

    var style: UInt8 = Style.ballpoint
    var tool: UInt8 = Tool.pen
    var color: ARGB = 0xFF1B1B1F
    var width: CGFloat = 3
    /// true = spessore costante (forme, evidenziatore).
    var uniform = false
    var recId: Int32 = -1
    var timeMs: Int32 = 0

    /// Punti: x, y e pressione normalizzata 0…1.
    var xs: [CGFloat] = [], ys: [CGFloat] = [], ps: [CGFloat] = []
    var n: Int { xs.count }

    private var cachedPath: CGPath?
    private var cachedBounds: CGRect?

    override var type: UInt8 { Item.typeStroke }

    func add(_ x: CGFloat, _ y: CGFloat, _ p: CGFloat) {
        xs.append(x); ys.append(y); ps.append(p)
        invalidate()
    }

    func clearPoints() { xs.removeAll(); ys.removeAll(); ps.removeAll(); invalidate() }

    func invalidate() { cachedPath = nil; cachedBounds = nil }

    var isUniform: Bool { uniform || tool == Tool.highlighter || style == Style.marker || style == Style.neon }

    func widthAt(_ i: Int) -> CGFloat {
        if isUniform { return width }
        let p = ps[i]
        switch style {
        case Style.fountain:
            let a = max(0, i - 1), b = min(n - 1, i + 1)
            let th = atan2(Double(ys[b] - ys[a]), Double(xs[b] - xs[a]))
            let f = 0.28 + 0.95 * CGFloat(abs(sin(th - .pi / 4)))
            return width * (0.45 + 0.7 * p) * f * 1.2
        case Style.brush:
            let taper = min(1, CGFloat(min(i + 1, n - i)) / 6)
            return width * (0.08 + 1.7 * pow(p, 1.3)) * (0.35 + 0.65 * taper)
        case Style.pencil: return width * (0.5 + 0.7 * p)
        case Style.chalk: return width * (0.75 + 0.45 * p)
        case Style.ballpoint: return width * (0.55 + 0.6 * p)
        default: return width * (0.5 + 0.7 * p)
        }
    }

    /// Ricampiona in modo che la distanza tra punti consecutivi non superi maxGap.
    func densify(_ maxGap: CGFloat) {
        guard n >= 2 else { return }
        var nx: [CGFloat] = [xs[0]], ny: [CGFloat] = [ys[0]], np: [CGFloat] = [ps[0]]
        for i in 1..<n {
            let dx = xs[i] - xs[i - 1], dy = ys[i] - ys[i - 1]
            let d = hypot(dx, dy)
            let steps = Int((d / maxGap).rounded(.up))
            if steps > 1 {
                for k in 1..<steps {
                    let t = CGFloat(k) / CGFloat(steps)
                    nx.append(xs[i - 1] + dx * t); ny.append(ys[i - 1] + dy * t)
                    np.append(ps[i - 1] + (ps[i] - ps[i - 1]) * t)
                }
            }
            nx.append(xs[i]); ny.append(ys[i]); np.append(ps[i])
        }
        xs = nx; ys = ny; ps = np
        invalidate()
    }

    /// Percorso del tratto: linea centrale per i tratti uniformi (da disegnare con stroke),
    /// contorno chiuso a spessore variabile per gli altri (da riempire).
    var path: CGPath {
        if let p = cachedPath { return p }
        let p = isUniform ? centerPath() : outlinePath()
        cachedPath = p
        return p
    }

    private func centerPath() -> CGPath {
        let p = CGMutablePath()
        guard n > 0 else { return p }
        p.move(to: CGPoint(x: xs[0], y: ys[0]))
        if n == 1 { p.addLine(to: CGPoint(x: xs[0] + 0.01, y: ys[0])); return p }
        if uniform && tool == Tool.pen {
            for i in 1..<n { p.addLine(to: CGPoint(x: xs[i], y: ys[i])) }
            return p
        }
        if n > 2 {
            for i in 1..<(n - 1) {
                p.addQuadCurve(to: CGPoint(x: (xs[i] + xs[i + 1]) / 2, y: (ys[i] + ys[i + 1]) / 2),
                               control: CGPoint(x: xs[i], y: ys[i]))
            }
        }
        p.addLine(to: CGPoint(x: xs[n - 1], y: ys[n - 1]))
        return p
    }

    private func outlinePath() -> CGPath {
        let path = CGMutablePath()
        guard n > 0 else { return path }
        if n == 1 {
            let r = widthAt(0) / 2
            path.addEllipse(in: CGRect(x: xs[0] - r, y: ys[0] - r, width: 2 * r, height: 2 * r))
            return path
        }
        var lx = [CGFloat](repeating: 0, count: n), ly = lx, rx = lx, ry = lx
        for i in 0..<n {
            let a = max(0, i - 1), b = min(n - 1, i + 1)
            var tx = xs[b] - xs[a], ty = ys[b] - ys[a]
            var len = hypot(tx, ty)
            if len < 1e-4 { tx = 1; ty = 0; len = 1 }
            let nx = -ty / len, ny = tx / len
            let hw = widthAt(i) / 2
            lx[i] = xs[i] + nx * hw; ly[i] = ys[i] + ny * hw
            rx[i] = xs[i] - nx * hw; ry[i] = ys[i] - ny * hw
        }
        path.move(to: CGPoint(x: lx[0], y: ly[0]))
        if n > 2 {
            for i in 1..<(n - 1) {
                path.addQuadCurve(to: CGPoint(x: (lx[i] + lx[i + 1]) / 2, y: (ly[i] + ly[i + 1]) / 2),
                                  control: CGPoint(x: lx[i], y: ly[i]))
            }
        }
        path.addLine(to: CGPoint(x: lx[n - 1], y: ly[n - 1]))
        Stroke.addCap(path, xs[n - 1], ys[n - 1], lx[n - 1], ly[n - 1], rx[n - 1], ry[n - 1])
        if n > 2 {
            for i in stride(from: n - 2, to: 0, by: -1) {
                path.addQuadCurve(to: CGPoint(x: (rx[i] + rx[i - 1]) / 2, y: (ry[i] + ry[i - 1]) / 2),
                                  control: CGPoint(x: rx[i], y: ry[i]))
            }
        }
        path.addLine(to: CGPoint(x: rx[0], y: ry[0]))
        Stroke.addCap(path, xs[0], ys[0], rx[0], ry[0], lx[0], ly[0])
        path.closeSubpath()
        return path
    }

    private static func addCap(_ p: CGMutablePath, _ cx: CGFloat, _ cy: CGFloat, _ fx: CGFloat, _ fy: CGFloat, _ tx: CGFloat, _ ty: CGFloat) {
        let r = hypot(fx - cx, fy - cy)
        if r < 0.05 { p.addLine(to: CGPoint(x: tx, y: ty)); return }
        let a0 = atan2(fy - cy, fx - cx)
        let steps = 6
        for k in 1...steps {
            let a = a0 - .pi * CGFloat(k) / CGFloat(steps)
            p.addLine(to: CGPoint(x: cx + cos(a) * r, y: cy + sin(a) * r))
        }
    }

    var maxWidth: CGFloat {
        var m: CGFloat = 0
        for i in 0..<n { m = max(m, widthAt(i)) }
        return m
    }

    override var bounds: CGRect {
        if let b = cachedBounds { return b }
        guard n > 0 else { return .null }
        var minX = CGFloat.greatestFiniteMagnitude, minY = minX, maxX = -minX, maxY = -minX
        for i in 0..<n {
            minX = min(minX, xs[i]); maxX = max(maxX, xs[i])
            minY = min(minY, ys[i]); maxY = max(maxY, ys[i])
        }
        let h = maxWidth / 2 + 1
        let r = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY).insetBy(dx: -h, dy: -h)
        cachedBounds = r
        return r
    }

    func copyProps() -> Stroke {
        let s = Stroke()
        s.tool = tool; s.style = style; s.color = color; s.width = width; s.uniform = uniform
        s.recId = recId; s.timeMs = timeMs
        return s
    }

    override func copy() -> Item {
        let s = copyProps()
        s.xs = xs; s.ys = ys; s.ps = ps
        return s
    }

    override func restore(from o: Item) {
        guard let s = o as? Stroke else { return }
        tool = s.tool; style = s.style; color = s.color; width = s.width; uniform = s.uniform
        recId = s.recId; timeMs = s.timeMs
        xs = s.xs; ys = s.ys; ps = s.ps
        invalidate()
    }

    override func transform(_ m: CGAffineTransform, scale: CGFloat) {
        for i in 0..<n {
            let p = CGPoint(x: xs[i], y: ys[i]).applying(m)
            xs[i] = p.x; ys[i] = p.y
        }
        width *= scale
        invalidate()
    }
}

// MARK: - Testo

final class TextItem: Item {
    static let bold: Int32 = 1, italic: Int32 = 2, underline: Int32 = 4, strike: Int32 = 8, highlight: Int32 = 16
    static let runColor: Int32 = 32, runSize: Int32 = 64
    /// Allineamento nei bit 12-13: 0 sinistra, 1 centro, 2 destra. Font nei bit 8-11.
    static let alignShift: Int32 = 12, alignMask: Int32 = 3 << 12, fontMask: Int32 = 0xF00
    static let highlightColor: ARGB = 0x66FFD54A
    static let fontNames = ["Sans", "Serif", "Mono", "Corsivo", "Condensato"]

    struct Run: Equatable {
        /// Indici in unità UTF-16 (come le String Java), kind = una delle costanti di stile o runColor/runSize.
        var start: Int32, end: Int32, kind: Int32
        /// Colore ARGB per runColor, bit di un Float (fattore di grandezza) per runSize.
        var value: Int32
        var factor: CGFloat { CGFloat(Float(bitPattern: UInt32(bitPattern: value))) }
    }

    var x: CGFloat = 0, y: CGFloat = 0, w: CGFloat = 500, size: CGFloat = 28
    var color: ARGB = 0xFF1B1B1F
    var text = ""
    var style: Int32 = 0
    /// Se > 0 il testo segue le righe del foglio con questo passo (unità pagina).
    var lineStep: CGFloat = 0
    var runs: [Run] = []
    var hidden = false
    /// Altezza del testo impaginato, aggiornata da chi lo impagina (renderer/editor). 0 = non ancora misurato.
    var measuredHeight: CGFloat = 0

    var align: Int { Int((style >> TextItem.alignShift) & 3) }
    var font: Int { Int((style >> 8) & 15) }

    override var type: UInt8 { Item.typeText }

    override var bounds: CGRect {
        let est = measuredHeight > 0 ? measuredHeight
            : size * 1.35 * CGFloat(max(1, text.split(separator: "\n", omittingEmptySubsequences: false).count))
        return CGRect(x: x, y: y, width: w, height: max(size * 1.2, est))
    }

    /// Quante righe del foglio servono per una riga di testo di questa grandezza.
    static func linesFor(_ size: CGFloat, _ step: CGFloat) -> Int { max(1, Int((size / (step * 0.78)).rounded(.up))) }

    override func copy() -> Item { let t = TextItem(); t.restore(from: self); return t }

    override func restore(from o: Item) {
        guard let t = o as? TextItem else { return }
        x = t.x; y = t.y; w = t.w; size = t.size; color = t.color; text = t.text; style = t.style
        lineStep = t.lineStep; runs = t.runs; measuredHeight = t.measuredHeight
    }

    override func transform(_ m: CGAffineTransform, scale: CGFloat) {
        let p = CGPoint(x: x, y: y).applying(m)
        x = p.x; y = p.y
        w *= scale; size *= scale; measuredHeight *= scale
        if abs(scale - 1) > 1e-3 { lineStep = 0 }
    }
}

// MARK: - Immagine

final class ImageItem: Item {
    var x: CGFloat = 0, y: CGFloat = 0, w: CGFloat = 0, h: CGFloat = 0
    /// Nome del file nella cartella della nota.
    var file = ""

    override var type: UInt8 { Item.typeImage }
    override var bounds: CGRect { CGRect(x: x, y: y, width: w, height: h) }
    override func copy() -> Item { let i = ImageItem(); i.restore(from: self); return i }
    override func restore(from o: Item) {
        guard let i = o as? ImageItem else { return }
        x = i.x; y = i.y; w = i.w; h = i.h; file = i.file
    }
    override func transform(_ m: CGAffineTransform, scale: CGFloat) {
        let p = CGPoint(x: x, y: y).applying(m)
        x = p.x; y = p.y; w *= scale; h *= scale
    }
}

// MARK: - Pagina

final class Page {
    static let width: CGFloat = 1000
    /// 1 mm in unità pagina (A4 = 210 mm = 1000 unità).
    static let mm: CGFloat = width / 210
    static let sizes: [CGSize] = [
        CGSize(width: 1000, height: 1414), // A4 verticale
        CGSize(width: 1000, height: 707),  // A4 orizzontale
        CGSize(width: 1000, height: 1294), // Letter
        CGSize(width: 1000, height: 1000), // Quadrata
        CGSize(width: 1000, height: 2828)  // Lunga (doppia A4)
    ]
    static let sizeNames = ["A4 verticale", "A4 orizzontale", "Letter", "Quadrata", "Lunga (2×A4)"]

    var w: CGFloat = width, h: CGFloat = 1414
    var template: Int32 = TemplateID.lines
    var paper: ARGB = 0xFFFFFFFF
    /// Indice della pagina del PDF sorgente usata come sfondo, -1 se nessuna.
    var pdfIndex: Int32 = -1
    var items: [Item] = []
    /// Incrementato ad ogni modifica, per sapere quando ridisegnare la cache.
    private(set) var version = 0

    func touch() { version += 1 }

    var isDark: Bool { PaperColor.isDark(paper) }

    func blankLike() -> Page {
        let p = Page()
        p.w = w; p.h = h; p.template = template; p.paper = paper
        return p
    }

    func deepCopy() -> Page {
        let p = blankLike()
        p.pdfIndex = pdfIndex
        p.items = items.map { $0.copy() }
        return p
    }
}

// MARK: - Nota

final class Note {
    struct Recording {
        var id: Int
        var file: String
        var durationMs: Int64
        var created: Int64
    }

    static let whiteboardSize: CGFloat = 6000

    var id = ""
    var title = "Senza titolo"
    /// Id della cartella che contiene la nota ("" = nessuna).
    var subject = ""
    var created: Int64 = 0, modified: Int64 = 0
    /// Modello, carta e formato per le nuove pagine.
    var template: Int32 = TemplateID.lines
    var paper: ARGB = 0xFFFFFFFF
    var sizeIndex = 0
    var hasPdf = false
    /// Lavagna infinita: una sola pagina enorme che si allarga mentre scrivi.
    var whiteboard = false
    /// Scorrimento delle pagine: false = verticale, true = orizzontale.
    var horizontal = false
    var pageCount = 0
    var nextRecId = 1
    var recordings: [Recording] = []

    /// Caricate solo nell'editor.
    var pages: [Page]?

    var dir: URL = URL(fileURLWithPath: "/")

    func file(_ name: String) -> URL { dir.appendingPathComponent(name) }

    func recording(_ id: Int) -> Recording? { recordings.first { $0.id == id } }

    func newPage() -> Page {
        let p = Page()
        p.template = template; p.paper = paper
        if whiteboard {
            p.w = Note.whiteboardSize; p.h = Note.whiteboardSize
        } else {
            let s = Page.sizes[min(max(sizeIndex, 0), Page.sizes.count - 1)]
            p.w = s.width; p.h = s.height
        }
        return p
    }
}

// MARK: - Cartella (Subject su Android)

final class Folder: Identifiable {
    var id = ""
    var name = ""
    var color: ARGB = 0xFF3A6EA5
    /// Id della cartella madre, "" = primo livello.
    var parent = ""
    var collapsed = false
    var order = 0
}

// MARK: - Utilità colori ARGB

enum PaperColor {
    /// Stessa soglia di Templates.isDark su Android.
    static func isDark(_ c: ARGB) -> Bool {
        let r = Double((c >> 16) & 0xFF), g = Double((c >> 8) & 0xFF), b = Double(c & 0xFF)
        return Int(0.299 * r + 0.587 * g + 0.114 * b) < 110
    }
}

extension CGColor {
    static func argb(_ c: ARGB) -> CGColor {
        CGColor(srgbRed: CGFloat((c >> 16) & 0xFF) / 255, green: CGFloat((c >> 8) & 0xFF) / 255,
                blue: CGFloat(c & 0xFF) / 255, alpha: CGFloat((c >> 24) & 0xFF) / 255)
    }
}
