import UIKit

/// Stato dei tocchi in corso (i campi di MotionEvent che su Android arrivano con l'evento).
final class TouchTracking {
    /// Tocchi appoggiati sulla tela, in ordine di arrivo (dita e Pencil).
    var down: [UITouch] = []
    weak var drawTouch: UITouch?
    var drawIsStylus = false
    var downPt: CGPoint = .zero
    var downTime: TimeInterval = 0
    var maxPointers = 0
    var multiDownTime: TimeInterval = 0
    var multiMoved = false
    var titleTap = false
    // navigazione
    var navLast: CGPoint = .zero
    var pinchStartDist: CGFloat = 0, pinchStartScale: CGFloat = 1
    var pinchDoc: CGPoint = .zero
    var zoomLocked = false
    var samples: [(TimeInterval, CGPoint)] = []
    // palm rejection
    var lastStylusTime: TimeInterval = 0
    /// Vista al momento del tocco: se la penna arriva mentre il palmo sta già scorrendo, si torna qui.
    var downTx: CGFloat = 0, downTy: CGFloat = 0, downScale: CGFloat = 1
    // righello
    var rulerRotating = false
    var rStart: CGPoint = .zero, rStartAngle: CGFloat = 0, rFingerAngle: CGFloat = 0, rMid: CGPoint = .zero
    // pressione: Pencil USB-C (forza costante) → spessore dalla velocità
    var forceMin: CGFloat = .greatestFiniteMagnitude, forceMax: CGFloat = 0
    var lastSamplePt: CGPoint?
    var lastSampleTime: TimeInterval = 0
    // punta vera e punti previsti (coordinate della pagina del tratto)
    var tail: CGPoint?
    var predicted: [CGPoint] = []
    var feedback: AnyObject?
}

extension CanvasView: UIPencilInteractionDelegate {

    /// La Pencil scrive con pressione (vista variare in un tratto); nil = non ancora noto.
    static var pencilHasPressure: Bool?

    var tt: TouchTracking { touchTracking }

    // MARK: - Pencil: doppio tocco, squeeze, hover

    func setupPencil() {
        let pi = UIPencilInteraction()
        pi.delegate = self
        addInteraction(pi)
        let hover = UIHoverGestureRecognizer(target: self, action: #selector(onHover(_:)))
        addGestureRecognizer(hover)
    }

    /// Azione preferita per il doppio tocco nelle impostazioni di sistema.
    static var preferredTapAction: UIPencilPreferredAction { UIPencilInteraction.preferredTapAction }

    /// Pencil Pro: azione preferita per lo squeeze nelle impostazioni di sistema.
    @available(iOS 17.5, *)
    static var preferredSqueezeAction: UIPencilPreferredAction { UIPencilInteraction.preferredSqueezeAction }

    /// Il sistema chiede di scrivere solo con la Pencil (Impostazioni › Apple Pencil).
    static var prefersPencilOnlyDrawing: Bool { UIPencilInteraction.prefersPencilOnlyDrawing }

    func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
        if #available(iOS 17.5, *) { return } // arriva didReceiveTap
        onDoubleTap?(UIPencilInteraction.preferredTapAction, hoverPoint)
    }

    @available(iOS 17.5, *)
    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
        onDoubleTap?(UIPencilInteraction.preferredTapAction, tap.hoverPose?.location ?? hoverPoint)
    }

    @available(iOS 17.5, *)
    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
        guard squeeze.phase == .ended else { return }
        onSqueeze?(squeeze.hoverPose?.location ?? hoverPoint)
    }

    @objc func onHover(_ g: UIHoverGestureRecognizer) {
        var isPencil = false
        if #available(iOS 16.1, *) { isPencil = g.zOffset > 0 }
        guard isPencil else { hideHover(); return }
        switch g.state {
        case .began, .changed:
            // la penna vicina serve al palm rejection e all'anteprima della punta (senza ridisegnare la pagina)
            stylusSeen = true
            tt.lastStylusTime = CACurrentMediaTime()
            let p = g.location(in: self)
            hoverPoint = p
            var roll: CGFloat?
            if #available(iOS 17.5, *) { roll = g.rollAngle }
            showHover(at: p, roll: roll)
        default:
            hideHover()
        }
    }

    func hideHover() {
        hoverPoint = nil
        CATransaction.begin(); CATransaction.setDisableActions(true)
        hoverLayer.isHidden = true
        CATransaction.commit()
    }

    private func showHover(at p: CGPoint, roll: CGFloat?) {
        guard hoverPreview, state == .none || state == .ignore, note != nil, !pages.isEmpty else { hideHover(); return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let path: CGPath
        hoverLayer.lineWidth = 1
        switch tool {
        case .pen:
            let d = max(3, penWidth * scale)
            path = CGPath(ellipseIn: CGRect(x: p.x - d / 2, y: p.y - d / 2, width: d, height: d), transform: nil)
            hoverLayer.fillColor = CGColor.argb(Renderer.withAlpha(shownColor(penColor), 0.85))
            hoverLayer.strokeColor = UIColor(white: 0.5, alpha: 0.6).cgColor
        case .highlighter:
            let w = max(4, hlWidth * scale)
            var m = CGAffineTransform(translationX: p.x, y: p.y)
            if let roll, barrelRoll { m = m.rotated(by: -roll) }
            path = CGPath(rect: CGRect(x: -w * 0.18, y: -w / 2, width: w * 0.36, height: w), transform: &m)
            hoverLayer.fillColor = CGColor.argb(Renderer.withAlpha(shownColor(hlColor), 0.45))
            hoverLayer.strokeColor = nil
        case .eraser:
            let r = eraserSize
            path = CGPath(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r), transform: nil)
            hoverLayer.fillColor = UIColor(white: 0.5, alpha: 0.12).cgColor
            hoverLayer.strokeColor = UIColor(white: 0.45, alpha: 0.8).cgColor
        case .laser:
            path = CGPath(ellipseIn: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8), transform: nil)
            hoverLayer.fillColor = CGColor.argb(laserColor)
            hoverLayer.strokeColor = nil
        default:
            hoverLayer.isHidden = true
            return
        }
        hoverLayer.path = path
        hoverLayer.isHidden = false
    }

    // MARK: - Feedback aptico

    enum Haptic { case align, path, tick }

    /// Pencil Pro: feedback nella penna (UICanvasFeedbackGenerator); altrimenti vibrazione leggera del dispositivo.
    func haptic(_ k: Haptic, at p: CGPoint? = nil) {
        guard haptics else { return }
        if #available(iOS 17.5, *), let p {
            let g = (tt.feedback as? UICanvasFeedbackGenerator) ?? UICanvasFeedbackGenerator(view: self)
            tt.feedback = g
            if k == .path { g.pathCompleted(at: p) } else { g.alignmentOccurred(at: p) }
            return
        }
        if k == .tick { UISelectionFeedbackGenerator().selectionChanged() }
        else { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    }

    // MARK: - Tocchi

    private func fingerCanDraw() -> Bool {
        switch fingerMode {
        case .draw: return true
        case .navigate: return false
        case .auto: return !stylusSeen && !UIPencilInteraction.prefersPencilOnlyDrawing
        }
    }

    private func isStylus(_ t: UITouch) -> Bool { t.type == .pencil }

    private func point(_ t: UITouch) -> CGPoint { t.type == .pencil ? t.preciseLocation(in: self) : t.location(in: self) }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard note != nil, !pages.isEmpty else { return }
        for t in touches.sorted(by: { $0.timestamp < $1.timestamp }) {
            tt.down.append(t)
            if tt.down.count == 1 { actionDown(t) } else { pointerDown(t) }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard note != nil, !pages.isEmpty else { return }
        actionMove(touches, event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard note != nil else { tt.down.removeAll(); return }
        for t in touches {
            guard tt.down.contains(where: { $0 === t }) else { continue }
            tt.down.removeAll { $0 === t }
            if tt.down.isEmpty { actionUp(t, canceled: false) } else { pointerUp(t) }
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches {
            guard tt.down.contains(where: { $0 === t }) else { continue }
            tt.down.removeAll { $0 === t }
            if tt.down.isEmpty { actionUp(t, canceled: true) }
            else if t === tt.drawTouch {
                if state == .draw { cancelInk() }
                if state == .sel { endSelectionDrag() }
                state = .ignore
            } else if state == .nav { setNavReference(excluding: nil) }
        }
    }

    private func actionDown(_ t: UITouch) {
        stopFling()
        hideHover()
        let stylus = isStylus(t)
        let p = point(t)
        if stylus { stylusSeen = true }
        tt.downTx = tx; tt.downTy = ty; tt.downScale = scale
        tt.drawIsStylus = stylus
        if !stylus && isPalm(t) { state = .ignore; return }
        if !stylus && onRuler(p.x, p.y) {
            state = .ruler
            tt.rulerRotating = false
            tt.rStart = CGPoint(x: rulerX - p.x, y: rulerY - p.y)
            return
        }
        tt.downPt = p; tt.downTime = t.timestamp
        tt.maxPointers = 1
        tt.multiMoved = false
        tt.drawTouch = t
        if let tr = titleRect(), tr.contains(p) { tt.titleTap = true; state = .tap; return }
        tt.titleTap = false
        if stylus || fingerCanDraw() {
            if playbackMode { state = .tap; return }
            startPointerInput(t, stylus: stylus)
        } else {
            startNav()
        }
    }

    private func pointerDown(_ t: UITouch) {
        let stylus = isStylus(t)
        let penBusy = tt.drawIsStylus && (state == .draw || state == .sel || state == .tap)
        if stylus && !penBusy && state != .ruler {
            // la penna arriva mentre un dito o il palmo è già giù (anche dopo un tratto finito
            // col palmo sempre appoggiato): la penna ha la precedenza e scrive subito
            if state == .draw { cancelInk() }
            if state == .sel { cancelSelectionDrag() }
            if state == .nav && tt.maxPointers == 1 {
                stopFling()
                setScaleInternal(tt.downScale, tx: tt.downTx, ty: tt.downTy)
                frozenLevel = nil
                transformChanged()
            }
            stylusSeen = true
            tt.downPt = point(t); tt.downTime = t.timestamp
            tt.drawTouch = t
            tt.drawIsStylus = true
            tt.titleTap = false
            if playbackMode { state = .tap; return }
            startPointerInput(t, stylus: true)
            return
        }
        if state == .ignore { return }
        let fingers = tt.down.filter { !isStylus($0) }
        if state == .ruler && fingers.count == 2 && !stylus {
            tt.rulerRotating = true
            tt.rStartAngle = rulerAngle
            let a = fingers[0].location(in: self), b = fingers[1].location(in: self)
            tt.rFingerAngle = atan2(b.y - a.y, b.x - a.x) * 180 / .pi
            tt.rMid = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
            tt.rStart = CGPoint(x: rulerX, y: rulerY)
            return
        }
        if state == .ruler { return }
        tt.maxPointers = max(tt.maxPointers, tt.down.count)
        if (state == .draw || state == .sel || state == .tap) && tt.drawIsStylus { return } // palmo
        if stylus { return }
        if state == .draw || state == .sel || state == .tap {
            // il secondo dito trasforma il disegno col dito in navigazione
            cancelInk()
            cancelSelectionDrag()
        }
        if fingers.count == 2 { tt.multiDownTime = t.timestamp }
        startNav()
    }

    private func actionMove(_ touches: Set<UITouch>, _ event: UIEvent?) {
        if state == .ruler {
            let fingers = tt.down.filter { !isStylus($0) }
            if tt.rulerRotating && fingers.count >= 2 {
                let a = fingers[0].location(in: self), b = fingers[1].location(in: self)
                let fa = atan2(b.y - a.y, b.x - a.x) * 180 / .pi
                var ang = tt.rStartAngle + (fa - tt.rFingerAngle)
                let snapped = (ang / 45).rounded() * 45
                if abs(snapped - ang) < 3 {
                    if abs(rulerAngle - snapped) > 0.01 { haptic(.align, at: nil) }
                    ang = snapped
                }
                rulerAngle = ang
                let m = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
                rulerX = tt.rStart.x + (m.x - tt.rMid.x); rulerY = tt.rStart.y + (m.y - tt.rMid.y)
            } else if !tt.rulerRotating, let f = fingers.first {
                let p = f.location(in: self)
                rulerX = p.x + tt.rStart.x; rulerY = p.y + tt.rStart.y
            }
            rulerView.update(canvas: self)
            return
        }
        let now = CACurrentMediaTime()
        if tt.drawIsStylus && (state == .draw || state == .sel) { tt.lastStylusTime = now }
        if state == .draw || state == .sel {
            guard let dt = tt.drawTouch, touches.contains(dt) else { return }
            if state == .sel { moveSelection(point(dt)); return }
            let upx = unitsPerPx
            let samples = event?.coalescedTouches(for: dt) ?? [dt]
            for c in samples { inputMoveScreen(point(c), pressure(c)) }
            unitsPerPx = upx
            updateTail(dt, event)
            liveView.inkChanged()
            if inkTool == .lasso { updateOverlay() }
        } else if state == .nav {
            moveNav(touches.first?.timestamp ?? now)
        } else if state == .tap, let dt = tt.drawTouch {
            let p = point(dt)
            if hypot(p.x - tt.downPt.x, p.y - tt.downPt.y) > 12 && !tt.drawIsStylus { startNav() }
        }
    }

    private func pointerUp(_ t: UITouch) {
        if (state == .draw || state == .sel || state == .tap) && t === tt.drawTouch {
            // la penna si alza mentre il palmo resta appoggiato: il tratto finisce qui
            tt.lastStylusTime = CACurrentMediaTime()
            clearTail()
            if state == .draw { finishPointerInput(t) }
            else if state == .sel { endSelectionDrag() }
            else { let p = point(t); onTap(p.x, p.y) }
            state = .ignore
            updateOverlay()
            return
        }
        if state == .nav { setNavReference(excluding: t) }
    }

    private func actionUp(_ t: UITouch, canceled: Bool) {
        if note?.whiteboard == true { scheduleGrow(0.15) }
        if state == .ruler { state = .none; return }
        if tt.drawIsStylus { tt.lastStylusTime = CACurrentMediaTime() }
        clearTail()
        switch state {
        case .draw:
            if canceled || t !== tt.drawTouch { cancelInk() } else { finishPointerInput(t) }
        case .sel:
            endSelectionDrag()
        case .tap:
            if !canceled { let p = point(t); onTap(p.x, p.y) }
        case .nav:
            if !canceled { endNav(t) }
            if frozenLevel != nil { frozenLevel = nil; layoutPageLayers() }
        default: break
        }
        state = .none
        tt.drawTouch = nil
        updateOverlay()
        liveView.inkChanged()
    }

    /// Palm rejection: con la penna in uso, un dito che appoggia mentre la penna è sospesa sullo schermo,
    /// subito dopo averla alzata, oppure con una superficie di contatto grande (il palmo) viene ignorato.
    private func isPalm(_ t: UITouch) -> Bool {
        if !palmRejection { return false }
        if t.majorRadius > 32 { return true }
        if !stylusSeen || fingerMode == .draw { return false }
        // il dito scorre subito anche con la penna vicina; se poi la penna tocca mentre il palmo sta
        // scorrendo, la vista torna dov'era (vedi pointerDown)
        return t.timestamp - tt.lastStylusTime < 0.08 || CACurrentMediaTime() - tt.lastStylusTime < 0.08
    }

    // MARK: - Pressione, inclinazione, rotazione

    private func resetPressure() {
        tt.forceMin = .greatestFiniteMagnitude; tt.forceMax = 0
        tt.lastSamplePt = nil
    }

    /// Pressione normalizzata 0…1 (curva e levigatura come su Android). Pencil USB-C: dalla velocità.
    func pressure(_ t: UITouch) -> CGFloat {
        let loc = point(t)
        defer { tt.lastSamplePt = loc; tt.lastSampleTime = t.timestamp }
        guard pressureOn, tt.drawIsStylus, t.type == .pencil else { return 0.5 }
        let f = t.force
        tt.forceMin = min(tt.forceMin, f); tt.forceMax = max(tt.forceMax, f)
        if tt.forceMax - tt.forceMin > 0.02 { CanvasView.pencilHasPressure = true }
        var raw: CGFloat
        if CanvasView.pencilHasPressure == true {
            raw = f / max(1, t.maximumPossibleForce * 0.55)
        } else {
            // forza costante (Apple Pencil USB-C): più veloce = più sottile
            var v: CGFloat = 0
            if let lp = tt.lastSamplePt, t.timestamp > tt.lastSampleTime {
                v = hypot(loc.x - lp.x, loc.y - lp.y) / CGFloat(t.timestamp - tt.lastSampleTime)
            }
            raw = 0.8 - min(v, 2000) / 2000 * 0.55
        }
        var p = max(0.02, min(1, raw))
        if pressureCurve == 0 { p = pow(p, 0.6) } else if pressureCurve == 2 { p = pow(p, 1.6) }
        smoothP = smoothP * 0.55 + p * 0.45
        return styleAdjusted(smoothP, t)
    }

    /// Rotazione (Pencil Pro) per la stilografica e inclinazione per matita e gesso, portate nella pressione
    /// (il formato del tratto non ha altri campi): così il file resta uguale a quello di Android.
    private func styleAdjusted(_ p: CGFloat, _ t: UITouch) -> CGFloat {
        guard inkTool == .pen, let lp = tt.lastSamplePt else { return p }
        let loc = point(t)
        let dxs = loc.x - lp.x, dys = loc.y - lp.y
        if hypot(dxs, dys) < 0.5 { return p }
        let dir = atan2(dys, dxs)
        switch penStyle {
        case Stroke.Style.fountain:
            guard barrelRoll else { return p }
            var roll: CGFloat = 0
            if #available(iOS 17.5, *) { roll = t.rollAngle }
            if abs(roll) < 0.01 { return p }
            let f0 = 0.28 + 0.95 * abs(sin(dir - .pi / 4)), f1 = 0.28 + 0.95 * abs(sin(dir - .pi / 4 + roll))
            return max(-0.55, min(4, ((0.45 + 0.7 * p) * f1 / f0 - 0.45) / 0.7))
        case Stroke.Style.pencil, Stroke.Style.chalk:
            guard tiltShading else { return p }
            let alt = t.altitudeAngle
            if alt >= 0.9 { return p }
            let side = 0.5 + 0.5 * abs(sin(dir - t.azimuthAngle(in: self)))
            let k = 1 + 2.2 * (0.9 - alt) / 0.9 * side
            if penStyle == Stroke.Style.pencil { return min(6, ((0.5 + 0.7 * p) * k - 0.5) / 0.7) }
            return min(6, ((0.75 + 0.45 * p) * k - 0.75) / 0.45)
        default:
            return p
        }
    }

    // MARK: - Input dal dispositivo (schermo → pagina)

    private func startPointerInput(_ t: UITouch, stylus: Bool) {
        var p = point(t)
        // selezione: maniglie / trascinamento
        if !selection.isEmpty {
            if let mode = selectionHit(p) { startSelectionDrag(mode, p); state = .sel; return }
            clearSelection()
        }
        let tl = tool
        rulerSnap = 0
        if rulerOn && (tl == .pen || tl == .highlighter) {
            let nd = rulerNormal(p.x, p.y)
            if abs(abs(nd) - rulerHalf) < 30 {
                rulerSnap = nd < 0 ? -1 : 1
                p = snapToRuler(p.x, p.y)
                haptic(.align, at: stylus ? p : nil)
            }
        }
        if tl == .text { state = .tap; return }
        resetPressure()
        smoothP = stylus && t.force > 0 ? max(0.05, min(1, t.force / max(1, t.maximumPossibleForce * 0.55))) : 0.5
        let dx = docX(p.x), dy = docY(p.y)
        let pg = pageAt(dx, dy)
        inkTool = tl
        let pr = pressure(t)
        inkBegin(pg, dx - pageLefts[pg], dy - pageTops[pg], pr, tl, 1 / scale)
        state = .draw
        liveView.inkChanged()
        if tl == .lasso { updateOverlay() }
    }

    func inputMoveScreen(_ s0: CGPoint, _ p: CGFloat) {
        var s = s0
        if rulerSnap != 0 {
            s = snapToRuler(s.x, s.y)
            holdWork?.cancel()
        }
        guard inkPage >= 0, inkPage < pages.count else { return }
        if note?.whiteboard == false && !horizontalLayout && rulerSnap == 0 && !shapeLocked
            && (inkTool == .pen || inkTool == .highlighter || inkTool == .eraser) {
            let dy = docY(s.y)
            let np = pageAtDocY(dy)
            if np != inkPage && dy >= pageTops[np] && dy <= pageTops[np] + pages[np].h {
                crossPage(np, docX(s.x), dy, p)
                return
            }
        }
        inkMove(docX(s.x) - pageLefts[inkPage], docY(s.y) - pageTops[inkPage], p)
    }

    func clearTail() { tt.tail = nil; tt.predicted.removeAll() }

    /// Aggiorna punta e previsione (coordinate della pagina del tratto).
    private func updateTail(_ t: UITouch, _ event: UIEvent?) {
        clearTail()
        guard let live, inkPage >= 0, rulerSnap == 0, !shapeLocked, live.tool == Stroke.Tool.pen else { return }
        let ox = pageLefts[inkPage], oy = pageTops[inkPage]
        let p0 = point(t)
        tt.tail = CGPoint(x: docX(p0.x) - ox, y: docY(p0.y) - oy)
        guard let pred = event?.predictedTouches(for: t) else { return }
        let maxD: CGFloat = 28
        for pt in pred {
            let s = point(pt)
            if hypot(s.x - p0.x, s.y - p0.y) > maxD { break }
            tt.predicted.append(CGPoint(x: docX(s.x) - ox, y: docY(s.y) - oy))
            if tt.predicted.count >= 24 { break }
        }
    }

    private func finishPointerInput(_ t: UITouch) {
        let u = point(t)
        let tap = t.timestamp - tt.downTime < 0.25 && hypot(u.x - tt.downPt.x, u.y - tt.downPt.y) < 8
        if tap && inkTool == .lasso {
            cancelInk()
            selectAt(u.x, u.y)
            return
        }
        inkEnd()
    }

    // MARK: - Navigazione

    private func startNav() {
        state = .nav
        tt.samples.removeAll()
        setNavReference(excluding: nil)
    }

    func setNavReference(excluding: UITouch?) {
        let fingers = tt.down.filter { $0 !== excluding && !isStylus($0) }
        guard !fingers.isEmpty else { return }
        var c = CGPoint.zero
        for f in fingers { let p = f.location(in: self); c.x += p.x; c.y += p.y }
        c.x /= CGFloat(fingers.count); c.y /= CGFloat(fingers.count)
        tt.navLast = c
        tt.pinchStartDist = 0
        if fingers.count >= 2 {
            let a = fingers[0].location(in: self), b = fingers[1].location(in: self)
            tt.pinchStartDist = hypot(a.x - b.x, a.y - b.y)
            tt.pinchStartScale = scale
            tt.pinchDoc = CGPoint(x: docX(c.x), y: docY(c.y))
        }
        tt.samples.removeAll()
    }

    private func moveNav(_ time: TimeInterval) {
        let fingers = tt.down.filter { !isStylus($0) }
        guard !fingers.isEmpty else { return }
        var c = CGPoint.zero
        for f in fingers { let p = f.location(in: self); c.x += p.x; c.y += p.y }
        c.x /= CGFloat(fingers.count); c.y /= CGFloat(fingers.count)
        if hypot(c.x - tt.navLast.x, c.y - tt.navLast.y) > 10 { tt.multiMoved = true }
        guard let note else { return }
        if fingers.count >= 2 && tt.pinchStartDist > 10 {
            let a = fingers[0].location(in: self), b = fingers[1].location(in: self)
            let d = hypot(a.x - b.x, a.y - b.y)
            if abs(d - tt.pinchStartDist) > 12 { tt.multiMoved = true }
            var ns = tt.pinchStartScale * d / tt.pinchStartDist
            let minS = note.whiteboard ? fitScale * 0.08 : fitScale * 0.35
            ns = max(minS, min(fitScale * 6, ns))
            // fermo: a pagina intera lo zoom si blocca, serve un gesto più deciso per uscire
            let rel = ns / fitScale
            let inDetent = abs(rel - 1) < 0.1
            if inDetent {
                ns = fitScale
                if !tt.zoomLocked { haptic(.tick) }
            }
            tt.zoomLocked = inDetent
            // livello delle tessere: si cambia solo a scatti di 2x avvicinando, subito allontanando
            let old = frozenLevel
            frozenLevel = nil
            setScaleInternal(ns, tx: c.x - tt.pinchDoc.x * ns, ty: c.y - tt.pinchDoc.y * ns)
            let real = currentLevel
            if let old, real <= old + 2 && real >= old - 1 { frozenLevel = old } else { frozenLevel = real }
            tt.samples.removeAll()
        } else {
            setScaleInternal(scale, tx: tx + c.x - tt.navLast.x, ty: ty + c.y - tt.navLast.y)
            tt.navLast = c
            tt.samples.append((time, c))
            if tt.samples.count > 8 { tt.samples.removeFirst() }
        }
        transformChanged()
    }

    private func endNav(_ t: UITouch) {
        let now = t.timestamp
        if zoomBoxOn && tt.maxPointers == 1 && !tt.multiMoved && now - tt.downTime < 0.3 {
            // tocco singolo col dito: sposta lì la finestra di zoom
            let p = t.location(in: self)
            if let (pi, pp) = screenToPage(p) {
                let w = zoomBox.width, h = zoomBox.height
                let pg = pages[pi]
                let left = max(0, min(pg.w - w, pp.x - w * 0.1))
                let top = max(0, min(pg.h - h, pp.y - h / 2))
                zoomPage = pi
                zoomBox = CGRect(x: left, y: top, width: w, height: h)
                updateOverlay()
                zoomPad?.boxMoved()
                onZoomBoxMoved?()
            }
            return
        }
        let dt = now - tt.multiDownTime
        if gestureUndo && tt.maxPointers >= 2 && !tt.multiMoved && dt < 0.35 {
            // tocco con due dita = annulla, tre dita = ripeti
            if tt.maxPointers >= 3 { redo() } else { undo() }
            return
        }
        if tt.maxPointers == 1, let first = tt.samples.first, let last = tt.samples.last, last.0 - first.0 > 0.005,
           now - last.0 < 0.06 {
            let span = CGFloat(last.0 - first.0)
            let v = CGPoint(x: (last.1.x - first.1.x) / span, y: (last.1.y - first.1.y) / span)
            if hypot(v.x, v.y) > 300 { flingV = v; needsTick() }
        }
    }

    // MARK: - Inerzia

    var flingV: CGPoint {
        get { flingVelocity }
        set { flingVelocity = newValue }
    }

    func stopFling() { flingVelocity = .zero }

    /// Un passo dello scorrimento per inerzia. true = continua.
    func stepFling(_ dt: CFTimeInterval) -> Bool {
        if flingVelocity == .zero { return false }
        let d = CGFloat(min(max(dt, 1.0 / 240), 1.0 / 30))
        let ox = tx, oy = ty
        setScaleInternal(scale, tx: tx + flingVelocity.x * d, ty: ty + flingVelocity.y * d)
        clamp()
        if abs(tx - (ox + flingVelocity.x * d)) > 0.5 { flingVelocity.x = 0 }
        if abs(ty - (oy + flingVelocity.y * d)) > 0.5 { flingVelocity.y = 0 }
        let k = pow(0.9965, d * 1000)
        flingVelocity = CGPoint(x: flingVelocity.x * k, y: flingVelocity.y * k)
        if hypot(flingVelocity.x, flingVelocity.y) < 20 { flingVelocity = .zero }
        transformChanged()
        return flingVelocity != .zero
    }
}
