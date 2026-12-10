import UIKit

/// Finestra di zoom (porting di ZoomPadView.java): mostra ingrandita la zona CanvasView.zoomBox e permette di
/// scriverci. Quando si scrive oltre la linea guida, il riquadro avanza da solo.
final class ZoomPadView: UIView {
    private weak var cv: CanvasView?
    var autoAdvance = true { didSet { setNeedsDisplay() } }
    private weak var activeTouch: UITouch?
    private var lastX: CGFloat = 0
    private var cache: CGImage?
    private var cacheKey = ""
    private var lastSize: CGSize = .zero

    var isDrawing: Bool { activeTouch != nil }

    init(canvas: CanvasView) {
        cv = canvas
        super.init(frame: .zero)
        canvas.zoomPad = self
        backgroundColor = Theme.workspace
        isMultipleTouchEnabled = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != lastSize { lastSize = bounds.size; fitAspect() }
    }

    /// Il riquadro prende le proporzioni della finestra.
    func fitAspect() {
        guard let cv, bounds.width > 0 else { return }
        var b = cv.zoomBox
        b.size.height = b.width * bounds.height / bounds.width
        cv.zoomBox = b
        clampBox()
        changed()
    }

    /// Larghezza della zona ingrandita in unità pagina (120…800).
    func setZoomWidth(_ units: CGFloat) {
        guard let cv else { return }
        cv.zoomBox.size.width = max(120, min(800, units))
        fitAspect()
    }

    private var page: Page? {
        guard let cv, !cv.pages.isEmpty else { return nil }
        return cv.pages[min(cv.zoomPage, cv.pages.count - 1)]
    }

    private func clampBox() {
        guard let cv, let p = page else { return }
        var b = cv.zoomBox
        if b.minX < 0 { b.origin.x = 0 }
        if b.maxX > p.w { b.origin.x = p.w - b.width }
        if b.minY < 0 { b.origin.y = 0 }
        if b.maxY > p.h { b.origin.y = max(0, p.h - b.height) }
        cv.zoomBox = b
    }

    /// Avanza verso destra; a fine riga va a capo.
    func advance() {
        guard let cv, let p = page else { return }
        let b = cv.zoomBox
        let step = b.width * 0.62
        if b.maxX + 1 >= p.w - 2 { newLine(); return }
        cv.zoomBox = b.offsetBy(dx: min(step, p.w - b.maxX), dy: 0)
        clampBox()
        changed()
    }

    func newLine() {
        guard let cv, let p = page else { return }
        let b = cv.zoomBox
        let margin: CGFloat = 30
        let w = b.width, h = b.height
        var ny = b.minY + h * 0.9
        if ny + h > p.h {
            if cv.zoomPage < cv.pageCount - 1 {
                cv.zoomPage += 1
                ny = 60
                cv.scrollToPage(cv.zoomPage)
            } else { ny = p.h - h }
        }
        cv.zoomBox = CGRect(x: margin, y: ny, width: w, height: h)
        clampBox()
        changed()
    }

    func back() {
        guard let cv else { return }
        cv.zoomBox = cv.zoomBox.offsetBy(dx: -cv.zoomBox.width * 0.62, dy: 0)
        clampBox()
        changed()
    }

    func moveVertical(_ dir: CGFloat) {
        guard let cv else { return }
        cv.zoomBox = cv.zoomBox.offsetBy(dx: 0, dy: dir * cv.zoomBox.height * 0.5)
        clampBox()
        changed()
    }

    /// La tela ha spostato il riquadro (tocco col dito).
    func boxMoved() { fitAspect() }

    private func changed() {
        setNeedsDisplay()
        cv?.updateOverlay()
    }

    override func draw(_ rect: CGRect) {
        guard let cv, let p = page, let c = UIGraphicsGetCurrentContext(), bounds.width > 0 else { return }
        let b = cv.zoomBox
        let s = bounds.width / b.width
        let pi = min(cv.zoomPage, cv.pages.count - 1)
        // fondo della pagina in cache: si rifà solo se cambia la pagina o il riquadro
        let key = "\(ObjectIdentifier(p).hashValue)|\(p.version)|\(b)|\(bounds.size)|\(cv.renderGen)|\(cv.inverted(p))|\(cv.excluded.count)"
        if key != cacheKey || cache == nil {
            var o = cv.renderOptions(p)
            o.exclude = cv.excluded
            cache = Renderer.renderRegion(p, region: b, pixelScale: s * (window?.screen.scale ?? 2), background: cv.drawBackground,
                                          o, invert: cv.inverted(p))
            cacheKey = key
        }
        if let img = cache {
            UIImage(cgImage: img).draw(in: CGRect(x: 0, y: 0, width: b.width * s, height: b.height * s))
        }
        // tratto in corso e selezione, sopra
        c.saveGState()
        c.scaleBy(x: s, y: s)
        c.translateBy(x: -b.minX, y: -b.minY)
        c.clip(to: CGRect(x: 0, y: 0, width: p.w, height: p.h))
        var o = Renderer.Options()
        o.darkPaper = p.isDark
        o.invertColors = cv.inverted(p)
        let imgs = cv.images
        o.images = { imgs.get($0) }
        for pend in cv.liveView.pending where pend.page === p {
            for it in pend.items { if let st = it as? Stroke { Renderer.drawStroke(c, st, o) } }
        }
        if cv.selPage == pi {
            for it in cv.selection {
                if let st = it as? Stroke { Renderer.drawStroke(c, st, o) }
                else if let t = it as? TextItem { Renderer.drawText(c, t, o) }
                else if let im = it as? ImageItem { Renderer.drawImage(c, im, o) }
            }
        }
        if let live = cv.live, cv.inkPage == pi { Renderer.drawStroke(c, live, o) }
        c.restoreGState()
        if autoAdvance {
            let gx = bounds.width * 0.8
            c.setStrokeColor(CGColor.argb(0x662F5D8A))
            c.setLineWidth(1.5)
            c.setLineDash(phase: 0, lengths: [6, 5])
            c.strokeLineSegments(between: [CGPoint(x: gx, y: 0), CGPoint(x: gx, y: bounds.height)])
        }
    }

    private func px(_ x: CGFloat) -> CGFloat { (cv?.zoomBox.minX ?? 0) + x * (cv?.zoomBox.width ?? 1) / max(1, bounds.width) }
    private func py(_ y: CGFloat) -> CGFloat { (cv?.zoomBox.minY ?? 0) + y * (cv?.zoomBox.height ?? 1) / max(1, bounds.height) }

    private func toolFor() -> CanvasView.Tool {
        guard let t = cv?.tool else { return .pen }
        return t == .pen || t == .highlighter || t == .eraser ? t : .pen
    }

    private func pressure(_ t: UITouch) -> CGFloat {
        guard let cv, t.type == .pencil, cv.pressureOn else { return 0.5 }
        return max(0.02, min(1, t.force / max(1, t.maximumPossibleForce * 0.55)))
    }

    private func loc(_ t: UITouch) -> CGPoint { t.type == .pencil ? t.preciseLocation(in: self) : t.location(in: self) }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let cv, cv.note != nil, activeTouch == nil, let t = touches.first else { return }
        let stylus = t.type == .pencil
        if stylus { cv.stylusSeen = true }
        let fingerOk = cv.fingerMode == .draw || (cv.fingerMode == .auto && !cv.stylusSeen)
        if !stylus && !fingerOk { return }
        activeTouch = t
        let p = loc(t)
        cv.inkBegin(min(cv.zoomPage, cv.pageCount - 1), px(p.x), py(p.y), pressure(t), toolFor(), cv.zoomBox.width / max(1, bounds.width))
        lastX = p.x
        setNeedsDisplay()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let cv, let t = activeTouch, touches.contains(t) else { return }
        for c in event?.coalescedTouches(for: t) ?? [t] {
            let p = loc(c)
            cv.inkMove(px(p.x), py(p.y), pressure(c))
        }
        lastX = loc(t).x
        setNeedsDisplay()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let cv, let t = activeTouch, touches.contains(t) else { return }
        activeTouch = nil
        cv.inkEnd()
        if autoAdvance && lastX > bounds.width * 0.8 { advance() }
        setNeedsDisplay()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let cv, let t = activeTouch, touches.contains(t) else { return }
        activeTouch = nil
        cv.inkCancel()
        setNeedsDisplay()
    }
}
