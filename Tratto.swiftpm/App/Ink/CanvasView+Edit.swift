import UIKit

extension CanvasView {

    private func inflate(_ s: Stroke) -> CGRect {
        let b = s.bounds
        return b.isNull ? b : b.insetBy(dx: -s.width * 3 - 4, dy: -s.width * 3 - 4)
    }

    private func union(_ items: [Item]) -> CGRect {
        var r = CGRect.null
        for it in items { r = r.union((it as? Stroke).map(inflate) ?? it.bounds) }
        return r
    }

    // MARK: - Input astratto (anche dalla finestra di zoom), coordinate della pagina

    func inkBegin(_ page: Int, _ x: CGFloat, _ y: CGFloat, _ p: CGFloat, _ t: Tool, _ unitsPerPixel: CGFloat) {
        guard page >= 0, page < pages.count else { return }
        inkPage = page
        inkTool = t
        unitsPerPx = unitsPerPixel
        shapeLocked = false
        let pg = pages[page]
        if t != .lasso { ensureNextPage(page) }
        switch t {
        case .pen, .highlighter:
            let s = Stroke()
            s.tool = t == .pen ? Stroke.Tool.pen : Stroke.Tool.highlighter
            s.color = t == .pen ? penColor : hlColor
            s.width = t == .pen ? penWidth : hlWidth
            s.style = t == .pen ? penStyle : Stroke.Style.marker
            if let rid = recordingId?(), rid >= 0 {
                s.recId = rid
                s.timeMs = recordingTimeMs?() ?? 0
            }
            s.add(x, y, p)
            live = s
            lastPX = x; lastPY = y
            smX = x; smY = y
            holdAnchorX = x; holdAnchorY = y
            scheduleHold()
        case .eraser:
            eraseSnapshot = pg.items
            erasedSomething = false
            eraseDirty = .null
            lastEraseX = x; lastEraseY = y
            eraseAt(pg, x, y)
        case .lasso:
            lassoPts = [CGPoint(x: x, y: y)]
            lassoX0 = x; lassoY0 = y
        case .laser:
            laser.append(LaserStroke())
            addLaser(page, x, y)
        case .text:
            break
        }
        liveView.inkChanged()
    }

    func inkMove(_ x0: CGFloat, _ y0: CGFloat, _ p: CGFloat) {
        guard inkPage >= 0, inkPage < pages.count else { return }
        var x = x0, y = y0
        let pg = pages[inkPage]
        switch inkTool {
        case .pen, .highlighter:
            guard let live else { return }
            if shapeLocked { adjustShape(x, y); return }
            let d = hypot(x - lastPX, y - lastPY)
            if d < 0.7 * unitsPerPx { return }
            if inkTool == .pen && smoothing > 0 {
                let a = 1 - min(0.85, CGFloat(smoothing) / 100 * 0.85)
                smX += (x - smX) * a
                smY += (y - smY) * a
                x = smX; y = smY
                if hypot(x - lastPX, y - lastPY) < 0.5 * unitsPerPx { return }
            }
            if inkTool == .highlighter && hlStraight {
                let p0 = live.ps[0], sx = live.xs[0], sy = live.ys[0]
                live.clearPoints()
                live.add(sx, sy, p0)
                live.add(x, y, p0)
            } else {
                live.add(x, y, p)
            }
            lastPX = x; lastPY = y
            if hypot(x - holdAnchorX, y - holdAnchorY) > 5 * unitsPerPx {
                holdAnchorX = x; holdAnchorY = y
                scheduleHold()
            }
        case .eraser:
            let r = eraserSize * unitsPerPx
            let d = hypot(x - lastEraseX, y - lastEraseY)
            let steps = max(1, Int((d / (r * 0.5)).rounded(.up)))
            for k in 1...steps {
                let t = CGFloat(k) / CGFloat(steps)
                eraseAt(pg, lastEraseX + (x - lastEraseX) * t, lastEraseY + (y - lastEraseY) * t)
            }
            lastEraseX = x; lastEraseY = y
        case .lasso:
            lassoPts.append(CGPoint(x: x, y: y))
        case .laser:
            addLaser(inkPage, x, y)
        case .text:
            break
        }
        liveView.inkChanged()
    }

    func inkEnd() {
        holdWork?.cancel()
        guard inkPage >= 0, inkPage < pages.count else { inkPage = -1; return }
        let pg = pages[inkPage]
        switch inkTool {
        case .pen, .highlighter:
            guard let s = live else { break }
            live = nil
            if !shapeLocked && !crossing && inkTool == .pen && shapeAuto && s.n > 4,
               let shape = ShapeRecognizer.recognize(s) {
                ShapeRecognizer.apply(s, shape)
            }
            if !s.uniform { s.densify(max(1.5, s.width * 0.6)) }
            let before = pg.items
            pg.items.append(s)
            pageEdited(pg, inflate(s))
            // resta nello strato del tratto finché le tessere non lo mostrano
            liveView.pending.append((pg, [s]))
            history.push(History.PageItems(pg, before: before, after: pg.items))
            autoAppendPage(inkPage)
            changed()
        case .eraser:
            if erasedSomething, let snap = eraseSnapshot {
                history.push(History.PageItems(pg, before: snap, after: pg.items))
                changed()
            }
            eraseSnapshot = nil
            if !crossing && eraserReturns && tool == .eraser { onEraserDone?() }
        case .lasso:
            finishLasso(inkPage)
        case .laser:
            if let l = laser.last { l.last = CACurrentMediaTime() }
            needsTick()
        case .text:
            break
        }
        inkPage = -1
        liveView.inkChanged()
        updateOverlay()
    }

    func inkCancel() { cancelInk() }

    func cancelInk() {
        holdWork?.cancel()
        if inkPage >= 0, inkPage < pages.count, inkTool == .eraser, let snap = eraseSnapshot, erasedSomething {
            let pg = pages[inkPage]
            pg.items = snap
            pageEdited(pg, eraseDirty)
        }
        eraseSnapshot = nil
        live = nil
        lassoPts.removeAll()
        inkPage = -1
        state = .none
        clearTail()
        liveView.inkChanged()
        updateOverlay()
    }

    /// Il tratto supera il bordo: si chiude sul bordo di questa pagina e continua sulla successiva.
    func crossPage(_ np: Int, _ dx: CGFloat, _ dy: CGFloat, _ p: CGFloat) {
        let op = inkPage, t = inkTool
        let upx = unitsPerPx
        let down = np > op
        let o = pages[op]
        if let live, live.n > 0 {
            // punto sul bordo, sulla retta tra l'ultimo punto e quello nuovo
            let lx = live.xs[live.n - 1], ly = live.ys[live.n - 1]
            let ny = dy - pageTops[op], nxo = dx - pageLefts[op]
            let edge = down ? o.h : 0
            let k = abs(ny - ly) < 1e-3 ? 1 : max(0, min(1, (edge - ly) / (ny - ly)))
            live.add(lx + (nxo - lx) * k, edge, p)
        }
        crossing = true
        inkEnd()
        crossing = false
        let n = pages[np]
        inkBegin(np, dx - pageLefts[np], down ? 0 : n.h, p, t, upx)
        inkMove(dx - pageLefts[np], dy - pageTops[np], p)
    }

    // MARK: - Forme

    private func scheduleHold() {
        holdWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.onHold() }
        holdWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(shapeHoldMs), execute: w)
    }

    /// Penna ferma: trasforma il tratto in forma (o in linea retta per l'evidenziatore).
    private func onHold() {
        guard let live, !shapeLocked, live.n >= 4, state == .draw || zoomPad?.isDrawing == true else { return }
        let shape = live.tool == Stroke.Tool.highlighter ? ShapeRecognizer.straight(live) : ShapeRecognizer.recognize(live, hold: true)
        guard let shape else { return }
        ShapeRecognizer.apply(live, shape)
        shapeLocked = true
        clearTail()
        shapePts = shape
        shapeLockX = lastPX
        shapeLockY = lastPY
        var r = CGRect(x: shape[0], y: shape[1], width: 0, height: 0)
        var i = 0
        while i + 1 < shape.count { r = r.union(CGRect(x: shape[i], y: shape[i + 1], width: 0, height: 0)); i += 2 }
        shapeBounds = r
        let sp = inkPage >= 0 ? pageToScreen(inkPage, lastPX, lastPY) : nil
        haptic(.align, at: tt.drawIsStylus ? sp : nil)
        liveView.inkChanged(full: true)
    }

    /// Dopo lo scatto in forma, continuando a trascinare la penna si ridimensiona la forma.
    private func adjustShape(_ x: CGFloat, _ y: CGFloat) {
        guard let shapePts, let live else { return }
        var out: [CGFloat]
        if shapePts.count == 4 {
            // linea: l'estremo finale segue la penna
            out = [shapePts[0], shapePts[1], x, y]
            let ang = atan2(Double(out[3] - out[1]), Double(out[2] - out[0])) * 180 / .pi
            let snapped = (ang / 45).rounded() * 45
            if abs(snapped - ang) < 6 {
                let len = hypot(Double(out[2] - out[0]), Double(out[3] - out[1])), r = snapped * .pi / 180
                out[2] = out[0] + CGFloat(cos(r) * len)
                out[3] = out[1] + CGFloat(sin(r) * len)
            }
        } else {
            // forma chiusa: il lato più vicino al punto di blocco segue la penna, l'altro resta fermo
            let b = shapeBounds
            let dx = x - shapeLockX, dy = y - shapeLockY
            let right = shapeLockX >= b.midX, bottom = shapeLockY >= b.midY
            var l = b.minX, t = b.minY, r = b.maxX, bt = b.maxY
            if right { r += dx } else { l += dx }
            if bottom { bt += dy } else { t += dy }
            if r - l < 4 || bt - t < 4 { return }
            let sx = (r - l) / max(1e-3, b.width), sy = (bt - t) / max(1e-3, b.height)
            out = shapePts
            var i = 0
            while i + 1 < out.count {
                out[i] = l + (out[i] - b.minX) * sx
                out[i + 1] = t + (out[i + 1] - b.minY) * sy
                i += 2
            }
        }
        let p = live.n > 0 ? live.ps[0] : 0.5
        live.clearPoints()
        var i = 0
        while i + 1 < out.count { live.add(out[i], out[i + 1], p); i += 2 }
        live.densify(4)
        lastPX = x; lastPY = y
        liveView.inkChanged(full: true)
    }

    // MARK: - Pagine nuove e lavagna che cresce

    private func autoAppendPage(_ pi: Int) {
        guard let note else { return }
        if note.whiteboard {
            let p = pages[pi]
            guard let b = p.items.last?.bounds, !b.isNull else { return }
            var grew = false
            if b.maxX > p.w - 800 { p.w += 3000; grew = true }
            if b.maxY > p.h - 800 { p.h += 3000; grew = true }
            if grew { p.touch(); layoutPages() }
            return
        }
        ensureNextPage(pi)
    }

    /// Appena si tocca l'ultima pagina (per scrivere, disegnare o mettere testo) ne aggiunge subito una uguale sotto.
    func ensureNextPage(_ pi: Int) {
        guard let note, !note.whiteboard, !note.hasPdf, autoAddPages, pi == pages.count - 1 else { return }
        let nuova = pages[pi].blankLike()
        note.pages?.append(nuova)
        layoutPages()
        onContentChanged?()
    }

    private func addLaser(_ page: Int, _ x: CGFloat, _ y: CGFloat) {
        if laser.isEmpty { laser.append(LaserStroke()) }
        let ls = laser[laser.count - 1]
        ls.pts.append(CGPoint(x: pageLefts[page] + x, y: pageTops[page] + y))
        if ls.pts.count > 600 { ls.pts.removeFirst() }
        ls.last = CACurrentMediaTime()
        needsTick()
    }

    // MARK: - Gomma

    private func eraseAt(_ pg: Page, _ x: CGFloat, _ y: CGFloat) {
        let r = eraserSize * unitsPerPx
        var dirty = CGRect.null
        var i = pg.items.count - 1
        var items = pg.items
        while i >= 0 {
            defer { i -= 1 }
            guard let s = items[i] as? Stroke else { continue }
            if eraserMode == .highlighter && s.tool != Stroke.Tool.highlighter { continue }
            let b = s.bounds
            if x < b.minX - r || x > b.maxX + r || y < b.minY - r || y > b.maxY + r { continue }
            let hw = s.tool == Stroke.Tool.highlighter ? s.width / 2 : s.maxWidth / 2
            let rr = r + hw * 0.6
            var hit = false
            for k in 0..<s.n where hypot(s.xs[k] - x, s.ys[k] - y) <= rr { hit = true; break }
            if !hit && s.n > 1 {
                for k in 1..<s.n where ShapeRecognizer.segDist(x, y, s.xs[k - 1], s.ys[k - 1], s.xs[k], s.ys[k]) <= rr {
                    hit = true; break
                }
            }
            if !hit { continue }
            dirty = dirty.union(inflate(s))
            if eraserMode == .partial {
                // Taglio preciso: prima si infittiscono i punti (passo pari a una frazione della gomma), così
                // si toglie solo il pezzo sotto la gomma anche su linee con pochi punti (forme, tratti veloci).
                let src = s.copy() as! Stroke
                src.densify(max(0.3, rr / 4))
                var parts: [Stroke] = []
                var cur: Stroke?
                for k in 0..<src.n {
                    if hypot(src.xs[k] - x, src.ys[k] - y) <= rr { cur = nil; continue }
                    if cur == nil { let c = s.copyProps(); parts.append(c); cur = c }
                    cur?.add(src.xs[k], src.ys[k], src.ps[k])
                }
                items.remove(at: i)
                var ins = i
                for part in parts where part.n >= 2 || (part.n == 1 && s.n == 1) { items.insert(part, at: ins); ins += 1 }
            } else {
                items.remove(at: i)
            }
        }
        if !dirty.isNull {
            pg.items = items
            erasedSomething = true
            eraseDirty = eraseDirty.union(dirty)
            pageEdited(pg, dirty)
        }
    }

    // MARK: - Lazo e selezione

    private func finishLasso(_ pi: Int) {
        let pg = pages[pi]
        var found: [Item] = []
        if lassoRect, let last = lassoPts.last {
            let r = CGRect(x: min(lassoX0, last.x), y: min(lassoY0, last.y), width: abs(lassoX0 - last.x), height: abs(lassoY0 - last.y))
            for it in pg.items {
                if let s = it as? Stroke {
                    var inside = 0
                    for k in 0..<s.n where r.contains(CGPoint(x: s.xs[k], y: s.ys[k])) { inside += 1 }
                    if CGFloat(inside) > CGFloat(s.n) * 0.5 { found.append(it) }
                } else {
                    let b = it.bounds
                    if r.contains(CGPoint(x: b.midX, y: b.midY)) { found.append(it) }
                }
            }
        } else if lassoPts.count > 2 {
            let path = CGMutablePath()
            path.addLines(between: lassoPts)
            path.closeSubpath()
            for it in pg.items {
                if let s = it as? Stroke {
                    var inside = 0
                    for k in 0..<s.n where path.contains(CGPoint(x: s.xs[k], y: s.ys[k])) { inside += 1 }
                    if CGFloat(inside) > CGFloat(s.n) * 0.5 { found.append(it) }
                } else {
                    let b = it.bounds
                    if path.contains(CGPoint(x: b.midX, y: b.midY)) { found.append(it) }
                }
            }
        }
        let closeAt = lassoPts.last.map { pageToScreen(pi, $0.x, $0.y) }
        lassoPts.removeAll()
        if !found.isEmpty { haptic(.path, at: tt.drawIsStylus ? closeAt : nil) }
        setSelection(pi, found)
    }

    func selectAt(_ sx: CGFloat, _ sy: CGFloat) {
        guard let (pi, pt) = screenToPage(CGPoint(x: sx, y: sy)) else { return }
        let pg = pages[pi]
        for it in pg.items.reversed() where !(it is Stroke) && it.bounds.contains(pt) {
            setSelection(pi, [it])
            return
        }
        if let s = strokeAt(pi, pt.x, pt.y, 10 / scale) { setSelection(pi, [s]) }
    }

    func strokeAt(_ pi: Int, _ x: CGFloat, _ y: CGFloat, _ tol: CGFloat) -> Stroke? {
        for it in pages[pi].items.reversed() {
            guard let s = it as? Stroke else { continue }
            let b = s.bounds
            if x < b.minX - tol || x > b.maxX + tol || y < b.minY - tol || y > b.maxY + tol { continue }
            for k in 0..<s.n where hypot(s.xs[k] - x, s.ys[k] - y) < tol + s.width / 2 { return s }
        }
        return nil
    }

    /// Elemento sotto un punto della tela (in cima per primo): testo e immagini dal riquadro, tratti dal percorso.
    func item(at screenPoint: CGPoint) -> (page: Int, item: Item)? {
        guard let (pi, pt) = screenToPage(screenPoint) else { return nil }
        for it in pages[pi].items.reversed() where !(it is Stroke) && it.bounds.contains(pt) { return (pi, it) }
        if let s = strokeAt(pi, pt.x, pt.y, 10 / scale) { return (pi, s) }
        return nil
    }

    /// Casella di testo sotto un punto della tela.
    func textItem(at screenPoint: CGPoint) -> (page: Int, item: TextItem)? {
        guard let (pi, pt) = screenToPage(screenPoint) else { return nil }
        for it in pages[pi].items.reversed() {
            if let t = it as? TextItem, t.bounds.contains(pt) { return (pi, t) }
        }
        return nil
    }

    /// Seleziona degli elementi di una pagina (come il lazo).
    func setSelection(_ pi: Int, _ items: [Item]) {
        if !selection.isEmpty, selPage >= 0, selPage < pages.count {
            // gli elementi tornano nelle tessere: restano nello strato del tratto finché le tessere non li mostrano
            let op = pages[selPage]
            let still = selection.filter { s in op.items.contains { $0 === s } }
            if !still.isEmpty { liveView.pending.append((op, still)) }
            invalidate(op, union(selection))
        }
        selection = items
        selPage = items.isEmpty ? -1 : pi
        excluded = Set(items.map { ObjectIdentifier($0) })
        if !items.isEmpty, pi >= 0, pi < pages.count { invalidate(pages[pi], union(items)) }
        liveView.inkChanged(full: true)
        updateOverlay()
        onSelectionChanged?(!selection.isEmpty)
    }

    func selectAllOnPage() {
        let pi = currentPage
        guard pi < pages.count else { return }
        setSelection(pi, pages[pi].items)
    }

    var hasSelection: Bool { !selection.isEmpty }
    var selectedItems: [Item] { selection }
    var selectionPage: Int { selPage }

    var selectedStrokes: [Stroke] { selection.compactMap { $0 as? Stroke } }

    func clearSelection() {
        if selection.isEmpty { return }
        setSelection(-1, [])
    }

    func selectionBounds() -> CGRect {
        var r: CGRect?
        for it in selection { let b = it.bounds; r = r?.union(b) ?? b }
        return r ?? .zero
    }

    /// Riquadro della selezione sullo schermo (per mettere la barra della selezione).
    func selectionScreenRect() -> CGRect {
        guard selPage >= 0, selPage < pages.count else { return .zero }
        let b = selectionBounds()
        let a = pageToScreen(selPage, b.minX, b.minY), c = pageToScreen(selPage, b.maxX, b.maxY)
        return CGRect(x: a.x, y: a.y, width: c.x - a.x, height: c.y - a.y).insetBy(dx: -6, dy: -6)
    }

    var canRotate: Bool { selection.allSatisfy { $0 is Stroke } }

    func selectionHit(_ p: CGPoint) -> SelMode? {
        let r = selectionScreenRect()
        let tol: CGFloat = 22
        if hypot(p.x - r.maxX, p.y - r.maxY) < tol { return .scale }
        if canRotate && hypot(p.x - r.midX, p.y - (r.minY - 22)) < tol { return .rotate }
        if r.insetBy(dx: -8, dy: -8).contains(p) { return .move }
        return nil
    }

    func startSelectionDrag(_ mode: SelMode, _ p: CGPoint) {
        selMode = mode
        selBefore = selection.map { $0.copy() }
        selStartBounds = selectionBounds()
        selDownPX = docX(p.x) - pageLefts[selPage]
        selDownPY = docY(p.y) - pageTops[selPage]
    }

    func moveSelection(_ s: CGPoint) {
        guard let selBefore, selPage >= 0 else { return }
        let px = docX(s.x) - pageLefts[selPage], py = docY(s.y) - pageTops[selPage]
        var m = CGAffineTransform.identity
        var sc: CGFloat = 1
        let b = selStartBounds
        switch selMode {
        case .move:
            m = CGAffineTransform(translationX: px - selDownPX, y: py - selDownPY)
        case .scale:
            if selection.count == 1, let t = selection[0] as? TextItem {
                // casella di testo: la maniglia cambia la larghezza
                t.restore(from: selBefore[0])
                t.w = max(60, px - t.x)
                Renderer.measure(t)
                liveView.inkChanged(full: true)
                updateOverlay()
                onSelectionChanged?(true)
                return
            }
            let w0 = max(1, b.width), h0 = max(1, b.height)
            let fx = (px - b.minX) / w0, fy = (py - b.minY) / h0
            sc = max(0.1, min(10, max(fx, fy)))
            m = CGAffineTransform(translationX: b.minX, y: b.minY).scaledBy(x: sc, y: sc).translatedBy(x: -b.minX, y: -b.minY)
        case .rotate:
            let a0 = atan2(selDownPY - b.midY, selDownPX - b.midX)
            let a1 = atan2(py - b.midY, px - b.midX)
            var deg = (a1 - a0) * 180 / .pi
            let snapped = (deg / 45).rounded() * 45
            if abs(snapped - deg) < 4 { deg = snapped }
            m = CGAffineTransform(translationX: b.midX, y: b.midY).rotated(by: deg * .pi / 180).translatedBy(x: -b.midX, y: -b.midY)
        }
        for (i, it) in selection.enumerated() {
            it.restore(from: selBefore[i])
            it.transform(m, scale: sc)
        }
        liveView.inkChanged(full: true)
        updateOverlay()
        onSelectionChanged?(true)
    }

    func endSelectionDrag() {
        guard let selBefore, selPage >= 0, selPage < pages.count else { return }
        let sp = pages[selPage]
        // il testo allineato alle righe torna sulla riga più vicina
        if let lg = textGrid?(sp) {
            for it in selection {
                if let t = it as? TextItem, t.lineStep > 0 { t.snapToLines(lg.top, lg.step) }
            }
        }
        var dirty = union(selection)
        for it in selBefore { dirty = dirty.union(it.bounds) }
        pageEdited(sp, dirty)
        history.push(History.Modify(sp, items: selection, before: selBefore, after: selection.map { $0.copy() }))
        self.selBefore = nil
        changed()
        liveView.inkChanged(full: true)
        updateOverlay()
        onSelectionChanged?(true)
    }

    func cancelSelectionDrag() {
        guard state == .sel, let selBefore, selPage >= 0 else { return }
        for (i, it) in selection.enumerated() { it.restore(from: selBefore[i]) }
        self.selBefore = nil
        liveView.inkChanged(full: true)
        updateOverlay()
    }

    func deleteSelection() {
        guard !selection.isEmpty, selPage >= 0 else { return }
        let pg = pages[selPage]
        let before = pg.items
        let dirty = union(selection)
        let gone = Set(selection.map { ObjectIdentifier($0) })
        pg.items.removeAll { gone.contains(ObjectIdentifier($0)) }
        selection.removeAll()
        setSelection(-1, [])
        pageEdited(pg, dirty)
        history.push(History.PageItems(pg, before: before, after: pg.items))
        changed()
    }

    func copySelection() { CanvasView.clipboard = selection.map { $0.copy() } }

    func cutSelection() { copySelection(); deleteSelection() }

    static var hasClipboard: Bool { !clipboard.isEmpty }

    func duplicateSelection() {
        guard !selection.isEmpty, selPage >= 0 else { return }
        let pg = pages[selPage]
        let before = pg.items
        let m = CGAffineTransform(translationX: 24, y: 24)
        let copies: [Item] = selection.map { let c = $0.copy(); c.transform(m, scale: 1); return c }
        pg.items.append(contentsOf: copies)
        pageEdited(pg, union(copies))
        history.push(History.PageItems(pg, before: before, after: pg.items))
        setSelection(selPage, copies)
        changed()
    }

    func paste() {
        guard !CanvasView.clipboard.isEmpty, !pages.isEmpty else { return }
        let pi = currentPage
        let pg = pages[pi]
        var b = CanvasView.clipboard[0].bounds
        for it in CanvasView.clipboard { b = b.union(it.bounds) }
        // centra nella parte visibile della pagina
        var cy = docY(bounds.height / 2) - pageTops[pi], cx = docX(bounds.width / 2) - pageLefts[pi]
        cy = max(b.height / 2, min(pg.h - b.height / 2, cy))
        cx = max(b.width / 2, min(pg.w - b.width / 2, cx))
        let m = CGAffineTransform(translationX: cx - b.midX, y: cy - b.midY)
        let before = pg.items
        let copies: [Item] = CanvasView.clipboard.map { let c = $0.copy(); c.transform(m, scale: 1); return c }
        pg.items.append(contentsOf: copies)
        pageEdited(pg, union(copies))
        history.push(History.PageItems(pg, before: before, after: pg.items))
        setSelection(pi, copies)
        changed()
    }

    func recolorSelection(_ color: ARGB) {
        guard !selection.isEmpty, selPage >= 0 else { return }
        var before: [Item] = [], after: [Item] = []
        for it in selection {
            before.append(it.copy())
            if let s = it as? Stroke { s.color = color; s.invalidate() } else if let t = it as? TextItem { t.color = color }
            after.append(it.copy())
        }
        let pg = pages[selPage]
        pageEdited(pg, union(selection))
        history.push(History.Modify(pg, items: selection, before: before, after: after))
        liveView.inkChanged(full: true)
        changed()
    }

    func restyleSelection(_ style: UInt8) {
        guard !selection.isEmpty, selPage >= 0 else { return }
        var before: [Item] = [], after: [Item] = []
        for it in selection {
            before.append(it.copy())
            if let s = it as? Stroke, s.tool == Stroke.Tool.pen { s.style = style; s.invalidate() }
            after.append(it.copy())
        }
        let pg = pages[selPage]
        pageEdited(pg, union(selection))
        history.push(History.Modify(pg, items: selection, before: before, after: after))
        liveView.inkChanged(full: true)
        changed()
    }

    /// Sposta la selezione in primo piano o sullo sfondo.
    func arrangeSelection(front: Bool) {
        guard !selection.isEmpty, selPage >= 0 else { return }
        let pg = pages[selPage]
        let before = pg.items
        let sel = Set(selection.map { ObjectIdentifier($0) })
        let ordered = pg.items.filter { sel.contains(ObjectIdentifier($0)) }
        pg.items.removeAll { sel.contains(ObjectIdentifier($0)) }
        if front { pg.items.append(contentsOf: ordered) } else { pg.items.insert(contentsOf: ordered, at: 0) }
        pageEdited(pg, union(selection))
        history.push(History.PageItems(pg, before: before, after: pg.items))
        changed()
    }

    /// Sostituisce la selezione con una casella di testo (conversione della scrittura).
    func replaceSelectionWithText(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !selection.isEmpty, !text.isEmpty, selPage >= 0 else { return }
        let pg = pages[selPage]
        let b = selectionBounds()
        let lines = max(1, text.components(separatedBy: "\n").count)
        let t = TextItem()
        t.text = text
        t.x = b.minX
        t.y = b.minY
        t.w = max(200, min(pg.w - b.minX - 10, b.width * 1.15))
        t.size = max(14, min(90, b.height / CGFloat(lines) * 0.62))
        t.color = selection.compactMap { ($0 as? Stroke)?.color }.first ?? penColor
        t.style = textStyle
        let before = pg.items
        let dirty = union(selection)
        let idx = pg.items.firstIndex { $0 === selection[0] } ?? pg.items.count
        let gone = Set(selection.map { ObjectIdentifier($0) })
        selection.removeAll()
        pg.items.removeAll { gone.contains(ObjectIdentifier($0)) }
        pg.items.insert(t, at: max(0, min(idx, pg.items.count)))
        Renderer.measure(t)
        pageEdited(pg, dirty.union(t.bounds))
        history.push(History.PageItems(pg, before: before, after: pg.items))
        setSelection(selPage, [t])
        changed()
    }

    // MARK: - Testo

    /// Tocco (testo, nome della nota, riproduzione).
    func onTap(_ x: CGFloat, _ y: CGFloat) {
        if tt.titleTap {
            tt.titleTap = false
            if !playbackMode { onTitleTap?() }
            return
        }
        guard let (pi, pt) = screenToPage(CGPoint(x: x, y: y)) else { return }
        if playbackMode {
            if let s = strokeAt(pi, pt.x, pt.y, 14 / scale), s.recId >= 0 { onSeek?(s.recId, s.timeMs) }
            return
        }
        guard tool == .text else { return }
        let p = pages[pi]
        for it in p.items.reversed() {
            if let t = it as? TextItem, t.bounds.contains(pt) {
                if toggleCheckbox(p, t, pt.x, pt.y) { return }
                onEditText?(pi, t, false)
                return
            }
        }
        let t = newTextItem()
        if !textFree, let z = zoneOf(p, pt) {
            placeInZone(t, z, pt.y)
        } else {
            t.x = max(10, min(pt.x, p.w - 120))
            t.y = max(5, pt.y - t.size * 0.7)
            t.w = max(150, min(560, p.w - t.x - 20))
            if let lg = textGrid?(p) { t.snapToLines(lg.top, lg.step) }
        }
        ensureNextPage(pi)
        onEditText?(pi, t, true)
    }

    func newTextItem() -> TextItem {
        let t = TextItem()
        t.size = textSize
        t.style = textStyle
        t.color = penColor
        return t
    }

    private func zoneOf(_ p: Page, _ pt: CGPoint) -> TextZone? {
        guard note?.whiteboard == false, p.pdfIndex < 0 else { return nil }
        return textZones?(p).first { $0.rect.contains(pt) }
    }

    /// Mette la casella nella zona: larga quanto la zona e appoggiata alla riga più vicina a y.
    private func placeInZone(_ t: TextItem, _ z: TextZone, _ y: CGFloat) {
        let pad = 2 * Page.mm
        t.x = z.rect.minX + pad
        t.w = max(60, z.rect.width - 2 * pad)
        if z.step > 0 {
            t.lineStep = z.step * CGFloat(TextItem.linesFor(t.size, z.step))
            let kMax = max(1, Int(((z.rect.maxY - z.lineTop) / z.step + 1e-3).rounded(.down)))
            var k = Int(((y + t.size * 0.3 - z.lineTop) / z.step).rounded())
            k = max(1, min(kMax, k))
            let lineY = z.lineTop + CGFloat(k) * z.step
            t.y = lineY - z.step * 0.12 - t.firstBaseline
        } else {
            t.y = max(z.rect.minY + pad, min(y - t.size * 0.7, z.rect.maxY - t.size * 1.3))
        }
    }

    /// Scrive nella zona indicata della pagina corrente, sotto al testo che c'è già.
    func insertTextInZone(_ z: TextZone) {
        guard !pages.isEmpty else { return }
        let pi = min(currentPage, pages.count - 1)
        let p = pages[pi]
        var y = z.rect.minY
        for it in p.items {
            let b = it.bounds
            if b.intersects(z.rect) && b.maxY > y && b.maxY < z.rect.maxY { y = b.maxY }
        }
        let t = newTextItem()
        placeInZone(t, z, y + (z.step > 0 ? z.step * 0.6 : 2 * Page.mm) + t.size * 0.7)
        if y == z.rect.minY && z.step > 0 { placeInZone(t, z, z.lineTop + z.step) }
        ensureNextPage(pi)
        onEditText?(pi, t, true)
    }

    /// Tocco sul quadratino di una lista di controllo: lo spunta o lo toglie.
    private func toggleCheckbox(_ p: Page, _ t: TextItem, _ px: CGFloat, _ py: CGFloat) -> Bool {
        let storage = NSTextStorage(attributedString: Renderer.attributedText(t))
        let lm = NSLayoutManager()
        let tc = NSTextContainer(size: CGSize(width: max(10, t.w), height: .greatestFiniteMagnitude))
        tc.lineFragmentPadding = 0
        lm.addTextContainer(tc)
        storage.addLayoutManager(lm)
        let ns = t.text as NSString
        guard ns.length > 0 else { return false }
        let ly = py - t.y + Renderer.lineShift(t)
        let gi = lm.glyphIndex(for: CGPoint(x: 1, y: ly), in: tc)
        var lineRange = NSRange()
        let lfr = lm.lineFragmentRect(forGlyphAt: gi, effectiveRange: &lineRange)
        var i = lm.characterIndexForGlyph(at: lineRange.location)
        while i < ns.length && ns.character(at: i) == 32 { i += 1 }
        guard i < ns.length, ns.character(at: i) == 0x2610 || ns.character(at: i) == 0x2611 else { return false }
        let cx = t.x + lfr.minX + lm.location(forGlyphAt: lm.glyphIndexForCharacter(at: i)).x
        if px < cx - t.size * 0.4 || px > cx + t.size * 1.3 { return false }
        let before = t.copy()
        let nc = ns.character(at: i) == 0x2610 ? "\u{2611}" : "\u{2610}"
        t.text = ns.replacingCharacters(in: NSRange(location: i, length: 1), with: nc)
        history.push(History.Modify(p, items: [t], before: [before], after: [t.copy()]))
        pageEdited(p, t.bounds)
        changed()
        haptic(.tick)
        return true
    }

    /// Chiamato dall'editor alla fine della modifica di una casella di testo (before = copia di prima).
    func finishText(_ pi: Int, _ item: TextItem, isNew: Bool, before: TextItem?) {
        guard pi >= 0, pi < pages.count else { return }
        let pg = pages[pi]
        item.hidden = false
        let empty = item.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        Renderer.measure(item)
        if isNew {
            if !empty {
                let b = pg.items
                pg.items.append(item)
                history.push(History.PageItems(pg, before: b, after: pg.items))
                changed()
            }
        } else if let before {
            if empty {
                let b = pg.items
                item.restore(from: before)
                pg.items.removeAll { $0 === item }
                history.push(History.PageItems(pg, before: b, after: pg.items))
                changed()
            } else if item.text != before.text || item.style != before.style || item.size != before.size || item.color != before.color
                        || item.w != before.w || item.x != before.x || item.y != before.y || item.lineStep != before.lineStep
                        || item.runs != before.runs {
                history.push(History.Modify(pg, items: [item], before: [before], after: [item.copy()]))
                changed()
            }
        }
        pg.touch()
        layoutPageLayers()
    }

    // MARK: - Immagini

    /// Mette un'immagine (già copiata nella cartella della nota) al centro della parte visibile della pagina.
    func insertImage(file: String, pixelSize: CGSize) {
        guard !pages.isEmpty else { return }
        let pi = currentPage
        let pg = pages[pi]
        let im = ImageItem()
        im.file = file
        let bw = max(1, pixelSize.width), bh = max(1, pixelSize.height)
        var w = pg.w * 0.6, h = w * bh / bw
        if h > pg.h * 0.6 { h = pg.h * 0.6; w = h * bw / bh }
        let cy = docY(bounds.height / 2) - pageTops[pi], cx = docX(bounds.width / 2) - pageLefts[pi]
        im.w = w; im.h = h
        im.x = note?.whiteboard == true ? cx - w / 2 : (pg.w - w) / 2
        im.y = max(10, min(pg.h - h - 10, cy - h / 2))
        let before = pg.items
        pg.items.append(im)
        pageEdited(pg, im.bounds)
        history.push(History.PageItems(pg, before: before, after: pg.items))
        setSelection(pi, [im])
        changed()
    }

    // MARK: - Pagine

    func pagesChanged() {
        layoutPages()
        clearSelection()
        touchAllPages()
        changed()
    }

    private func pushPages(_ before: [Page]) {
        guard let note else { return }
        history.push(History.Pages(note, before: before, after: pages) { [weak self] in self?.pagesChanged() })
        pagesChanged()
    }

    func addPageAfter(_ i: Int, _ p: Page) {
        guard let note else { return }
        let before = pages
        let dove = min(i + 1, pages.count)
        note.pages?.insert(p, at: dove)
        pushPages(before)
        scrollToPage(i + 1)
    }

    func deletePage(_ i: Int) {
        guard let note, pages.count > 1, i >= 0, i < pages.count else { return }
        let before = pages
        note.pages?.remove(at: i)
        pushPages(before)
    }

    func duplicatePage(_ i: Int) {
        guard let note, i >= 0, i < pages.count else { return }
        let before = pages
        let copia = pages[i].deepCopy()
        note.pages?.insert(copia, at: i + 1)
        pushPages(before)
    }

    func movePage(_ from: Int, _ to: Int) {
        guard let note, to >= 0, to < pages.count, from != to, from >= 0, from < pages.count else { return }
        let before = pages
        let p = note.pages!.remove(at: from)
        note.pages?.insert(p, at: to)
        pushPages(before)
    }

    func clearPage(_ i: Int) {
        guard i >= 0, i < pages.count else { return }
        let pg = pages[i]
        if pg.items.isEmpty { return }
        let before = pg.items
        pg.items.removeAll()
        liveView.pending.removeAll { $0.page === pg }
        liveView.setNeedsDisplay()
        pageEdited(pg, nil)
        history.push(History.PageItems(pg, before: before, after: pg.items))
        changed()
    }

    // MARK: - Annulla / ripeti

    func undo() {
        clearSelection()
        if history.undo() { liveView.pending.removeAll(); liveView.setNeedsDisplay(); layoutPages(); changed() }
    }

    func redo() {
        clearSelection()
        if history.redo() { liveView.pending.removeAll(); liveView.setNeedsDisplay(); layoutPages(); changed() }
    }

    var canUndo: Bool { history.canUndo }
    var canRedo: Bool { history.canRedo }

    func changed() {
        onContentChanged?()
        onHistoryChanged?()
        layoutPageLayers()
    }

    // MARK: - Riproduzione

    /// Durante la riproduzione audio: ridisegna (i tratti già "scritti" non sono più sbiaditi).
    func playbackTick() {
        guard playbackMode else { return }
        for p in pages { invalidate(p, nil) }
    }
}

// MARK: - Testo sulle righe del foglio

extension TextItem {
    /// Distanza tra il bordo superiore della casella e la prima linea di base.
    var firstBaseline: CGFloat { Renderer.font(style: style, size: size).ascender }

    /// Porta la casella sulla riga più vicina del foglio, con l'interlinea pari alle righe.
    func snapToLines(_ top: CGFloat, _ step: CGFloat) {
        lineStep = step * CGFloat(TextItem.linesFor(size, step))
        let base = y + firstBaseline
        let k = max(0, ((base - top) / step).rounded())
        let lineY = top + k * step
        y = lineY - step * 0.12 - firstBaseline
    }
}
