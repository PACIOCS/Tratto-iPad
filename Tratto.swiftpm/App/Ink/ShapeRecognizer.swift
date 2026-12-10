import CoreGraphics
import Foundation

/// Trasforma un tratto a mano libera in una forma pulita: linea, poligono, rettangolo, ellisse/cerchio, freccia.
/// Porting completo di ShapeRecognizer.java. Le forme sono punti piatti (x0, y0, x1, y1, …).
enum ShapeRecognizer {

    /// Restituisce i punti della forma riconosciuta o nil.
    /// hold = la penna è stata tenuta ferma: l'utente chiede esplicitamente una forma,
    /// quindi la linea viene accettata anche se il tratto è un po' incurvato.
    static func recognize(_ s0: Stroke, hold: Bool = false) -> [CGFloat]? {
        let s = withoutHoldTail(s0)
        let n = s.n
        if n < 4 { return nil }
        var minX = CGFloat.greatestFiniteMagnitude, minY = minX, maxX = -minX, maxY = -minX
        var len: CGFloat = 0
        for i in 0..<n {
            minX = min(minX, s.xs[i]); maxX = max(maxX, s.xs[i])
            minY = min(minY, s.ys[i]); maxY = max(maxY, s.ys[i])
            if i > 0 { len += dist(s.xs[i - 1], s.ys[i - 1], s.xs[i], s.ys[i]) }
        }
        let diag = dist(minX, minY, maxX, maxY)
        if diag < 12 { return nil }
        let endGap = dist(s.xs[0], s.ys[0], s.xs[n - 1], s.ys[n - 1])
        // lunghezza "pulita": senza il tremolio della mano (soprattutto quello mentre la penna
        // resta ferma alla fine), che allunga il tratto e lo farebbe sembrare curvo
        let cleanLen = polyLen(dp(pointsOf(s), diag * 0.02))

        // --- linea: tratto quasi dritto (anche se tremolante o incurvato dal polso).
        // La retta è quella che passa meglio tra tutti i punti (asse principale), non la corda
        // tra primo e ultimo punto: così le linee lunghe, che a mano vengono un po' ad arco,
        // e gli uncini all'inizio/fine del tratto non fanno fallire il riconoscimento.
        if endGap > 0.7 * cleanLen {
            let fit = fitLine(s)
            let span = dist(fit[0], fit[1], fit[2], fit[3])
            let meanTol: CGFloat = hold ? 0.05 : 0.04, maxTol: CGFloat = hold ? 0.14 : 0.12
            if span > 0 && fit[4] < span * meanTol && fit[5] < max(6, span * maxTol)
                && !isCorner(s, diag) && !isWave(s, span) {
                var l = [fit[0], fit[1], fit[2], fit[3]]
                snapAngle(&l)
                return l
            }
        }

        let closed = endGap < 0.3 * diag || (endGap < 0.45 * diag && len > 2.4 * diag)
        if closed {
            let cx = (minX + maxX) / 2, cy = (minY + maxY) / 2
            var rx = (maxX - minX) / 2, ry = (maxY - minY) / 2
            if rx < 3 || ry < 3 { return nil }
            let rMean = (rx + ry) / 2

            // errore medio rispetto all'ellisse inscritta nel riquadro
            var ellErr: CGFloat = 0
            for i in 0..<n {
                let dx = (s.xs[i] - cx) / rx, dy = (s.ys[i] - cy) / ry
                ellErr += abs(sqrt(dx * dx + dy * dy) - 1) * min(rx, ry)
            }
            ellErr /= CGFloat(n) * rMean

            // rettangolo orientato secondo l'asse principale del tratto
            let rect = orientedRect(s)
            let rectErr = polyErr(s, rect) / rMean

            // triangolo dai tre vertici principali
            let poly = closedPolygon(s, diag * 0.09)
            var triErr = CGFloat.greatestFiniteMagnitude
            var tri: [CGFloat]?
            if poly.count >= 3 {
                let t = flatten(bestTriangle(s), close: true)
                tri = t
                triErr = polyErr(s, t) / rMean
            }

            let best = min(ellErr, min(rectErr, triErr))
            if best > 0.2 { return nil } // scarabocchio: lascia il tratto com'è
            if best == ellErr {
                if abs(rx - ry) / max(rx, ry) < 0.18 { let r = (rx + ry) / 2; rx = r; ry = r }
                return ellipse(cx, cy, rx, ry)
            }
            if best == rectErr { return rect }
            return tri
        }

        // --- aperto: polilinea semplice o freccia
        let simp = dp(pointsOf(s), diag * 0.07)
        if simp.count == 3 {
            // angolo / "V": solo se è davvero uno spigolo (due bracci dritti), non una curva
            if isCorner(s, diag) { return flatten(simp, close: false) }
            // curva morbida senza spigolo: meglio lasciarla com'è che farne una V storta
            return nil
        }
        if simp.count >= 4 && simp.count <= 5 {
            if let a = arrow(simp) { return a }
            return flatten(simp, close: false)
        }
        return nil
    }

    /// Linea dritta tra il primo e l'ultimo punto (evidenziatore "linea retta").
    static func straight(_ s: Stroke) -> [CGFloat] {
        var l = [s.xs[0], s.ys[0], s.xs[s.n - 1], s.ys[s.n - 1]]
        snapAngle(&l)
        return l
    }

    /// Applica i punti della forma al tratto, ricampionando.
    static func apply(_ s: Stroke, _ pts: [CGFloat]) {
        var p: CGFloat = 0
        for i in 0..<s.n { p += s.ps[i] }
        p = s.n > 0 ? p / CGFloat(s.n) : 0.5
        s.clearPoints()
        var i = 0
        while i + 1 < pts.count { s.add(pts[i], pts[i + 1], p); i += 2 }
        s.uniform = true
        s.densify(4)
    }

    // ------------------------------------------------------------------

    /// Retta di regressione (asse principale) dei punti del tratto.
    /// Restituisce [x0, y0, x1, y1, scartoMedio, scartoMassimo]: gli estremi sono le proiezioni
    /// più lontane sulla retta, con (x0,y0) dalla parte in cui il tratto è cominciato.
    private static func fitLine(_ s: Stroke) -> [CGFloat] {
        let n = s.n
        var mx = 0.0, my = 0.0
        for i in 0..<n { mx += Double(s.xs[i]); my += Double(s.ys[i]) }
        mx /= Double(n); my /= Double(n)
        var sxx = 0.0, syy = 0.0, sxy = 0.0
        for i in 0..<n {
            let dx = Double(s.xs[i]) - mx, dy = Double(s.ys[i]) - my
            sxx += dx * dx; syy += dy * dy; sxy += dx * dy
        }
        let ang = 0.5 * atan2(2 * sxy, sxx - syy)
        let ux = cos(ang), uy = sin(ang)
        var tMin = Double.greatestFiniteMagnitude, tMax = -Double.greatestFiniteMagnitude, sum = 0.0, mxd = 0.0
        for i in 0..<n {
            let dx = Double(s.xs[i]) - mx, dy = Double(s.ys[i]) - my
            let t = dx * ux + dy * uy
            let d = abs(-dx * uy + dy * ux)
            tMin = min(tMin, t); tMax = max(tMax, t)
            sum += d; mxd = max(mxd, d)
        }
        let t0 = (Double(s.xs[0]) - mx) * ux + (Double(s.ys[0]) - my) * uy
        let t1 = (Double(s.xs[n - 1]) - mx) * ux + (Double(s.ys[n - 1]) - my) * uy
        var a = tMin, b = tMax
        if t0 > t1 { a = tMax; b = tMin }
        return [CGFloat(mx + ux * a), CGFloat(my + uy * a), CGFloat(mx + ux * b), CGFloat(my + uy * b),
                CGFloat(sum / Double(n)), CGFloat(mxd)]
    }

    /// Vero spigolo (una "V" voluta) e non una linea incurvata: due bracci dritti
    /// che cambiano direzione di almeno 35°.
    private static func isCorner(_ s: Stroke, _ diag: CGFloat) -> Bool {
        let simp = dp(pointsOf(s), diag * 0.07)
        if simp.count != 3 { return false }
        let a = simp[0], b = simp[1], c = simp[2]
        var turn = abs(Double(atan2(c.y - b.y, c.x - b.x) - atan2(b.y - a.y, b.x - a.x)))
        if turn > .pi { turn = 2 * .pi - turn }
        if turn * 180 / .pi < 35 { return false }
        // bracci dritti: lo scarto medio di ogni braccio è piccolo rispetto alla sua lunghezza
        var k = 0
        while k < s.n && (s.xs[k] != b.x || s.ys[k] != b.y) { k += 1 }
        // una V vera ha due bracci veri: un uncino all'inizio o alla fine non conta
        let ab = dist(a, b), bc = dist(b, c)
        if min(ab, bc) < 0.2 * (ab + bc) { return false }
        return armStraight(s, 0, k, a, b) && armStraight(s, k, s.n - 1, b, c)
    }

    /// Onda (curva a S): il tratto va sia da una parte sia dall'altra della corda in modo deciso.
    /// Una linea fatta a mano o sta da una parte sola (arco del polso) o trema attorno alla corda.
    private static func isWave(_ s: Stroke, _ span: CGFloat) -> Bool {
        let n = s.n
        // corda senza il primo e l'ultimo 8% (uncini)
        let i0 = n / 12, i1 = n - 1 - n / 12
        let ax = s.xs[i0], ay = s.ys[i0], bx = s.xs[i1], by = s.ys[i1]
        let l = dist(ax, ay, bx, by)
        if l < 1e-3 { return false }
        var pos: CGFloat = 0, neg: CGFloat = 0
        if i0 <= i1 {
            for i in i0...i1 {
                let d = ((bx - ax) * (s.ys[i] - ay) - (by - ay) * (s.xs[i] - ax)) / l
                pos = max(pos, d); neg = max(neg, -d)
            }
        }
        return min(pos, neg) > max(4, span * 0.04)
    }

    private static func armStraight(_ s: Stroke, _ from: Int, _ to: Int, _ a: CGPoint, _ b: CGPoint) -> Bool {
        let l = dist(a, b)
        if l < 1e-3 || to <= from { return true }
        var sum: CGFloat = 0
        for i in from...to { sum += segDist(s.xs[i], s.ys[i], a.x, a.y, b.x, b.y) }
        return sum / CGFloat(to - from + 1) < l * 0.04
    }

    private static func arrow(_ p: [CGPoint]) -> [CGFloat]? {
        // linea lunga + due alette corte alla fine: A-B (asta), B-C, C-D o simili
        let m = p.count
        let shaft = dist(p[0], p[1])
        var rest: CGFloat = 0
        for i in 1..<(m - 1) { rest += dist(p[i], p[i + 1]) }
        if shaft < rest * 1.2 { return nil }
        let a = p[0], b0 = p[1]
        let head = max(10, shaft * 0.18)
        var l = [a.x, a.y, b0.x, b0.y]
        snapAngle(&l)
        let b = CGPoint(x: l[2], y: l[3])
        let ang = atan2(Double(b.y - l[1]), Double(b.x - l[0]))
        let a1 = ang + .pi * 0.82, a2 = ang - .pi * 0.82
        return [l[0], l[1], b.x, b.y,
                b.x + CGFloat(cos(a1)) * head, b.y + CGFloat(sin(a1)) * head,
                b.x, b.y,
                b.x + CGFloat(cos(a2)) * head, b.y + CGFloat(sin(a2)) * head]
    }

    /// Rettangolo perfetto orientato secondo l'asse principale; se quasi dritto lo raddrizza.
    private static func orientedRect(_ s: Stroke) -> [CGFloat] {
        let n = s.n
        var mx: CGFloat = 0, my: CGFloat = 0
        for i in 0..<n { mx += s.xs[i]; my += s.ys[i] }
        mx /= CGFloat(n); my /= CGFloat(n)
        // orientamento: media degli angoli dei segmenti ridotta modulo 90°
        var sx = 0.0, sy = 0.0
        for i in 1..<n {
            let dx = Double(s.xs[i] - s.xs[i - 1]), dy = Double(s.ys[i] - s.ys[i - 1])
            let l = hypot(dx, dy)
            if l < 1e-3 { continue }
            let a = atan2(dy, dx) * 4 // periodo 90°
            sx += cos(a) * l; sy += sin(a) * l
        }
        var ang = atan2(sy, sx) / 4
        if abs(ang * 180 / .pi) < 9 { ang = 0 } // quasi dritto: raddrizza
        let c = cos(-ang), sn = sin(-ang)
        var minU = CGFloat.greatestFiniteMagnitude, maxU = -minU, minV = minU, maxV = -minU
        for i in 0..<n {
            let dx = Double(s.xs[i] - mx), dy = Double(s.ys[i] - my)
            let u = CGFloat(dx * c - dy * sn), v = CGFloat(dx * sn + dy * c)
            minU = min(minU, u); maxU = max(maxU, u); minV = min(minV, v); maxV = max(maxV, v)
        }
        let corners: [(CGFloat, CGFloat)] = [(minU, minV), (maxU, minV), (maxU, maxV), (minU, maxV), (minU, minV)]
        var out = [CGFloat](repeating: 0, count: 10)
        let c2 = cos(ang), s2 = sin(ang)
        for k in 0..<5 {
            let u = Double(corners[k].0), v = Double(corners[k].1)
            out[k * 2] = mx + CGFloat(u * c2 - v * s2)
            out[k * 2 + 1] = my + CGFloat(u * s2 + v * c2)
        }
        return out
    }

    /// Triangolo: i tre punti del tratto che massimizzano l'area.
    private static func bestTriangle(_ s: Stroke) -> [CGPoint] {
        let n = s.n
        let step = max(1, n / 60)
        var best: CGFloat = -1
        var ba = 0, bb = 0, bc = 0
        var a = 0
        while a < n {
            var b = a + step
            while b < n {
                var c = b + step
                while c < n {
                    let area = abs((s.xs[b] - s.xs[a]) * (s.ys[c] - s.ys[a]) - (s.xs[c] - s.xs[a]) * (s.ys[b] - s.ys[a]))
                    if area > best { best = area; ba = a; bb = b; bc = c }
                    c += step
                }
                b += step
            }
            a += step
        }
        return [CGPoint(x: s.xs[ba], y: s.ys[ba]), CGPoint(x: s.xs[bb], y: s.ys[bb]), CGPoint(x: s.xs[bc], y: s.ys[bc])]
    }

    /// Distanza media dei punti del tratto dal contorno del poligono chiuso pts.
    private static func polyErr(_ s: Stroke, _ pts: [CGFloat]) -> CGFloat {
        var sum: CGFloat = 0
        let m = pts.count / 2
        for i in 0..<s.n {
            var best = CGFloat.greatestFiniteMagnitude
            var k = 0
            while k + 1 < m {
                best = min(best, segDist(s.xs[i], s.ys[i], pts[k * 2], pts[k * 2 + 1], pts[k * 2 + 2], pts[k * 2 + 3]))
                k += 1
            }
            sum += best
        }
        return sum / CGFloat(max(1, s.n))
    }

    private static func ellipse(_ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat) -> [CGFloat] {
        let seg = 72
        var out = [CGFloat](repeating: 0, count: (seg + 1) * 2)
        for i in 0...seg {
            let a = Double.pi * 2 * Double(i) / Double(seg) - Double.pi / 2
            out[i * 2] = cx + CGFloat(cos(a)) * rx
            out[i * 2 + 1] = cy + CGFloat(sin(a)) * ry
        }
        return out
    }

    private static func closedPolygon(_ s: Stroke, _ eps: CGFloat) -> [CGPoint] {
        let n = s.n
        var cx: CGFloat = 0, cy: CGFloat = 0
        for i in 0..<n { cx += s.xs[i]; cy += s.ys[i] }
        cx /= CGFloat(n); cy /= CGFloat(n)
        var far = 0
        var best: CGFloat = -1
        for i in 0..<n {
            let d = dist(cx, cy, s.xs[i], s.ys[i])
            if d > best { best = d; far = i }
        }
        var pts: [CGPoint] = []
        for k in 0..<n { let i = (far + k) % n; pts.append(CGPoint(x: s.xs[i], y: s.ys[i])) }
        pts.append(CGPoint(x: s.xs[far], y: s.ys[far]))
        var simp = dp(pts, eps)
        simp.removeLast() // chiusura duplicata
        // unisci vertici troppo vicini
        var out: [CGPoint] = []
        for p in simp where out.isEmpty || dist(out[out.count - 1], p) > eps * 1.5 { out.append(p) }
        if out.count > 2 && dist(out[0], out[out.count - 1]) < eps * 1.5 { out.removeLast() }
        return out
    }

    private static func snapAngle(_ l: inout [CGFloat]) {
        let ang = atan2(Double(l[3] - l[1]), Double(l[2] - l[0])) * 180 / .pi
        let len = hypot(Double(l[2] - l[0]), Double(l[3] - l[1]))
        let snapped = (ang / 45).rounded() * 45
        let axis = Int(snapped.rounded()) % 90 == 0
        if abs(snapped - ang) < (axis ? 8 : 5) {
            let r = snapped * .pi / 180
            l[2] = l[0] + CGFloat(cos(r) * len)
            l[3] = l[1] + CGFloat(sin(r) * len)
        }
    }

    private static func flatten(_ pts: [CGPoint], close: Bool) -> [CGFloat] {
        var out: [CGFloat] = []
        out.reserveCapacity((pts.count + 1) * 2)
        for p in pts { out.append(p.x); out.append(p.y) }
        if close, let f = pts.first { out.append(f.x); out.append(f.y) }
        return out
    }

    /// Douglas-Peucker.
    private static func dp(_ pts: [CGPoint], _ eps: CGFloat) -> [CGPoint] {
        let n = pts.count
        if n < 3 { return pts }
        var keep = [Bool](repeating: false, count: n)
        keep[0] = true; keep[n - 1] = true
        // ricorsione con pila esplicita (i tratti lunghi non fanno traboccare lo stack)
        var stack = [(0, n - 1)]
        while let (a, b) = stack.popLast() {
            if b <= a + 1 { continue }
            var best: CGFloat = -1
            var idx = -1
            let pa = pts[a], pb = pts[b]
            for i in (a + 1)..<b {
                let d = segDist(pts[i].x, pts[i].y, pa.x, pa.y, pb.x, pb.y)
                if d > best { best = d; idx = i }
            }
            if best > eps {
                keep[idx] = true
                stack.append((idx, b))
                stack.append((a, idx))
            }
        }
        var out: [CGPoint] = []
        for i in 0..<n where keep[i] { out.append(pts[i]) }
        return out
    }

    /// Copia del tratto senza il gruppetto di punti finali registrati mentre la penna restava ferma
    /// (tremolio della mano): allungherebbero il tratto e sporcherebbero il riconoscimento.
    private static func withoutHoldTail(_ s: Stroke) -> Stroke {
        let n = s.n
        if n < 6 { return s }
        var minX = CGFloat.greatestFiniteMagnitude, minY = minX, maxX = -minX, maxY = -minX
        for i in 0..<n {
            minX = min(minX, s.xs[i]); maxX = max(maxX, s.xs[i])
            minY = min(minY, s.ys[i]); maxY = max(maxY, s.ys[i])
        }
        let r = max(4, dist(minX, minY, maxX, maxY) * 0.05)
        // riferimento: media degli ultimi punti (l'ultimo da solo trema)
        var lx: CGFloat = 0, ly: CGFloat = 0
        for i in (n - 5)..<n { lx += s.xs[i]; ly += s.ys[i] }
        lx /= 5; ly /= 5
        // k = primo punto da cui in poi il tratto resta tutto vicino alla fine
        // (un punto isolato più lontano è solo tremolio: ci si ferma a tre punti di fila fuori)
        var k = 0, out = 0
        var i = n - 1
        while i >= 0 {
            if dist(s.xs[i], s.ys[i], lx, ly) >= r {
                out += 1
                if out == 3 { k = i + 3; break }
            } else { out = 0 }
            i -= 1
        }
        if k >= n - 2 || k < 3 { return s }
        // il punto finale è la media del gruppetto, non l'ultimo tremolio
        var cx: CGFloat = 0, cy: CGFloat = 0
        for j in k..<n { cx += s.xs[j]; cy += s.ys[j] }
        cx /= CGFloat(n - k); cy /= CGFloat(n - k)
        let t = Stroke()
        for j in 0..<k { t.add(s.xs[j], s.ys[j], s.ps[j]) }
        t.add(cx, cy, s.ps[n - 1])
        return t
    }

    private static func pointsOf(_ s: Stroke) -> [CGPoint] {
        (0..<s.n).map { CGPoint(x: s.xs[$0], y: s.ys[$0]) }
    }

    private static func polyLen(_ p: [CGPoint]) -> CGFloat {
        var l: CGFloat = 0
        if p.count > 1 { for i in 1..<p.count { l += dist(p[i - 1], p[i]) } }
        return l
    }

    static func dist(_ ax: CGFloat, _ ay: CGFloat, _ bx: CGFloat, _ by: CGFloat) -> CGFloat { hypot(bx - ax, by - ay) }

    static func dist(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(b.x - a.x, b.y - a.y) }

    static func segDist(_ px: CGFloat, _ py: CGFloat, _ ax: CGFloat, _ ay: CGFloat, _ bx: CGFloat, _ by: CGFloat) -> CGFloat {
        let dx = bx - ax, dy = by - ay
        let l2 = dx * dx + dy * dy
        if l2 < 1e-6 { return dist(px, py, ax, ay) }
        let t = max(0, min(1, ((px - ax) * dx + (py - ay) * dy) / l2))
        return dist(px, py, ax + t * dx, ay + t * dy)
    }
}
