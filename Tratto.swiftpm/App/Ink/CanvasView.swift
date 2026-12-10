import UIKit

/// Tela dell'editor (porting di CanvasView.java): pagine attaccate in verticale (o in orizzontale), lavagna infinita,
/// zoom e scorrimento, input da Apple Pencil e dito con palm rejection, gomme, lazo, testo, laser, forme, righello.
/// Coordinate "documento": larghezza pagina 1000. Le pagine si disegnano in tessere bitmap (CALayer) per livello di
/// zoom, ridisegnate solo quando cambia Page.version; il tratto in corso sta in uno strato a parte (LiveInkView).
/// L'API per l'editor è descritta in CanvasAPI.md.
final class CanvasView: UIView {

    enum Tool: Int { case pen = 0, highlighter, eraser, lasso, text, laser }
    enum EraserMode: Int { case partial = 0, stroke, highlighter }
    enum FingerMode: Int { case auto = 0, draw, navigate }

    /// Zona di testo di un modello di foglio (Templates.Zone): rettangolo, prima riga e passo delle righe (0 = libera).
    struct TextZone {
        var rect: CGRect
        var lineTop: CGFloat
        var step: CGFloat
        init(rect: CGRect, lineTop: CGFloat = 0, step: CGFloat = 0) { self.rect = rect; self.lineTop = lineTop; self.step = step }
    }

    // MARK: - Documento

    private(set) var note: Note?
    var pages: [Page] { note?.pages ?? [] }
    let history = History()

    static let gap: CGFloat = 28
    var pageTops: [CGFloat] = [], pageLefts: [CGFloat] = []
    var totalH: CGFloat = 0, totalW: CGFloat = Page.width

    // MARK: - Trasformazione (schermo = documento * scale + (tx, ty), in punti)

    private(set) var scale: CGFloat = 1
    private(set) var tx: CGFloat = 0, ty: CGFloat = 0
    private(set) var fitScale: CGFloat = 1
    var laidOut = false
    private var lastSize: CGSize = .zero

    // MARK: - Strumenti (li imposta l'editor)

    var tool: Tool = .pen { didSet { if oldValue != tool { hoverLayer.isHidden = true } } }
    var penColor: ARGB = 0xFF1B1B1F
    var penStyle: UInt8 = Stroke.Style.ballpoint
    var penWidth: CGFloat = 3.2
    var hlColor: ARGB = 0xFFFFD54F
    var hlWidth: CGFloat = 22
    /// Evidenziatore sempre dritto mentre si trascina.
    var hlStraight = false
    var eraserMode: EraserMode = .partial
    /// Grandezza della gomma in punti dello schermo.
    var eraserSize: CGFloat = 18
    var lassoRect = false
    /// Forme automatiche a fine tratto (senza tenere ferma la penna).
    var shapeAuto = false
    var laserColor: ARGB = 0xFFFF3B30
    var textSize: CGFloat = 28
    var textStyle: Int32 = 0
    /// Testo libero: il tocco col testo ignora le zone del modello.
    var textFree = false

    // MARK: - Impostazioni

    var palmRejection = true, gestureUndo = true, haptics = true, autoAddPages = true
    /// Anteprima della punta quando la Pencil è sospesa sul foglio (iPad con hover).
    var hoverPreview = true
    var pressureOn = true
    /// 0 morbida, 1 normale, 2 dura.
    var pressureCurve = 1
    /// Stabilizzazione del tratto 0…100.
    var smoothing = 30
    var shapeHoldMs = 600
    /// Dopo un tratto di gomma l'editor torna alla penna (onEraserDone).
    var eraserReturns = false
    var fingerMode: FingerMode = .auto
    /// Pencil Pro: la rotazione della penna ruota la punta della stilografica.
    var barrelRoll = true
    /// Matita e gesso inclinati ombreggiano di lato.
    var tiltShading = true
    /// Modalità scura delle pagine: inverte la luminosità mantenendo le tinte (le carte scure restano come sono).
    var invertPages = false { didSet { if oldValue != invertPages { invalidateAll() } } }
    /// Nome della nota sopra la prima pagina.
    var showTitle = true { didSet { if oldValue != showTitle { clamp(); transformChanged() } } }
    /// La Pencil è stata vista: da allora (in automatico) il dito scorre soltanto.
    var stylusSeen = false
    /// Spazio in alto coperto dagli strumenti fluttuanti: la prima pagina parte sotto.
    private(set) var topInset: CGFloat = 0

    // MARK: - Collegamenti con l'editor

    /// Sfondo della pagina (modello o PDF) sopra la carta già riempita. rect = zona da disegnare in unità pagina.
    var drawBackground: Renderer.Background? { didSet { invalidateAll() } }
    /// Righe del foglio su cui allineare il testo (prima riga, passo), oppure nil.
    var textGrid: ((Page) -> (top: CGFloat, step: CGFloat)?)?
    /// Zone di testo del modello della pagina.
    var textZones: ((Page) -> [TextZone])?

    var onContentChanged: (() -> Void)?
    var onHistoryChanged: (() -> Void)?
    var onSelectionChanged: ((Bool) -> Void)?
    var onTransformChanged: (() -> Void)?
    var onPageChanged: ((_ current: Int, _ total: Int) -> Void)?
    /// Tocco con lo strumento Testo: casella da modificare (isNew = nuova, non ancora nella pagina).
    var onEditText: ((_ page: Int, _ item: TextItem, _ isNew: Bool) -> Void)?
    /// Riproduzione: tocco su un tratto registrato.
    var onSeek: ((_ recId: Int32, _ timeMs: Int32) -> Void)?
    var onTitleTap: (() -> Void)?
    var onEraserDone: (() -> Void)?
    var onZoomBoxMoved: (() -> Void)?
    /// Pencil Pro: squeeze (punto della punta nella tela, se nota).
    var onSqueeze: ((_ point: CGPoint?) -> Void)?
    /// Pencil 2ª gen / Pro: doppio tocco, con l'azione preferita nelle impostazioni di sistema.
    var onDoubleTap: ((_ preferred: UIPencilPreferredAction, _ point: CGPoint?) -> Void)?
    /// Registrazione in corso: id (o -1) e tempo in ms, per i tratti sincronizzati con l'audio.
    var recordingId: (() -> Int32)?
    var recordingTimeMs: (() -> Int32)?

    // riproduzione audio
    var playback: ((Stroke) -> Bool)? { didSet { if playbackMode { invalidateAll() } } }
    var playbackMode = false { didSet { if oldValue != playbackMode { invalidateAll() } } }

    // MARK: - Viste e strati

    let pagesHost = UIView()
    let liveView = LiveInkView()
    let overlay = UIView()
    let lassoLayer = CAShapeLayer()
    let selFillLayer = CAShapeLayer()
    let selHandlesLayer = CAShapeLayer()
    let laserHost = CALayer()
    let zoomBoxLayer = CAShapeLayer()
    let hoverLayer = CAShapeLayer()
    let titleLabel = UILabel()
    lazy var rulerView = RulerView()

    let images = NoteImages()

    // MARK: - Stato di input e strumenti (usato dalle estensioni)

    enum InputState { case none, draw, nav, sel, ignore, tap, ruler }
    var state: InputState = .none

    // tratto in corso (coordinate della pagina inkPage)
    var inkPage = -1
    var inkTool: Tool = .pen
    var live: Stroke?
    var lastPX: CGFloat = 0, lastPY: CGFloat = 0, smoothP: CGFloat = 0.5, smX: CGFloat = 0, smY: CGFloat = 0
    var unitsPerPx: CGFloat = 1
    var shapeLocked = false
    var shapePts: [CGFloat]?
    var shapeLockX: CGFloat = 0, shapeLockY: CGFloat = 0
    var shapeBounds: CGRect = .zero
    var holdAnchorX: CGFloat = 0, holdAnchorY: CGFloat = 0
    var holdWork: DispatchWorkItem?
    var eraseSnapshot: [Item]?
    var eraseDirty: CGRect = .null
    var erasedSomething = false
    var lastEraseX: CGFloat = 0, lastEraseY: CGFloat = 0
    var lassoPts: [CGPoint] = []
    var lassoX0: CGFloat = 0, lassoY0: CGFloat = 0
    var crossing = false

    // selezione
    var selection: [Item] = []
    var selPage = -1
    enum SelMode { case move, scale, rotate }
    var selMode: SelMode = .move
    var selBefore: [Item]?
    var selStartBounds: CGRect = .zero
    var selDownPX: CGFloat = 0, selDownPY: CGFloat = 0
    static var clipboard: [Item] = []

    // laser
    final class LaserStroke { var pts: [CGPoint] = []; var last: CFTimeInterval = 0; let layers: [CAShapeLayer] = (0..<4).map { _ in CAShapeLayer() } }
    var laser: [LaserStroke] = []

    // righello (coordinate schermo)
    private(set) var rulerOn = false
    var rulerX: CGFloat = 0, rulerY: CGFloat = 0, rulerAngle: CGFloat = 0
    var rulerSnap = 0

    // finestra di zoom
    var zoomBoxOn = false { didSet { updateOverlay() } }
    var zoomPage = 0
    var zoomBox = CGRect(x: 60, y: 120, width: 300, height: 100)
    weak var zoomPad: ZoomPadView?

    // hover
    var hoverPoint: CGPoint?

    // elementi tolti dalle tessere (selezione disegnata a parte)
    var excluded = Set<ObjectIdentifier>()

    // tocchi e inerzia (vedi CanvasView+Input)
    let touchTracking = TouchTracking()
    var flingVelocity: CGPoint = .zero

    // MARK: - Cache delle pagine

    final class Tile {
        let layer = CALayer()
        var rendered = false, stale = true
        var gen = -1, lastUse = 0
    }

    struct TileKey: Hashable { let level: Int, ix: Int, iy: Int }

    final class PageLayer {
        let container = CALayer()
        let fallback = CALayer()
        let join = CALayer()
        var tiles: [TileKey: Tile] = [:]
        var knownVersion = -1
        var fallbackVersion = -1, fallbackGen = -1
        var fallbackReady = false
        var level = Int.min

        init() {
            container.anchorPoint = .zero
            container.masksToBounds = false
            fallback.anchorPoint = .zero
            fallback.contentsGravity = .resize
            container.addSublayer(fallback)
            join.zPosition = 10
            container.addSublayer(join)
        }

        func markStale(_ r: CGRect?, tileUnits: (Int) -> CGFloat) {
            for (k, t) in tiles {
                guard let r else { t.stale = true; continue }
                let tu = tileUnits(k.level)
                let tr = CGRect(x: CGFloat(k.ix) * tu, y: CGFloat(k.iy) * tu, width: tu, height: tu)
                if tr.intersects(r) { t.stale = true }
            }
        }
    }

    var pageLayers: [ObjectIdentifier: PageLayer] = [:]
    var renderGen = 0
    private var frame0 = 0
    static let tilePx = 512
    static let maxTiles = 110
    /// Livello di dettaglio bloccato durante il pizzico (non si rifanno le tessere a ogni movimento).
    var frozenLevel: Int?
    private var link: CADisplayLink?
    var workPending = false

    var screenScale: CGFloat { window?.screen.scale ?? max(1, traitCollection.displayScale) }

    // MARK: - Init

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    deinit { link?.invalidate() }

    private func setup() {
        isMultipleTouchEnabled = true
        backgroundColor = Theme.workspace
        clipsToBounds = true
        for v in [pagesHost, liveView, overlay] {
            v.isUserInteractionEnabled = false
            v.frame = bounds
            v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            addSubview(v)
        }
        pagesHost.backgroundColor = .clear
        liveView.canvas = self
        overlay.backgroundColor = .clear

        let accent = Theme.accent.cgColor
        selFillLayer.fillColor = Theme.accent.withAlphaComponent(0.08).cgColor
        selFillLayer.strokeColor = accent
        selFillLayer.lineWidth = 1.5
        selFillLayer.lineDashPattern = [6, 4]
        selHandlesLayer.fillColor = accent
        selHandlesLayer.strokeColor = accent
        selHandlesLayer.lineWidth = 1.5
        lassoLayer.fillColor = nil
        lassoLayer.strokeColor = accent
        lassoLayer.lineWidth = 1.6
        lassoLayer.lineDashPattern = [5, 4]
        zoomBoxLayer.fillColor = nil
        zoomBoxLayer.strokeColor = Theme.accent.withAlphaComponent(0.8).cgColor
        zoomBoxLayer.lineWidth = 2
        hoverLayer.isHidden = true
        hoverLayer.lineWidth = 1
        for l in [zoomBoxLayer, selFillLayer, selHandlesLayer, lassoLayer] as [CALayer] { overlay.layer.addSublayer(l) }
        overlay.layer.addSublayer(laserHost)
        overlay.layer.addSublayer(hoverLayer)
        titleLabel.font = UIFont.preferredFont(forTextStyle: .title3).withWeight(.medium)
        titleLabel.adjustsFontForContentSizeCategory = true
        titleLabel.textColor = Theme.ink
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.isHidden = true
        overlay.addSubview(titleLabel)

        images.onLoaded = { [weak self] file in self?.imageLoaded(file) }
        setupPencil()
        NotificationCenter.default.addObserver(self, selector: #selector(memoryWarning),
                                               name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
    }

    @objc private func memoryWarning() {
        // via tutte le tessere fuori dallo schermo
        for (_, pl) in pageLayers {
            for (k, t) in pl.tiles where t.lastUse != frame0 { t.layer.removeFromSuperlayer(); pl.tiles[k] = nil }
        }
        images.removeAll()
    }

    // MARK: - Nota

    /// Mostra una nota (note.pages deve essere caricato).
    func setNote(_ n: Note?) {
        cancelInk()
        selection.removeAll(); excluded.removeAll(); selPage = -1
        for (_, pl) in pageLayers { pl.container.removeFromSuperlayer() }
        pageLayers.removeAll()
        liveView.pending.removeAll()
        history.clear()
        note = n
        images.dir = n?.dir
        images.removeAll()
        laidOut = false
        lastSize = .zero
        layoutPages()
        setNeedsLayout()
    }

    // MARK: - Layout delle pagine

    /// Pagine una sotto l'altra attaccate (si scrive di continuo dall'una all'altra); la lavagna non ne ha.
    private var vGap: CGFloat { note?.whiteboard == true ? CanvasView.gap : 0 }

    var horizontalLayout: Bool { note?.horizontal == true && note?.whiteboard != true }

    func layoutPages() {
        guard let note else { return }
        let ps = note.pages ?? []
        let n = ps.count
        pageTops = [CGFloat](repeating: 0, count: n)
        pageLefts = [CGFloat](repeating: 0, count: n)
        if note.horizontal && !note.whiteboard {
            var x: CGFloat = 0, maxH: CGFloat = 0
            for i in 0..<n {
                pageLefts[i] = x
                x += ps[i].w + CanvasView.gap
                maxH = max(maxH, ps[i].h)
            }
            totalW = max(0, x - CanvasView.gap)
            totalH = maxH
        } else {
            var y: CGFloat = 0, maxW: CGFloat = 0
            for i in 0..<n {
                pageTops[i] = y
                y += ps[i].h + vGap
                maxW = max(maxW, ps[i].w)
            }
            totalH = max(0, y - vGap)
            totalW = maxW
        }
        // via le cache delle pagine che non ci sono più
        let ids = Set(ps.map { ObjectIdentifier($0) })
        for (id, pl) in pageLayers where !ids.contains(id) { pl.container.removeFromSuperlayer(); pageLayers[id] = nil }
        note.pageCount = n
        clamp()
        notifyPage()
        layoutPageLayers()
    }

    func pageTop(_ i: Int) -> CGFloat { pageTops[i] }
    func pageLeft(_ i: Int) -> CGFloat { pageLefts[i] }
    var pageCount: Int { pages.count }

    /// Pagina sotto un punto in coordinate documento (la più vicina se nel vuoto).
    func pageAt(_ dx: CGFloat, _ dy: CGFloat) -> Int {
        if !horizontalLayout { return pageAtDocY(dy) }
        var best = 0, bestD = CGFloat.greatestFiniteMagnitude
        for (i, p) in pages.enumerated() {
            if dx >= pageLefts[i] && dx <= pageLefts[i] + p.w { return i }
            let d = min(abs(dx - pageLefts[i]), abs(dx - pageLefts[i] - p.w))
            if d < bestD { bestD = d; best = i }
        }
        return best
    }

    func pageAtDocY(_ dy: CGFloat) -> Int {
        var best = 0, bestD = CGFloat.greatestFiniteMagnitude
        for (i, p) in pages.enumerated() {
            if dy >= pageTops[i] && dy <= pageTops[i] + p.h { return i }
            let d = min(abs(dy - pageTops[i]), abs(dy - pageTops[i] - p.h))
            if d < bestD { bestD = d; best = i }
        }
        return best
    }

    /// Pagina che si sta guardando.
    var currentPage: Int {
        guard note != nil, bounds.height > 0, !pages.isEmpty else { return 0 }
        return pageAt(docX(bounds.width * 0.5), docY(bounds.height * 0.4))
    }

    private var lastNotifiedPage = -1, lastNotifiedTotal = -1

    func notifyPage() {
        guard note != nil else { return }
        let c = currentPage, t = pages.count
        if c != lastNotifiedPage || t != lastNotifiedTotal {
            lastNotifiedPage = c; lastNotifiedTotal = t
            onPageChanged?(c, t)
        }
    }

    // MARK: - Misure

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.size != lastSize && bounds.width > 0 && bounds.height > 0 {
            lastSize = bounds.size
            sizeChanged(bounds.width, bounds.height)
        }
        if rulerOn { rulerView.layoutBand(in: bounds.size) }
    }

    private func sizeChanged(_ w: CGFloat, _ h: CGFloat) {
        let margin: CGFloat = 20
        var newFit = (w - 2 * margin) / Page.width
        if horizontalLayout, let p0 = pages.first { newFit = min(newFit, (h - 2 * margin) / p0.h) }
        if !laidOut {
            fitScale = newFit
            scale = fitScale
            tx = margin
            ty = margin + topInset + titleSpace
            if note?.whiteboard == true, let p = pages.first {
                // lavagna: parti dal centro
                tx = w / 2 - p.w / 2 * scale
                ty = h / 2 - p.h / 2 * scale
            }
            laidOut = note != nil
            applyInitialView(w, h)
            if note?.whiteboard == true { scheduleGrow(0.05) }
        } else {
            let rel = scale / fitScale
            fitScale = newFit
            scale = fitScale * rel
        }
        clamp()
        transformChanged()
    }

    // MARK: - Vista all'apertura

    /// Vista salvata alla chiusura (centroX, centroY, zoom relativo), da applicare alla prima misura.
    private var pendingView: [CGFloat]?

    /// Imposta la vista da ripristinare quando la nota si apre (prima che la tela sia misurata).
    func setInitialView(_ v: [CGFloat]?) {
        pendingView = v
        if laidOut, bounds.width > 0 { applyInitialView(bounds.width, bounds.height); transformChanged() }
    }

    /// Vista attuale: centro dello schermo in coordinate documento e zoom rispetto al 100% (da salvare alla chiusura).
    func viewState() -> [CGFloat]? {
        guard laidOut, bounds.width > 0, scale > 0 else { return nil }
        return [docX(bounds.width / 2), docY(bounds.height / 2), scale / fitScale]
    }

    private func applyInitialView(_ w: CGFloat, _ h: CGFloat) {
        let v = pendingView
        pendingView = nil
        guard let note, !pages.isEmpty else { return }
        if let v, v.count >= 3, !(v[0] + v[1] + v[2]).isNaN {
            let minRel: CGFloat = note.whiteboard ? 0.08 : 0.35
            scale = fitScale * max(minRel, min(6, v[2]))
            tx = w / 2 - v[0] * scale
            ty = h / 2 - v[1] * scale
            clamp()
        }
        // la lavagna è enorme: se lì non c'è niente di scritto, inquadra gli appunti
        if note.whiteboard, let content = contentBounds() {
            let vis = CGRect(x: docX(0), y: docY(0), width: w / scale, height: h / scale)
            if v == nil || !content.intersects(vis) { fitRect(content, w, h) }
        }
    }

    /// Riquadro (coordinate documento) di tutto ciò che è scritto nella nota; nil se è vuota.
    func contentBounds() -> CGRect? {
        var all: CGRect?
        for (i, p) in pages.enumerated() {
            for it in p.items {
                let b = it.bounds
                if b.isNull { continue }
                let r = b.offsetBy(dx: pageLefts[i], dy: pageTops[i])
                all = all?.union(r) ?? r
            }
        }
        return all
    }

    private func fitRect(_ r: CGRect, _ w: CGFloat, _ h: CGFloat) {
        let bw = max(r.width, 50), bh = max(r.height, 50)
        let s = min(w * 0.85 / bw, h * 0.85 / bh)
        let minS = note?.whiteboard == true ? fitScale * 0.08 : fitScale * 0.35
        scale = max(minS, min(fitScale, s))
        tx = w / 2 - r.midX * scale
        ty = h / 2 - r.midY * scale
        clamp()
    }

    /// «Mostra tutti gli appunti»: porta la vista su tutto ciò che è scritto.
    func showAllContent() {
        guard note != nil, bounds.width > 0 else { return }
        guard let content = contentBounds() else { centerWhiteboard(); return }
        stopFling()
        fitRect(content, bounds.width, bounds.height)
        transformChanged()
    }

    /// Zoom rispetto alla pagina a tutta larghezza (100%).
    var zoomPercent: Int { Int((scale / fitScale * 100).rounded()) }

    func pageToScreen(_ page: Int, _ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: tx + (pageLefts[page] + x) * scale, y: ty + (pageTops[page] + y) * scale)
    }

    /// Punto dello schermo (della tela) in coordinate della pagina sotto di esso.
    func screenToPage(_ p: CGPoint) -> (page: Int, point: CGPoint)? {
        guard !pages.isEmpty else { return nil }
        let dx = docX(p.x), dy = docY(p.y)
        let i = pageAt(dx, dy)
        return (i, CGPoint(x: dx - pageLefts[i], y: dy - pageTops[i]))
    }

    func docX(_ sx: CGFloat) -> CGFloat { (sx - tx) / scale }
    func docY(_ sy: CGFloat) -> CGFloat { (sy - ty) / scale }

    func clamp() {
        guard bounds.width > 0, let note else { return }
        let W = bounds.width, H = bounds.height
        let m: CGFloat = 20
        let cw = totalW * scale, ch = totalH * scale
        if note.whiteboard {
            // lavagna: si può andare fino ai bordi, tenendo sempre un po' di tela visibile
            tx = max(W * 0.5 - cw, min(W * 0.5, tx))
            ty = max(H * 0.5 - ch, min(H * 0.5, ty))
            return
        }
        if horizontalLayout {
            if ch + 2 * m <= H { ty = (H - ch) / 2 } else { ty = max(H - ch - m, min(m, ty)) }
            let minTx = min(m, W - cw - W * 0.35)
            tx = max(minTx, min(m, tx))
            return
        }
        if cw + 2 * m <= W { tx = (W - cw) / 2 } else { tx = max(W - cw - m, min(m, tx)) }
        let top = m + topInset + titleSpace
        let minTy = min(top, H - ch - H * 0.35)
        ty = max(minTy, min(top, ty))
    }

    /// Altezza dei pannelli in alto (cambia con lo schermo): se la nota è in cima, resta in cima.
    func setTopInset(_ v: CGFloat) {
        if abs(v - topInset) < 1 { return }
        let atTop = laidOut && note != nil && note?.whiteboard != true && !horizontalLayout && ty >= 20 + topInset + titleSpace - 1
        topInset = v
        if atTop { ty = 20 + topInset + titleSpace }
        clamp()
        transformChanged()
    }

    /// Imposta direttamente la vista (scala assoluta in punti per unità, traslazione in punti).
    func setTransform(scale s: CGFloat, tx x: CGFloat, ty y: CGFloat) {
        scale = s; tx = x; ty = y
        transformChanged()
    }

    func panBy(_ dx: CGFloat, _ dy: CGFloat) { tx += dx; ty += dy; transformChanged() }

    func setScaleInternal(_ s: CGFloat, tx x: CGFloat, ty y: CGFloat) { scale = s; tx = x; ty = y }

    // MARK: - Lavagna senza bordi

    private static let wbChunk: CGFloat = 3000 // multiplo di molti passi di griglia (630 mm)
    private var growWork: DispatchWorkItem?

    func scheduleGrow(_ delay: Double) {
        growWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.growWhiteboard() }
        growWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: w)
    }

    /// Allarga la lavagna in ogni direzione quando la vista si avvicina a un bordo.
    private func growWhiteboard() {
        guard let note, note.whiteboard, let p = pages.first, bounds.width > 0 else { return }
        if state != .none || flingV != .zero || !selection.isEmpty { return }
        let W = bounds.width, H = bounds.height
        let vl = -tx / scale, vt = -ty / scale
        var vr = (W - tx) / scale, vb = (H - ty) / scale
        let mx = min(20000, max(2500, 2.5 * (vr - vl))), my = min(20000, max(2500, 2.5 * (vb - vt)))
        var dx: CGFloat = 0, dy: CGFloat = 0
        if vl < mx { dx = ((mx - vl) / CanvasView.wbChunk).rounded(.up) * CanvasView.wbChunk }
        if vt < my { dy = ((my - vt) / CanvasView.wbChunk).rounded(.up) * CanvasView.wbChunk }
        var grew = false
        if dx > 0 || dy > 0 {
            let m = CGAffineTransform(translationX: dx, y: dy)
            var seen = Set<ObjectIdentifier>()
            for it in p.items + history.collectItems(p) where seen.insert(ObjectIdentifier(it)).inserted {
                it.transform(m, scale: 1)
            }
            shiftTiles(p, dx, dy)
            zoomBox = zoomBox.offsetBy(dx: dx, dy: dy)
            for ls in laser { ls.pts = ls.pts.map { CGPoint(x: $0.x + dx, y: $0.y + dy) } }
            p.w += dx; p.h += dy
            tx -= dx * scale; ty -= dy * scale
            vr += dx; vb += dy
            grew = true
        }
        while vr > p.w - mx { p.w += CanvasView.wbChunk; grew = true }
        while vb > p.h - my { p.h += CanvasView.wbChunk; grew = true }
        if grew {
            p.touch()
            layoutPages()
            transformChanged()
            onContentChanged?()
        }
    }

    // MARK: - Cambi di vista

    func transformChanged() {
        if note?.whiteboard == true { scheduleGrow(0.12) }
        clamp()
        layoutPageLayers()
        updateOverlay()
        liveView.transformChanged()
        zoomPad?.setNeedsDisplay()
        notifyPage()
        onTransformChanged?()
    }

    func scrollToPage(_ i: Int) {
        guard i >= 0, i < pageTops.count else { return }
        stopFling()
        if horizontalLayout { tx = 20 - pageLefts[i] * scale }
        else { ty = 20 + topInset + (i == 0 ? titleSpace : 0) - pageTops[i] * scale }
        transformChanged()
    }

    /// Dopo aver trasformato la nota in lavagna: ricentra la vista.
    func centerWhiteboard() {
        layoutPages()
        scale = fitScale
        if note?.whiteboard == true, let p = pages.first {
            tx = bounds.width / 2 - p.w / 2 * scale
            ty = bounds.height / 2 - p.h / 2 * scale
        }
        invalidateAll()
        transformChanged()
    }

    func zoomReset() {
        let cx = docX(bounds.width / 2), cy = docY(bounds.height / 2)
        scale = fitScale
        tx = bounds.width / 2 - cx * scale
        ty = bounds.height / 2 - cy * scale
        if !(note?.whiteboard ?? false) && !horizontalLayout { tx = 20 }
        transformChanged()
    }

    /// Ricalcola la vista (dopo un cambio di scorrimento orizzontale/verticale o di lavagna).
    func resetView() {
        laidOut = false
        layoutPages()
        lastSize = .zero
        setNeedsLayout()
        layoutIfNeeded()
    }

    // MARK: - Nome della nota in cima

    var titleSpace: CGFloat {
        guard showTitle, let note, !note.whiteboard, !horizontalLayout, !pages.isEmpty else { return 0 }
        return 52
    }

    func titleRect() -> CGRect? {
        if titleSpace == 0 || pages.isEmpty { return nil }
        let top = ty + pageTops[0] * scale
        let l = tx + pageLefts[0] * scale
        return CGRect(x: l, y: top - titleSpace, width: pages[0].w * scale, height: titleSpace)
    }

    // MARK: - Modalità scura

    /// La pagina passa dal filtro della modalità scura (le carte già scure no).
    func inverted(_ p: Page) -> Bool { invertPages && !p.isDark }

    /// Colore come appare davvero sulla pagina corrente (schiarito sulle carte scure, invertito in modalità scura).
    func shownColor(_ c: ARGB) -> ARGB {
        guard !pages.isEmpty else { return c }
        let p = pages[min(currentPage, pages.count - 1)]
        if p.isDark { return Renderer.adaptive(c) }
        return inverted(p) ? (Renderer.invertColor(c) & 0x00FFFFFF) | (c & 0xFF000000) : c
    }

    /// Colore della carta come si vede (per lo sfondo della lavagna e delle pagine in caricamento).
    func shownPaper(_ p: Page) -> ARGB { inverted(p) ? Renderer.invertColor(p.paper) : p.paper }

    // MARK: - Tessere

    func levelScale(_ lv: Int) -> CGFloat { lv == CanvasView.orphanLevel ? 1e-6 : pow(2, CGFloat(lv) / 2) }
    func tileUnits(_ lv: Int) -> CGFloat { CGFloat(CanvasView.tilePx) / levelScale(lv) }

    var currentLevel: Int {
        if let f = frozenLevel { return f }
        let ps = max(0.001, scale * screenScale)
        return max(-16, min(9, Int((2 * log2(ps)).rounded(.up))))
    }

    func pageLayer(_ p: Page) -> PageLayer {
        let id = ObjectIdentifier(p)
        if let pl = pageLayers[id] { return pl }
        let pl = PageLayer()
        pl.knownVersion = p.version
        pageLayers[id] = pl
        pagesHost.layer.addSublayer(pl.container)
        return pl
    }

    /// La lavagna si è allargata in alto o a sinistra: le tessere già pronte si spostano col contenuto e restano
    /// visibili (come livello vecchio) finché non arrivano quelle nuove.
    private func shiftTiles(_ p: Page, _ dx: CGFloat, _ dy: CGFloat) {
        guard let pl = pageLayers[ObjectIdentifier(p)] else { return }
        var moved: [TileKey: Tile] = [:]
        var n = 0
        for (_, t) in pl.tiles {
            t.layer.frame = t.layer.frame.offsetBy(dx: dx, dy: dy)
            t.layer.zPosition = 1
            n += 1
            moved[TileKey(level: CanvasView.orphanLevel, ix: n, iy: Int(frame0))] = t
        }
        pl.tiles = moved
        pl.level = Int.min
    }

    /// Livello finto delle tessere rimaste dopo che la lavagna si è allargata.
    static let orphanLevel = -1000

    /// Tutte le tessere da rifare (cambio di sfondo, modalità scura, riproduzione…), mostrando le vecchie nel frattempo.
    func invalidateAll() {
        renderGen += 1
        for (_, pl) in pageLayers { pl.fallbackGen = -1 }
        layoutPageLayers()
        needsTick()
    }

    /// Una zona di una pagina da ridisegnare (nil = tutta) senza cambiare la versione.
    func invalidate(_ p: Page, _ r: CGRect?) {
        guard let pl = pageLayers[ObjectIdentifier(p)] else { return }
        pl.markStale(r.map { $0.insetBy(dx: -4, dy: -4) }, tileUnits: tileUnits)
        pl.fallbackGen = -1
        needsTick()
    }

    /// Modifica della pagina fatta dalla tela: incrementa la versione e ridisegna solo la zona toccata.
    func pageEdited(_ p: Page, _ r: CGRect?) {
        let pl = pageLayers[ObjectIdentifier(p)]
        let wasCurrent = pl?.knownVersion == p.version
        p.touch()
        guard let pl else { return }
        if wasCurrent, let r, !r.isNull {
            pl.markStale(r.insetBy(dx: -4, dy: -4), tileUnits: tileUnits)
            pl.knownVersion = p.version
        }
        needsTick()
    }

    /// L'editor ha cambiato gli elementi di una pagina (testo nascosto, casella modificata…): la ridisegna.
    func pageContentChanged(_ index: Int) {
        guard index >= 0, index < pages.count else { return }
        pages[index].touch()
        layoutPageLayers()
        needsTick()
    }

    /// Ridisegna tutte le pagine cambiate (da chiamare dopo modifiche fatte fuori dalla tela).
    func refresh() {
        layoutPages()
        needsTick()
    }

    func touchAllPages() { for p in pages { p.touch() }; layoutPageLayers(); needsTick() }

    private func imageLoaded(_ file: String) {
        for p in pages where p.items.contains(where: { ($0 as? ImageItem)?.file == file }) { invalidate(p, nil) }
        liveView.setNeedsDisplay()
    }

    func renderOptions(_ p: Page) -> Renderer.Options {
        var o = Renderer.Options()
        let inv = inverted(p)
        let imgs = images
        o.images = { imgs.get($0, inverted: inv) }
        if playbackMode, let pb = playback { o.faded = pb }
        o.exclude = excluded
        return o
    }

    /// Posiziona i contenitori delle pagine visibili (solo geometria: il disegno lo fa il display link).
    func layoutPageLayers() {
        guard note != nil, bounds.width > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let wb = note?.whiteboard == true
        if wb, let p0 = pages.first { backgroundColor = UIColor(argb: shownPaper(p0)) } else { backgroundColor = Theme.workspace }
        let screen = bounds
        let pre = screen.insetBy(dx: -screen.width * 0.25, dy: -screen.height * 0.25)
        let far = screen.insetBy(dx: -screen.width * 2, dy: -screen.height * 2)
        let lv = currentLevel
        var visible = Set<ObjectIdentifier>()
        let dark = traitCollection.userInterfaceStyle == .dark
        for (i, p) in pages.enumerated() {
            let sr = CGRect(x: tx + pageLefts[i] * scale, y: ty + pageTops[i] * scale, width: p.w * scale, height: p.h * scale)
            let id = ObjectIdentifier(p)
            if !sr.intersects(pre) {
                if let pl = pageLayers[id] {
                    if !sr.intersects(far) { pl.container.removeFromSuperlayer(); pageLayers[id] = nil }
                    else { pl.container.isHidden = true }
                }
                continue
            }
            visible.insert(id)
            let pl = pageLayer(p)
            let c = pl.container
            c.isHidden = false
            c.bounds = CGRect(x: 0, y: 0, width: p.w, height: p.h)
            c.position = sr.origin
            c.transform = CATransform3DMakeScale(scale, scale, 1)
            c.zPosition = CGFloat(i)
            c.backgroundColor = wb ? nil : UIColor(argb: shownPaper(p)).cgColor
            if wb {
                c.shadowOpacity = 0
            } else {
                c.shadowColor = UIColor.black.cgColor
                c.shadowOpacity = dark ? 0.4 : 0.12
                c.shadowRadius = 4 / scale
                c.shadowOffset = CGSize(width: 0, height: 2.5 / scale)
                c.shadowPath = CGPath(rect: c.bounds, transform: nil)
            }
            // linea blu più spessa dove una pagina finisce e comincia la successiva
            let th = max(2, 2.5) / scale
            pl.join.isHidden = wb || horizontalLayout || i == 0
            pl.join.backgroundColor = Theme.accent.cgColor
            pl.join.frame = CGRect(x: 0, y: -th / 2, width: max(p.w, i > 0 ? pages[i - 1].w : p.w), height: th)
            pl.fallback.frame = c.bounds
            pl.fallback.isHidden = wb
            if pl.level != lv {
                pl.level = lv
                for (k, t) in pl.tiles { t.layer.zPosition = k.level == lv ? 2 : 1 }
            }
        }
        for (id, pl) in pageLayers where !visible.contains(id) { pl.container.isHidden = true }
        needsTick()
    }

    /// Disegna le tessere che mancano o sono vecchie, entro il tempo a disposizione. true = resta lavoro.
    func renderPendingTiles() -> Bool {
        guard note != nil, bounds.width > 0, window != nil else { return false }
        frame0 += 1
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let lv = currentLevel
        let s = levelScale(lv), tu = tileUnits(lv)
        let screen = bounds
        let pre = screen.insetBy(dx: -screen.width * 0.25, dy: -screen.height * 0.25)
        let center = CGPoint(x: screen.midX, y: screen.midY)
        let wb = note?.whiteboard == true

        enum Job { case fallback(Page, PageLayer), tile(Page, PageLayer, TileKey, Tile) }
        var jobs: [(Double, Job)] = []
        var neededByPage: [(PageLayer, [TileKey])] = []

        for (i, p) in pages.enumerated() {
            guard let pl = pageLayers[ObjectIdentifier(p)], !pl.container.isHidden else { continue }
            if pl.knownVersion != p.version {
                pl.markStale(nil, tileUnits: tileUnits)
                pl.knownVersion = p.version
            }
            let left = tx + pageLefts[i] * scale, top = ty + pageTops[i] * scale
            let full = CGRect(x: 0, y: 0, width: p.w, height: p.h)
            func toPage(_ r: CGRect) -> CGRect {
                CGRect(x: (r.minX - left) / scale, y: (r.minY - top) / scale, width: r.width / scale, height: r.height / scale)
            }
            let vis = toPage(screen).intersection(full), want = toPage(pre).intersection(full)
            if want.isNull || want.isEmpty { continue }
            // anteprima a bassa risoluzione: si vede subito mentre arrivano le tessere
            if !wb {
                let fresh = pl.fallbackVersion == p.version && pl.fallbackGen == renderGen
                if !pl.fallbackReady { jobs.append((-1, .fallback(p, pl))) }
                else if !fresh { jobs.append((3e9, .fallback(p, pl))) }
            }
            var needed: [TileKey] = []
            let ix0 = Int(floor(want.minX / tu)), ix1 = Int(floor((want.maxX - 0.001) / tu))
            let iy0 = Int(floor(want.minY / tu)), iy1 = Int(floor((want.maxY - 0.001) / tu))
            if ix1 < ix0 || iy1 < iy0 { continue }
            for iy in iy0...iy1 {
                for ix in ix0...ix1 {
                    let key = TileKey(level: lv, ix: ix, iy: iy)
                    let tr = CGRect(x: CGFloat(ix) * tu, y: CGFloat(iy) * tu, width: tu, height: tu)
                    let t: Tile
                    if let e = pl.tiles[key] { t = e } else {
                        t = Tile()
                        t.layer.anchorPoint = .zero
                        t.layer.frame = tr
                        t.layer.contentsGravity = .resize
                        t.layer.zPosition = 2
                        t.layer.isOpaque = false
                        pl.container.insertSublayer(t.layer, below: pl.join)
                        pl.tiles[key] = t
                    }
                    t.lastUse = frame0
                    let onScreen = !vis.isNull && tr.intersects(vis)
                    if onScreen { needed.append(key) }
                    if !t.rendered || t.stale || t.gen != renderGen {
                        let sc = CGPoint(x: left + tr.midX * scale, y: top + tr.midY * scale)
                        var prio = Double(hypot(sc.x - center.x, sc.y - center.y))
                        if t.rendered { prio += 1e6 }
                        if !onScreen { prio += 1e7 }
                        jobs.append((prio, .tile(p, pl, key, t)))
                    }
                }
            }
            neededByPage.append((pl, needed))
        }

        jobs.sort { $0.0 < $1.0 }
        let start = CACurrentMediaTime()
        let budget = state == .draw ? 0.004 : 0.010
        var done = 0, left = 0
        for (_, job) in jobs {
            if done > 0 && CACurrentMediaTime() - start > budget { left += 1; continue }
            switch job {
            case .fallback(let p, let pl):
                let fs = min(1, 700 / max(p.w, p.h))
                let img = Renderer.renderRegion(p, region: CGRect(x: 0, y: 0, width: p.w, height: p.h), pixelScale: fs,
                                                background: drawBackground, renderOptions(p), invert: inverted(p))
                pl.fallback.contents = img
                pl.fallbackReady = true
                pl.fallbackVersion = p.version
                pl.fallbackGen = renderGen
            case .tile(let p, _, let key, let t):
                let ts = levelScale(key.level), tun = tileUnits(key.level)
                let region = CGRect(x: CGFloat(key.ix) * tun, y: CGFloat(key.iy) * tun, width: tun, height: tun)
                t.stale = false
                t.gen = renderGen
                t.layer.contents = Renderer.renderRegion(p, region: region, pixelScale: ts, background: drawBackground,
                                                         renderOptions(p), invert: inverted(p))
                t.rendered = true
            }
            done += 1
        }
        _ = s

        // quando il livello attuale copre lo schermo, via le tessere degli altri livelli
        var total = 0
        for (pl, needed) in neededByPage {
            if needed.allSatisfy({ pl.tiles[$0]?.rendered == true }) {
                for (k, t) in pl.tiles where k.level != lv { t.layer.removeFromSuperlayer(); pl.tiles[k] = nil }
            }
        }
        for (_, pl) in pageLayers { total += pl.tiles.count }
        if total > CanvasView.maxTiles { evictTiles(total - CanvasView.maxTiles) }

        // i tratti appena scritti restano nello strato del tratto finché le tessere non li mostrano
        if !liveView.pending.isEmpty {
            let before = liveView.pending.count
            liveView.pending.removeAll { pend in
                guard let pl = pageLayers[ObjectIdentifier(pend.page)], !pl.container.isHidden else { return true }
                return !pl.tiles.values.contains { $0.lastUse == frame0 && $0.layer.zPosition == 2 && ($0.stale || !$0.rendered || $0.gen != renderGen) }
            }
            if liveView.pending.count != before { liveView.setNeedsDisplay() }
        }
        return left > 0
    }

    private func evictTiles(_ count: Int) {
        var cands: [(Int, PageLayer, TileKey, Tile)] = []
        for (_, pl) in pageLayers {
            for (k, t) in pl.tiles where t.lastUse != frame0 { cands.append((t.lastUse, pl, k, t)) }
        }
        cands.sort { $0.0 < $1.0 }
        for c in cands.prefix(count) { c.3.layer.removeFromSuperlayer(); c.1.tiles[c.2] = nil }
    }

    // MARK: - Display link (tessere, inerzia, laser)

    private final class LinkProxy: NSObject {
        weak var target: CanvasView?
        init(_ t: CanvasView) { target = t }
        @objc func tick(_ l: CADisplayLink) { target?.tick(l) ?? l.invalidate() }
    }

    func needsTick() {
        if link == nil {
            let l = CADisplayLink(target: LinkProxy(self), selector: #selector(LinkProxy.tick(_:)))
            l.add(to: .main, forMode: .common)
            link = l
        }
        link?.isPaused = false
    }

    private func tick(_ l: CADisplayLink) {
        var busy = false
        if stepFling(l.targetTimestamp - l.timestamp) { busy = true }
        if stepLaser() { busy = true }
        if renderPendingTiles() { busy = true }
        if !busy { l.isPaused = true }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { invalidateAll() } else { link?.invalidate(); link = nil }
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if previous?.userInterfaceStyle != traitCollection.userInterfaceStyle {
            titleLabel.textColor = Theme.ink
            layoutPageLayers()
            updateOverlay()
        }
    }

    // MARK: - Strati sopra le pagine

    func updateOverlay() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        // nome della nota
        if let r = titleRect(), r.maxY > 0, r.minY < bounds.height, let note {
            let t = note.title.trimmingCharacters(in: .whitespaces)
            titleLabel.text = t.isEmpty ? "Senza titolo" : t
            titleLabel.isHidden = false
            let x = max(16, r.minX)
            let maxW = max(40, min(r.width, bounds.width - x - 16))
            let h = titleLabel.font.lineHeight + 4
            titleLabel.frame = CGRect(x: x, y: r.maxY - 16 - titleLabel.font.ascender - 2, width: maxW, height: h)
        } else {
            titleLabel.isHidden = true
        }
        // lazo in corso
        if state == .draw && inkTool == .lasso && !lassoPts.isEmpty && inkPage >= 0 {
            let path = CGMutablePath()
            if lassoRect, let last = lassoPts.last {
                let a = pageToScreen(inkPage, lassoX0, lassoY0), b = pageToScreen(inkPage, last.x, last.y)
                path.addRect(CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y)))
            } else {
                for (i, p) in lassoPts.enumerated() {
                    let s = pageToScreen(inkPage, p.x, p.y)
                    if i == 0 { path.move(to: s) } else { path.addLine(to: s) }
                }
            }
            lassoLayer.path = path
            lassoLayer.isHidden = false
        } else {
            lassoLayer.isHidden = true
        }
        // selezione
        if !selection.isEmpty, selPage >= 0 {
            let r = selectionScreenRect()
            selFillLayer.path = CGPath(rect: r, transform: nil)
            let h = CGMutablePath()
            let hr: CGFloat = 7
            h.addEllipse(in: CGRect(x: r.maxX - hr, y: r.maxY - hr, width: 2 * hr, height: 2 * hr))
            if canRotate {
                h.move(to: CGPoint(x: r.midX, y: r.minY))
                h.addLine(to: CGPoint(x: r.midX, y: r.minY - 22 + hr))
                h.addEllipse(in: CGRect(x: r.midX - hr, y: r.minY - 22 - hr, width: 2 * hr, height: 2 * hr))
            }
            selHandlesLayer.path = h
            selFillLayer.isHidden = false
            selHandlesLayer.isHidden = false
        } else {
            selFillLayer.isHidden = true
            selHandlesLayer.isHidden = true
        }
        // finestra di zoom
        if zoomBoxOn, zoomPage < pages.count {
            let a = pageToScreen(zoomPage, zoomBox.minX, zoomBox.minY)
            zoomBoxLayer.path = CGPath(rect: CGRect(x: a.x, y: a.y, width: zoomBox.width * scale, height: zoomBox.height * scale), transform: nil)
            zoomBoxLayer.isHidden = false
        } else {
            zoomBoxLayer.isHidden = true
        }
        drawLaser()
        if rulerOn { rulerView.update(canvas: self) }
    }

    // MARK: - Righello

    func setRuler(_ on: Bool) {
        rulerOn = on
        if on {
            if rulerX == 0 && rulerY == 0 { rulerX = bounds.width / 2; rulerY = bounds.height / 2; rulerAngle = 0 }
            if rulerView.superview == nil { overlay.insertSubview(rulerView, belowSubview: titleLabel) }
            rulerView.isHidden = false
            rulerView.layoutBand(in: bounds.size)
            rulerView.update(canvas: self)
        } else {
            rulerView.isHidden = true
        }
    }

    var rulerHalf: CGFloat { 42 }

    /// Distanza con segno dal centro del righello lungo la sua normale.
    func rulerNormal(_ x: CGFloat, _ y: CGFloat) -> CGFloat {
        let a = rulerAngle * .pi / 180
        return -(x - rulerX) * sin(a) + (y - rulerY) * cos(a)
    }

    func onRuler(_ x: CGFloat, _ y: CGFloat) -> Bool { rulerOn && abs(rulerNormal(x, y)) <= rulerHalf }

    /// Proietta un punto sul bordo del righello (lato rulerSnap).
    func snapToRuler(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        let a = rulerAngle * .pi / 180
        let dx = cos(a), dy = sin(a), nx = -dy, ny = dx
        let t = (x - rulerX) * dx + (y - rulerY) * dy
        let off = CGFloat(rulerSnap) * (rulerHalf + 1.5)
        return CGPoint(x: rulerX + dx * t + nx * off, y: rulerY + dy * t + ny * off)
    }

    // MARK: - Laser

    func drawLaser() {
        let now = CACurrentMediaTime()
        let base = laserColor & 0x00FFFFFF
        var k = laser.count - 1
        while k >= 0 {
            let ls = laser[k]
            let active = state == .draw && inkTool == .laser && k == laser.count - 1
            let fade: CGFloat = active ? 1 : max(0, 1 - CGFloat(max(0, now - ls.last - 0.5)) / 0.45)
            if fade <= 0 || ls.pts.isEmpty {
                ls.layers.forEach { $0.removeFromSuperlayer() }
                laser.remove(at: k)
                k -= 1
                continue
            }
            let path = CGMutablePath()
            for (i, l) in ls.pts.enumerated() {
                let s = CGPoint(x: tx + l.x * scale, y: ty + l.y * scale)
                if i == 0 { path.move(to: s) } else { path.addLine(to: s) }
            }
            if active, let last = ls.pts.last {
                let c = CGPoint(x: tx + last.x * scale, y: ty + last.y * scale)
                path.addEllipse(in: CGRect(x: c.x - 1.75, y: c.y - 1.75, width: 3.5, height: 3.5))
            }
            let specs: [(ARGB, CGFloat, CGFloat)] = [(base, 40, 16), (base, 90, 9), (base, 255, 5), (0x00FFF6F2, 230, 2)]
            for (j, l) in ls.layers.enumerated() {
                if l.superlayer == nil { laserHost.addSublayer(l) }
                l.path = path
                l.fillColor = nil
                l.lineCap = .round
                l.lineJoin = .round
                l.lineWidth = specs[j].2
                let a = ARGB(fade * specs[j].1)
                l.strokeColor = CGColor.argb(specs[j].0 | a << 24)
            }
            k -= 1
        }
    }

    func stepLaser() -> Bool {
        if laser.isEmpty { return false }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        drawLaser()
        CATransaction.commit()
        return !laser.isEmpty
    }

    // MARK: - Pagina per miniature ed esportazione PDF

    /// Disegna una pagina in un contesto (asse y verso il basso) alla scala data, con l'origine della pagina
    /// (o di region, se data) nell'origine del contesto. Per PDF il disegno resta vettoriale.
    /// Le immagini vengono caricate subito dalla cartella della nota.
    static func renderPage(_ page: Page, in ctx: CGContext, scale: CGFloat, note: Note?,
                           background: Renderer.Background?, region: CGRect? = nil, inverted: Bool = false) {
        var cache: [String: CGImage] = [:]
        var o = Renderer.Options()
        let dir = note?.dir
        o.images = { file in
            if let i = cache[file] { return i }
            guard let dir, let img = NoteImages.load(dir.appendingPathComponent(file), maxSize: 2048) else { return nil }
            let out = inverted ? (Renderer.apply(Renderer.imageInvertMatrix, to: img) ?? img) : img
            cache[file] = out
            return out
        }
        o.invertImages = inverted
        ctx.saveGState()
        ctx.scaleBy(x: scale, y: scale)
        if let region { ctx.translateBy(x: -region.minX, y: -region.minY) }
        UIGraphicsPushContext(ctx)
        Renderer.drawPage(ctx, page, region: region, background: background, o)
        UIGraphicsPopContext()
        ctx.restoreGState()
    }

    /// Immagine di una pagina larga pixelWidth pixel (miniature). inverted = come la modalità scura delle pagine.
    /// Per la lavagna region limita alla zona scritta (vedi contentRect(of:)).
    static func pageImage(_ page: Page, note: Note?, pixelWidth: Int, background: Renderer.Background?,
                          region: CGRect? = nil, inverted: Bool = false) -> UIImage? {
        let r = region ?? CGRect(x: 0, y: 0, width: page.w, height: page.h)
        let s = CGFloat(pixelWidth) / max(1, r.width)
        guard let ctx = Renderer.bitmapContext(width: pixelWidth, height: Int((r.height * s).rounded(.up))) else { return nil }
        renderPage(page, in: ctx, scale: s, note: note, background: background, region: r, inverted: inverted)
        guard var img = ctx.makeImage() else { return nil }
        if inverted { img = Renderer.invertedForDarkMode(img) ?? img }
        return UIImage(cgImage: img)
    }

    /// Zona scritta di una pagina (con un margine), nil se vuota. Utile per miniature ed export della lavagna.
    static func contentRect(of page: Page, margin: CGFloat = 40) -> CGRect? {
        var r: CGRect?
        for it in page.items {
            let b = it.bounds
            if b.isNull { continue }
            r = r?.union(b) ?? b
        }
        return r?.insetBy(dx: -margin, dy: -margin).intersection(CGRect(x: 0, y: 0, width: page.w, height: page.h))
    }
}

private extension UIFont {
    func withWeight(_ w: UIFont.Weight) -> UIFont {
        let d = fontDescriptor.addingAttributes([.traits: [UIFontDescriptor.TraitKey.weight: w]])
        return UIFont(descriptor: d, size: pointSize)
    }
}
