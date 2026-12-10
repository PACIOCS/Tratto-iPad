import UIKit

/// Strato del tratto in corso, sopra le tessere delle pagine: si ridisegna solo la zona dell'ultimo pezzo,
/// così l'inchiostro arriva sotto la punta senza ridisegnare la pagina. Mostra anche la selezione (tolta dalle
/// tessere mentre si sposta) e i tratti appena scritti finché le tessere non li hanno.
final class LiveInkView: UIView {
    weak var canvas: CanvasView?
    /// Elementi già nella pagina ma non ancora nelle tessere.
    var pending: [(page: Page, items: [Item])] = []

    // tratto in corso: i pezzi già chiusi non si ricalcolano a ogni movimento (con tratti lunghi
    // ricostruire tutto il contorno faceva restare indietro l'inchiostro rispetto alla penna)
    private static let chunk = 40
    private var chunks: [Stroke] = []
    private weak var chunksOf: Stroke?
    private var chunkEnd = 0
    private var lastDirty: CGRect = .null

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        clearsContextBeforeDrawing = true
    }

    required init?(coder: NSCoder) { fatalError() }

    private var hasContent: Bool {
        guard let cv = canvas else { return false }
        return !pending.isEmpty || !cv.selection.isEmpty || cv.live != nil
    }

    func transformChanged() { if hasContent || !lastDirty.isNull { setNeedsDisplay(); lastDirty = .null } }

    /// Il tratto in corso è cambiato: ridisegna la zona degli ultimi punti (full = tutto).
    func inkChanged(full: Bool = false) {
        guard let cv = canvas else { return }
        guard !full, let s = cv.live, cv.inkPage >= 0, cv.inkPage < cv.pages.count, s.n > 0,
              !cv.shapeLocked, !(s.tool == Stroke.Tool.highlighter && cv.hlStraight) else {
            setNeedsDisplay()
            lastDirty = .null
            return
        }
        var r = CGRect.null
        let from = max(0, s.n - 9)
        for i in from..<s.n { r = r.union(CGRect(origin: cv.pageToScreen(cv.inkPage, s.xs[i], s.ys[i]), size: .zero)) }
        if let t = cv.tt.tail { r = r.union(CGRect(origin: cv.pageToScreen(cv.inkPage, t.x, t.y), size: .zero)) }
        for p in cv.tt.predicted { r = r.union(CGRect(origin: cv.pageToScreen(cv.inkPage, p.x, p.y), size: .zero)) }
        let m = (s.isUniform ? s.width : s.maxWidth) * cv.scale * (s.style == Stroke.Style.neon ? 3 : 1.6) + 6
        r = r.insetBy(dx: -m, dy: -m)
        setNeedsDisplay(r.union(lastDirty))
        lastDirty = r
    }

    override func draw(_ rect: CGRect) {
        guard let cv = canvas, let c = UIGraphicsGetCurrentContext() else { return }
        let pages = cv.pages
        for pend in pending {
            guard let i = pages.firstIndex(where: { $0 === pend.page }) else { continue }
            drawItems(c, cv, i, pend.items)
        }
        if !cv.selection.isEmpty, cv.selPage >= 0, cv.selPage < pages.count {
            drawItems(c, cv, cv.selPage, cv.selection)
        }
        if let s = cv.live, cv.inkPage >= 0, cv.inkPage < pages.count, s.n > 0 {
            inPage(c, cv, cv.inkPage) { o in drawLive(c, cv, s, o) }
        } else {
            chunks.removeAll(); chunkEnd = 0; chunksOf = nil
        }
    }

    private func inPage(_ c: CGContext, _ cv: CanvasView, _ i: Int, _ body: (Renderer.Options) -> Void) {
        let p = cv.pages[i]
        c.saveGState()
        let o0 = cv.pageToScreen(i, 0, 0)
        c.translateBy(x: o0.x, y: o0.y)
        c.scaleBy(x: cv.scale, y: cv.scale)
        if cv.note?.whiteboard != true { c.clip(to: CGRect(x: 0, y: 0, width: p.w, height: p.h)) }
        var o = Renderer.Options()
        o.darkPaper = p.isDark
        o.invertColors = cv.inverted(p)
        let imgs = cv.images
        o.images = { imgs.get($0) }
        if cv.playbackMode, let pb = cv.playback { o.faded = pb }
        body(o)
        c.restoreGState()
    }

    private func drawItems(_ c: CGContext, _ cv: CanvasView, _ i: Int, _ items: [Item]) {
        inPage(c, cv, i) { o in
            for it in items {
                if let s = it as? Stroke, s.tool == Stroke.Tool.highlighter { Renderer.drawStroke(c, s, alpha: o.faded?(s) == true ? 0.15 : 1, o) }
            }
            for it in items {
                if let s = it as? Stroke {
                    if s.tool != Stroke.Tool.highlighter { Renderer.drawStroke(c, s, alpha: o.faded?(s) == true ? 0.15 : 1, o) }
                } else if let t = it as? TextItem {
                    Renderer.drawText(c, t, o)
                } else if let im = it as? ImageItem {
                    Renderer.drawImage(c, im, o)
                }
            }
        }
    }

    private static func chunkable(_ s: Stroke) -> Bool {
        s.tool == Stroke.Tool.pen && (s.color >> 24) == 0xFF
            && s.style != Stroke.Style.neon && s.style != Stroke.Style.glitter && s.style != Stroke.Style.galaxy
    }

    private static func sub(_ s: Stroke, _ from: Int, _ to: Int) -> Stroke {
        let k = s.copyProps()
        k.xs = Array(s.xs[from...to]); k.ys = Array(s.ys[from...to]); k.ps = Array(s.ps[from...to])
        return k
    }

    /// Tratto in corso: pezzi chiusi in cache + coda, poi il prolungamento fino alla punta della penna.
    private func drawLive(_ c: CGContext, _ cv: CanvasView, _ s: Stroke, _ o: Renderer.Options) {
        let can = LiveInkView.chunkable(s) && !cv.shapeLocked
        if chunksOf !== s || !can { chunks.removeAll(); chunkEnd = 0; chunksOf = s }
        if !can {
            Renderer.drawStroke(c, s, o)
        } else {
            while s.n - chunkEnd > LiveInkView.chunk + 4 {
                let from = max(0, chunkEnd - 2), to = chunkEnd + LiveInkView.chunk
                chunks.append(LiveInkView.sub(s, from, to))
                chunkEnd = to
            }
            let clip = c.boundingBoxOfClipPath
            for k in chunks where k.bounds.insetBy(dx: -k.width, dy: -k.width).intersects(clip) { Renderer.drawStroke(c, k, o) }
            Renderer.drawStroke(c, chunkEnd == 0 ? s : LiveInkView.sub(s, max(0, chunkEnd - 2), s.n - 1), o)
        }
        // dall'ultimo punto alla punta vera e ai punti previsti: l'inchiostro sta sotto la penna
        guard s.tool == Stroke.Tool.pen, !cv.shapeLocked, cv.tt.tail != nil || !cv.tt.predicted.isEmpty else { return }
        let path = CGMutablePath()
        path.move(to: CGPoint(x: s.xs[s.n - 1], y: s.ys[s.n - 1]))
        if let t = cv.tt.tail { path.addLine(to: t) }
        for p in cv.tt.predicted { path.addLine(to: p) }
        c.addPath(path)
        c.setLineCap(.round)
        c.setLineJoin(.round)
        c.setLineWidth(max(0.5, s.isUniform ? s.width : s.widthAt(s.n - 1)))
        c.setStrokeColor(CGColor.argb(Renderer.ink(s.color, o)))
        c.strokePath()
    }
}

// MARK: - Righello

/// Righello sopra la tela: si sposta con un dito e si ruota con due, si aggancia ogni 45°,
/// mostra centimetri, millimetri e angolo in scala con lo zoom. Si muove senza ridisegnarsi.
final class RulerView: UIView {
    private var L: CGFloat = 1000
    private var pxMm: CGFloat = 0
    private let angleLabel = UILabel()
    private let half: CGFloat = 42

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        angleLabel.font = .systemFont(ofSize: 13, weight: .medium)
        angleLabel.textAlignment = .center
        angleLabel.layer.cornerRadius = 11
        angleLabel.layer.masksToBounds = true
        addSubview(angleLabel)
    }

    required init?(coder: NSCoder) { fatalError() }

    func layoutBand(in size: CGSize) {
        let nl = hypot(size.width, size.height)
        if abs(nl - L) < 1 && bounds.width > 0 { return }
        L = nl
        let t = transform
        transform = .identity
        bounds = CGRect(x: -L, y: -half, width: 2 * L, height: 2 * half)
        transform = t
        setNeedsDisplay()
    }

    func update(canvas cv: CanvasView) {
        center = CGPoint(x: cv.rulerX, y: cv.rulerY)
        transform = CGAffineTransform(rotationAngle: cv.rulerAngle * .pi / 180)
        let np = Page.mm * cv.scale
        if abs(np - pxMm) > 0.0001 { pxMm = np; setNeedsDisplay() }
        let deg = Int((cv.rulerAngle.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360).rounded()) % 360
        angleLabel.text = "\(deg)°"
        let dark = traitCollection.userInterfaceStyle == .dark
        angleLabel.backgroundColor = Theme.accent
        angleLabel.textColor = dark ? UIColor(argb: 0xFF0E0E10) : .white
        let tw = (angleLabel.text! as NSString).size(withAttributes: [.font: angleLabel.font!]).width + 16
        angleLabel.frame = CGRect(x: -tw / 2, y: 4, width: tw, height: 22)
    }

    override func draw(_ rect: CGRect) {
        guard let c = UIGraphicsGetCurrentContext(), pxMm > 0 else { return }
        let dark = traitCollection.userInterfaceStyle == .dark
        c.setFillColor(CGColor.argb(dark ? 0xE62A2B30 : 0xE6F6F5F1))
        c.fill(CGRect(x: -L, y: -half, width: 2 * L, height: 2 * half))
        c.setStrokeColor(CGColor.argb(dark ? 0x66FFFFFF : 0x55000000))
        c.setLineWidth(1.2)
        c.strokeLineSegments(between: [CGPoint(x: -L, y: -half), CGPoint(x: L, y: -half), CGPoint(x: -L, y: half), CGPoint(x: L, y: half)])
        // tacche in millimetri della pagina
        let every = pxMm >= 5 ? 1 : pxMm * 5 >= 5 ? 5 : 10
        let maxMm = Int(L / pxMm) + 1
        var segs: [CGPoint] = []
        let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 10),
                                                    .foregroundColor: UIColor(argb: dark ? 0xCCFFFFFF : 0xCC000000)]
        UIGraphicsPushContext(c)
        var mm = -maxMm - ((-maxMm) % every + every) % every
        while mm <= maxMm {
            let x = CGFloat(mm) * pxMm
            if x >= rect.minX - 20 && x <= rect.maxX + 20 {
                let len: CGFloat = mm % 10 == 0 ? 14 : mm % 5 == 0 ? 9 : 5
                segs += [CGPoint(x: x, y: -half), CGPoint(x: x, y: -half + len), CGPoint(x: x, y: half), CGPoint(x: x, y: half - len)]
                if mm % 10 == 0 && pxMm * 10 > 22 {
                    let s = "\(abs(mm / 10))" as NSString
                    let sz = s.size(withAttributes: attrs)
                    s.draw(at: CGPoint(x: x - sz.width / 2, y: -half + 16), withAttributes: attrs)
                }
            }
            mm += every
        }
        UIGraphicsPopContext()
        c.strokeLineSegments(between: segs)
    }
}
