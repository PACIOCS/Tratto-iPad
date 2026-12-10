import SwiftUI
import UIKit

/// Icone a tratto disegnate in codice su una griglia 24×24, scalata nel riquadro richiesto: porting di Icons.java
/// con gli stessi nomi ("pen", "eraser", "folder", …). Solo primitive Core Graphics, nessuna risorsa esterna.
///
/// Uso:
/// - SwiftUI: `IconView("pen", size: 20, color: Color(uiColor: Theme.ink))` oppure `IconShape("pen").fill(...)`
/// - UIKit:   `Icons.image("pen", size: 20, color: Theme.ink)` (UIImage) o `Icons.draw(ctx, "pen", in: rect, color:)`
enum Icons {
    /// Spessore del tratto in unità di griglia.
    static let strokeWidth: CGFloat = 1.8

    /// Tutti i nomi disponibili.
    static let names = ["back", "undo", "redo", "pen", "highlighter", "eraser", "lasso", "text", "image", "shapes", "laser",
                        "zoom", "mic", "stop", "play", "pause", "plus", "minus", "more", "share", "pages", "paper", "close",
                        "search", "pdf", "folder", "trash", "star", "star_filled", "hand", "check", "copy", "duplicate", "cut",
                        "paste", "palette", "settings", "chevron_left", "chevron_right", "chevron_down", "arrow_right",
                        "arrow_return", "strike", "checklist", "bullets", "numbers", "indent", "outdent", "align_left",
                        "align_center", "align_right", "board", "sheet_lines", "sheet_grid", "sheet_dots", "import", "scan",
                        "templates", "grid", "list", "sort", "bold", "italic", "underline", "rect_select", "free_select",
                        "color_drop", "ruler", "record_dot", "sparkle", "bring_front", "send_back"]

    /// Un pezzo dell'icona: percorso (griglia 24×24) disegnato a tratto oppure pieno (FILL_AND_STROKE di Android).
    struct Op {
        enum Mode { case stroke(CGFloat, dash: [CGFloat]?), fill(CGFloat) }
        let path: CGPath
        let mode: Mode
    }

    private static var cache: [String: [Op]] = [:]
    private static var outlineCache: [String: CGPath] = [:]
    private static let lock = NSLock()

    /// I pezzi dell'icona nella griglia 24×24.
    static func ops(_ name: String) -> [Op] {
        lock.lock(); defer { lock.unlock() }
        if let o = cache[name] { return o }
        var b = Builder()
        b.build(name)
        cache[name] = b.ops
        return b.ops
    }

    /// Sagoma piena dell'icona (tratti già trasformati in contorni) nella griglia 24×24.
    static func outline(_ name: String) -> CGPath {
        lock.lock()
        if let p = outlineCache[name] { lock.unlock(); return p }
        lock.unlock()
        var parts: [CGPath] = []
        for op in ops(name) {
            switch op.mode {
            case .stroke(let w, let dash):
                var p = op.path
                if let dash { p = p.copy(dashingWithPhase: 0, lengths: dash) }
                parts.append(p.copy(strokingWithWidth: w, lineCap: .round, lineJoin: .round, miterLimit: 10))
            case .fill(let w):
                parts.append(op.path)
                parts.append(op.path.copy(strokingWithWidth: w, lineCap: .round, lineJoin: .round, miterLimit: 10))
            }
        }
        var result: CGPath = CGMutablePath()
        if #available(iOS 16.0, macCatalyst 16.0, *) {
            for p in parts { result = result.union(p, using: .winding) }
        } else {
            let m = CGMutablePath()
            for p in parts { m.addPath(p) }
            result = m
        }
        lock.lock(); outlineCache[name] = result; lock.unlock()
        return result
    }

    /// Disegna l'icona nel riquadro con il colore dato (come Icons.draw di Android).
    static func draw(_ c: CGContext, _ name: String, in box: CGRect, color: UIColor) {
        guard box.width > 0, box.height > 0 else { return }
        c.saveGState()
        c.translateBy(x: box.minX, y: box.minY)
        c.scaleBy(x: box.width / 24, y: box.height / 24)
        c.setStrokeColor(color.cgColor)
        c.setFillColor(color.cgColor)
        c.setLineCap(.round)
        c.setLineJoin(.round)
        for op in ops(name) {
            c.addPath(op.path)
            switch op.mode {
            case .stroke(let w, let dash):
                c.setLineWidth(w)
                c.setLineDash(phase: 0, lengths: dash ?? [])
                c.strokePath()
            case .fill(let w):
                c.setLineWidth(w)
                c.setLineDash(phase: 0, lengths: [])
                c.drawPath(using: .fillStroke)
            }
        }
        c.restoreGState()
    }

    /// L'icona come UIImage (per UIKit, menu, pulsanti di sistema).
    static func image(_ name: String, size: CGFloat = 24, color: UIColor = .black, template: Bool = false) -> UIImage {
        let f = UIGraphicsImageRendererFormat.preferred()
        f.opaque = false
        let img = UIGraphicsImageRenderer(size: CGSize(width: size, height: size), format: f).image { ctx in
            draw(ctx.cgContext, name, in: CGRect(x: 0, y: 0, width: size, height: size), color: color)
        }
        return template ? img.withRenderingMode(.alwaysTemplate) : img
    }

    // MARK: - Costruzione dei percorsi (stesse coordinate di Icons.java)

    private struct Builder {
        var ops: [Op] = []
        /// Trasformazione corrente (save/translate/rotate/scale di Canvas).
        var m = CGAffineTransform.identity
        var stack: [CGAffineTransform] = []
        var fillWidth: CGFloat = 0.6
        var strokeW: CGFloat = Icons.strokeWidth
        var dash: [CGFloat]?

        mutating func save() { stack.append(m) }
        mutating func restore() { m = stack.popLast() ?? .identity }
        mutating func translate(_ x: CGFloat, _ y: CGFloat) { m = m.translatedBy(x: x, y: y) }
        mutating func rotate(_ deg: CGFloat, _ px: CGFloat = 0, _ py: CGFloat = 0) {
            m = m.translatedBy(x: px, y: py).rotated(by: deg * .pi / 180).translatedBy(x: -px, y: -py)
        }
        mutating func scale(_ sx: CGFloat, _ sy: CGFloat, _ px: CGFloat, _ py: CGFloat) {
            m = m.translatedBy(x: px, y: py).scaledBy(x: sx, y: sy).translatedBy(x: -px, y: -py)
        }

        mutating func stroke(_ p: CGPath) {
            var t = m
            ops.append(Op(path: p.copy(using: &t) ?? p, mode: .stroke(strokeW, dash: dash)))
        }
        mutating func fill(_ p: CGPath) {
            var t = m
            ops.append(Op(path: p.copy(using: &t) ?? p, mode: .fill(fillWidth)))
        }

        mutating func line(_ x1: CGFloat, _ y1: CGFloat, _ x2: CGFloat, _ y2: CGFloat) {
            let p = CGMutablePath()
            p.move(to: CGPoint(x: x1, y: y1)); p.addLine(to: CGPoint(x: x2, y: y2))
            stroke(p)
        }
        mutating func poly(_ close: Bool, _ pts: CGFloat...) {
            let p = CGMutablePath()
            p.move(to: CGPoint(x: pts[0], y: pts[1]))
            var i = 2
            while i + 1 < pts.count { p.addLine(to: CGPoint(x: pts[i], y: pts[i + 1])); i += 2 }
            if close { p.closeSubpath() }
            stroke(p)
        }
        static func rr(_ l: CGFloat, _ t: CGFloat, _ r: CGFloat, _ b: CGFloat, _ rad: CGFloat) -> CGPath {
            let rect = CGRect(x: l, y: t, width: r - l, height: b - t)
            let rr = min(rad, rect.width / 2, rect.height / 2)
            return CGPath(roundedRect: rect, cornerWidth: rr, cornerHeight: rr, transform: nil)
        }
        mutating func rrect(_ l: CGFloat, _ t: CGFloat, _ r: CGFloat, _ b: CGFloat, _ rad: CGFloat) {
            stroke(Builder.rr(l, t, r, b, rad))
        }
        mutating func frrect(_ l: CGFloat, _ t: CGFloat, _ r: CGFloat, _ b: CGFloat, _ rad: CGFloat) {
            fill(Builder.rr(l, t, r, b, rad))
        }
        static func circlePath(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) -> CGPath {
            CGPath(ellipseIn: CGRect(x: cx - r, y: cy - r, width: 2 * r, height: 2 * r), transform: nil)
        }
        mutating func circle(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) { stroke(Builder.circlePath(cx, cy, r)) }
        mutating func dot(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat) { fill(Builder.circlePath(cx, cy, r)) }

        /// arcTo di Android su un ovale circolare: angoli in gradi, in senso orario sullo schermo.
        static func arc(_ p: CGMutablePath, _ l: CGFloat, _ t: CGFloat, _ r: CGFloat, _ b: CGFloat,
                        _ start: CGFloat, _ sweep: CGFloat, forceMove: Bool) {
            let c = CGPoint(x: (l + r) / 2, y: (t + b) / 2), rad = (r - l) / 2
            let a0 = start * .pi / 180, a1 = (start + sweep) * .pi / 180
            let first = CGPoint(x: c.x + cos(a0) * rad, y: c.y + sin(a0) * rad)
            if forceMove || p.isEmpty { p.move(to: first) } else { p.addLine(to: first) }
            p.addArc(center: c, radius: rad, startAngle: a0, endAngle: a1, clockwise: sweep < 0)
        }

        mutating func build(_ name: String) {
            typealias P = CGMutablePath
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
            switch name {
            case "back":
                line(19, 12, 5, 12)
                poly(false, 11, 6, 5, 12, 11, 18)
            case "undo":
                undo()
            case "redo":
                save(); scale(-1, 1, 12, 12); undo(); restore()
            case "pen":
                poly(true, 4, 16, 15, 5, 19, 9, 8, 20, 4, 20)
                line(12.5, 7.5, 16.5, 11.5)
            case "highlighter":
                save()
                translate(1, -1.5); rotate(40, 12, 12)
                rrect(8.5, 2.5, 15.5, 11.5, 1.5)
                poly(true, 8.5, 11.5, 15.5, 11.5, 14.5, 15, 9.5, 15)
                let p = P()
                p.move(to: pt(10.2, 15)); p.addLine(to: pt(13.8, 15)); p.addLine(to: pt(13.8, 17.6)); p.addLine(to: pt(10.2, 19))
                p.closeSubpath()
                fill(p)
                restore()
                line(11.5, 21, 20, 21)
            case "eraser":
                save()
                translate(1, -1.5); rotate(45, 12, 12)
                rrect(7.5, 5, 16.5, 19, 2)
                line(7.5, 13, 16.5, 13)
                // metà inferiore piena, angoli arrotondati solo in basso
                let p = P()
                p.move(to: pt(7.5, 13)); p.addLine(to: pt(16.5, 13)); p.addLine(to: pt(16.5, 17))
                p.addArc(tangent1End: pt(16.5, 19), tangent2End: pt(14.5, 19), radius: 2)
                p.addLine(to: pt(9.5, 19))
                p.addArc(tangent1End: pt(7.5, 19), tangent2End: pt(7.5, 17), radius: 2)
                p.closeSubpath()
                fill(p)
                restore()
                line(12.5, 21, 20.5, 21)
            case "lasso":
                stroke(CGPath(ellipseIn: CGRect(x: 3, y: 3.5, width: 18, height: 11), transform: nil))
                let p = P()
                p.move(to: pt(7.5, 13.6)); p.addCurve(to: pt(7.8, 21), control1: pt(5.2, 15.8), control2: pt(9.6, 17.6))
                stroke(p)
            case "text":
                line(5, 5, 19, 5); line(5, 5, 5, 7.5); line(19, 5, 19, 7.5); line(12, 5, 12, 19); line(9, 19, 15, 19)
            case "image":
                rrect(3, 4, 21, 20, 2.5)
                circle(8.5, 9.5, 1.6)
                poly(false, 3.5, 18, 9.5, 12.5, 13, 16, 15.5, 13.5, 20.5, 18.5)
            case "shapes":
                poly(true, 12, 3, 17, 11, 7, 11)
                rrect(3.5, 13.5, 10.5, 20.5, 1)
                circle(17, 17, 3.6)
            case "laser":
                save()
                rotate(-45, 12, 12)
                rrect(9.5, 9, 14.5, 22, 2.2)
                line(12, 9, 12, 4.5)
                restore()
                dot(19, 5, 1.8)
            case "zoom":
                circle(10, 10, 6.5)
                line(14.8, 14.8, 20.5, 20.5)
                rrect(7.4, 7.4, 12.6, 12.6, 0.6)
            case "mic":
                rrect(9, 3, 15, 14, 3)
                let p = P()
                Builder.arc(p, 6, 5, 18, 17, 0, 180, forceMove: true)
                stroke(p)
                line(12, 17, 12, 21)
                line(8.5, 21, 15.5, 21)
            case "stop":
                frrect(6, 6, 18, 18, 2)
            case "play":
                let p = P()
                p.move(to: pt(8, 5)); p.addLine(to: pt(19, 12)); p.addLine(to: pt(8, 19)); p.closeSubpath()
                fillWidth = Icons.strokeWidth
                fill(p)
            case "pause":
                frrect(6.5, 5, 10, 19, 1)
                frrect(14, 5, 17.5, 19, 1)
            case "plus":
                line(12, 5, 12, 19); line(5, 12, 19, 12)
            case "minus":
                line(5, 12, 19, 12)
            case "more":
                dot(12, 5.5, 1.7); dot(12, 12, 1.7); dot(12, 18.5, 1.7)
            case "share":
                poly(false, 8.5, 9.5, 6, 9.5, 6, 20.5, 18, 20.5, 18, 9.5, 15.5, 9.5)
                line(12, 3.5, 12, 14)
                poly(false, 8.5, 7, 12, 3.5, 15.5, 7)
            case "pages":
                rrect(4, 7, 16, 21, 1.5)
                poly(false, 8, 7, 8, 3, 20, 3, 20, 17, 16, 17)
            case "paper":
                rrect(5, 3, 19, 21, 2)
                line(8.5, 8, 15.5, 8); line(8.5, 12, 15.5, 12); line(8.5, 16, 13, 16)
            case "close":
                line(6, 6, 18, 18); line(18, 6, 6, 18)
            case "search":
                circle(10.5, 10.5, 6.5)
                line(15.3, 15.3, 20.5, 20.5)
            case "pdf":
                poly(true, 6, 3, 14, 3, 19, 8, 19, 21, 6, 21)
                poly(false, 14, 3, 14, 8, 19, 8)
                line(12.5, 11, 12.5, 18)
                poly(false, 9.5, 15, 12.5, 18, 15.5, 15)
            case "folder":
                poly(true, 3, 5.5, 9, 5.5, 11, 8, 21, 8, 21, 19, 3, 19)
            case "trash":
                line(4, 6.5, 20, 6.5)
                poly(false, 9.5, 6.5, 9.5, 4, 14.5, 4, 14.5, 6.5)
                poly(false, 6, 6.5, 7, 20.5, 17, 20.5, 18, 6.5)
                line(10, 10.5, 10, 16.5)
                line(14, 10.5, 14, 16.5)
            case "star":
                stroke(Builder.star())
            case "star_filled":
                fillWidth = Icons.strokeWidth
                fill(Builder.star())
            case "hand":
                stroke(Builder.hand())
            case "check":
                poly(false, 4.5, 12.5, 9.5, 17.5, 19.5, 6.5)
            case "copy":
                rrect(8, 8, 20, 20, 2)
                poly(false, 8, 16, 4, 16, 4, 4, 16, 4, 16, 8)
            case "duplicate":
                rrect(8, 8, 20, 20, 2)
                poly(false, 8, 16, 4, 16, 4, 4, 16, 4, 16, 8)
                line(14, 11.5, 14, 16.5)
                line(11.5, 14, 16.5, 14)
            case "cut":
                circle(6.5, 17.5, 2.8)
                circle(17.5, 17.5, 2.8)
                line(8.5, 15.5, 17, 4)
                line(15.5, 15.5, 7, 4)
            case "paste":
                rrect(5, 4.5, 19, 21, 2)
                frrect(8.5, 2.5, 15.5, 6.5, 1.2)
                line(8.5, 11, 15.5, 11)
                line(8.5, 15, 13.5, 15)
            case "palette":
                let p = P()
                p.move(to: pt(12, 3))
                p.addCurve(to: pt(3, 12), control1: pt(6.5, 3), control2: pt(3, 7))
                p.addCurve(to: pt(12, 21), control1: pt(3, 17), control2: pt(7, 21))
                p.addCurve(to: pt(13.6, 18.6), control1: pt(13.6, 21), control2: pt(14.2, 19.8))
                p.addCurve(to: pt(15.4, 15.6), control1: pt(13, 17.4), control2: pt(13.6, 15.6))
                p.addLine(to: pt(17, 15.6))
                p.addCurve(to: pt(21, 11.5), control1: pt(19.4, 15.6), control2: pt(21, 13.8))
                p.addCurve(to: pt(12, 3), control1: pt(21, 6.8), control2: pt(17, 3))
                p.closeSubpath()
                stroke(p)
                dot(7.5, 11.5, 1.3); dot(9.5, 7.5, 1.3); dot(14, 7, 1.3); dot(17.2, 10.5, 1.3)
            case "settings":
                stroke(Builder.gear())
                circle(12, 12, 3)
            case "chevron_left":
                poly(false, 15, 5, 8, 12, 15, 19)
            case "chevron_right":
                poly(false, 9, 5, 16, 12, 9, 19)
            case "chevron_down":
                poly(false, 5, 9, 12, 16, 19, 9)
            case "arrow_right":
                line(5, 12, 19, 12)
                poly(false, 13, 6, 19, 12, 13, 18)
            case "arrow_return":
                let p = P()
                p.move(to: pt(19, 5)); p.addLine(to: pt(19, 11))
                p.addQuadCurve(to: pt(15, 15), control: pt(19, 15))
                p.addLine(to: pt(5, 15))
                stroke(p)
                poly(false, 9, 11, 5, 15, 9, 19)
            case "strike":
                let p = P()
                p.move(to: pt(16.5, 6.5)); p.addCurve(to: pt(8, 7.5), control1: pt(15, 4.5), control2: pt(9, 4))
                p.addCurve(to: pt(12, 11), control1: pt(7.5, 9.5), control2: pt(10, 10.5))
                p.move(to: pt(13.5, 13.5)); p.addCurve(to: pt(12, 19.5), control1: pt(17, 15), control2: pt(16.5, 19.5))
                p.addCurve(to: pt(7.5, 17), control1: pt(9.5, 19.5), control2: pt(8, 18.5))
                stroke(p)
                line(4, 12.2, 20, 12.2)
            case "checklist":
                circle(12, 12, 8.5)
                poly(false, 8, 12.3, 11, 15.2, 16.3, 9.3)
            case "bullets":
                dot(5, 6.5, 1.3); dot(5, 12, 1.3); dot(5, 17.5, 1.3)
                line(9, 6.5, 20, 6.5); line(9, 12, 20, 12); line(9, 17.5, 20, 17.5)
            case "numbers":
                line(5, 4.5, 5, 9)
                poly(false, 3.5, 14, 4.5, 13, 6, 13.2, 6.3, 14.5, 3.5, 18, 6.5, 18)
                line(10, 6.5, 20, 6.5); line(10, 12, 20, 12); line(10, 17.5, 20, 17.5)
            case "indent":
                line(4, 5, 20, 5); line(11, 10, 20, 10); line(11, 14, 20, 14); line(4, 19, 20, 19)
                poly(false, 4, 9, 7, 12, 4, 15)
            case "outdent":
                line(4, 5, 20, 5); line(11, 10, 20, 10); line(11, 14, 20, 14); line(4, 19, 20, 19)
                poly(false, 7, 9, 4, 12, 7, 15)
            case "align_left":
                line(4, 6, 20, 6); line(4, 10, 14, 10); line(4, 14, 20, 14); line(4, 18, 14, 18)
            case "align_center":
                line(4, 6, 20, 6); line(7, 10, 17, 10); line(4, 14, 20, 14); line(7, 18, 17, 18)
            case "align_right":
                line(4, 6, 20, 6); line(10, 10, 20, 10); line(4, 14, 20, 14); line(10, 18, 20, 18)
            case "board":
                rrect(3, 4, 21, 16, 1.5)
                line(8, 16, 6, 21)
                line(16, 16, 18, 21)
                dot(8, 8.5, 1); dot(12, 8.5, 1); dot(16, 8.5, 1)
                dot(8, 12, 1); dot(12, 12, 1); dot(16, 12, 1)
            case "sheet_lines":
                rrect(5, 3, 19, 21, 1.5)
                line(8, 8, 16, 8); line(8, 12, 16, 12); line(8, 16, 16, 16)
            case "sheet_grid":
                rrect(4, 4, 20, 20, 1.5)
                line(9.3, 4, 9.3, 20); line(14.7, 4, 14.7, 20)
                line(4, 9.3, 20, 9.3); line(4, 14.7, 20, 14.7)
            case "sheet_dots":
                rrect(5, 3, 19, 21, 1.5)
                for yy in 0..<3 { for xx in 0..<2 { dot(9.5 + CGFloat(xx) * 5, 8 + CGFloat(yy) * 4.5, 1) } }
            case "import":
                poly(false, 4, 14, 4, 20, 20, 20, 20, 14)
                line(12, 3, 12, 15)
                poly(false, 8, 11, 12, 15, 16, 11)
            case "scan":
                poly(false, 3, 8, 3, 3, 8, 3)
                poly(false, 16, 3, 21, 3, 21, 8)
                poly(false, 21, 16, 21, 21, 16, 21)
                poly(false, 8, 21, 3, 21, 3, 16)
                line(8, 9, 16, 9); line(8, 12, 16, 12); line(8, 15, 13, 15)
            case "templates":
                rrect(3, 4, 21, 20, 1.5)
                line(3, 9, 21, 9)
                line(10, 9, 10, 20)
            case "grid":
                rrect(4, 4, 10.5, 10.5, 1.5)
                rrect(13.5, 4, 20, 10.5, 1.5)
                rrect(4, 13.5, 10.5, 20, 1.5)
                rrect(13.5, 13.5, 20, 20, 1.5)
            case "list":
                line(9, 6, 20, 6); line(9, 12, 20, 12); line(9, 18, 20, 18)
                dot(4.8, 6, 1.2); dot(4.8, 12, 1.2); dot(4.8, 18, 1.2)
            case "sort":
                line(4, 6, 20, 6); line(4, 12, 15, 12); line(4, 18, 10, 18)
            case "bold":
                strokeW = 2.3
                let p = P()
                p.move(to: pt(7, 4)); p.addLine(to: pt(12.5, 4))
                Builder.arc(p, 8.75, 4, 16.25, 11.5, -90, 180, forceMove: false)
                p.addLine(to: pt(7, 11.5))
                p.move(to: pt(7, 11.5)); p.addLine(to: pt(13.5, 11.5))
                Builder.arc(p, 9.25, 11.5, 17.75, 20, -90, 180, forceMove: false)
                p.addLine(to: pt(7, 20)); p.addLine(to: pt(7, 4))
                stroke(p)
                strokeW = Icons.strokeWidth
            case "italic":
                line(10, 4, 18, 4); line(6, 20, 14, 20); line(14, 4, 10, 20)
            case "underline":
                let p = P()
                p.move(to: pt(7, 4)); p.addLine(to: pt(7, 11))
                Builder.arc(p, 7, 6, 17, 16, 180, -180, forceMove: false)
                p.addLine(to: pt(17, 4))
                stroke(p)
                line(5, 20, 19, 20)
            case "rect_select":
                dash = [2.4, 2.6]
                rrect(4, 4, 20, 20, 1.5)
                dash = nil
            case "free_select":
                dash = [2.4, 2.6]
                let p = P()
                p.move(to: pt(12, 4))
                p.addCurve(to: pt(20, 11), control1: pt(17, 3), control2: pt(21, 6.5))
                p.addCurve(to: pt(13, 18), control1: pt(19, 15.5), control2: pt(15, 15))
                p.addCurve(to: pt(4, 15.5), control1: pt(11, 21), control2: pt(5, 20.5))
                p.addCurve(to: pt(12, 4), control1: pt(3, 10.5), control2: pt(7, 5))
                p.closeSubpath()
                stroke(p)
                dash = nil
            case "color_drop":
                let p = P()
                p.move(to: pt(12, 3))
                p.addCurve(to: pt(5.5, 14.5), control1: pt(12, 3), control2: pt(5.5, 10))
                p.addCurve(to: pt(12, 21), control1: pt(5.5, 18.1), control2: pt(8.4, 21))
                p.addCurve(to: pt(18.5, 14.5), control1: pt(15.6, 21), control2: pt(18.5, 18.1))
                p.addCurve(to: pt(12, 3), control1: pt(18.5, 10), control2: pt(12, 3))
                p.closeSubpath()
                stroke(p)
            case "ruler":
                save()
                rotate(-45, 12, 12)
                rrect(2.5, 8.5, 21.5, 15.5, 1.5)
                for i in 0..<5 {
                    let x = 6 + CGFloat(i) * 3
                    line(x, 8.5, x, i % 2 == 0 ? 12 : 10.8)
                }
                restore()
            case "record_dot":
                dot(12, 12, 6.5)
            case "sparkle":
                stroke(Builder.sparkle(10.5, 13, 8, 1.6))
                fillWidth = 1
                fill(Builder.sparkle(18.5, 5, 3, 0.6))
            case "bring_front":
                rrect(3.5, 3.5, 13.5, 13.5, 1.5)
                frrect(10.5, 10.5, 20.5, 20.5, 1.5)
            case "send_back":
                frrect(3.5, 3.5, 13.5, 13.5, 1.5)
                rrect(10.5, 10.5, 20.5, 20.5, 1.5)
            default:
                break
            }
        }

        mutating func undo() {
            poly(false, 9, 4, 4, 9, 9, 14)
            let p = CGMutablePath()
            p.move(to: CGPoint(x: 4, y: 9))
            p.addLine(to: CGPoint(x: 14.5, y: 9))
            p.addCurve(to: CGPoint(x: 20, y: 14.5), control1: CGPoint(x: 17.6, y: 9), control2: CGPoint(x: 20, y: 11.4))
            p.addCurve(to: CGPoint(x: 14.5, y: 20), control1: CGPoint(x: 20, y: 17.6), control2: CGPoint(x: 17.6, y: 20))
            p.addLine(to: CGPoint(x: 11, y: 20))
            stroke(p)
        }

        /// Stella a 5 punte.
        static func star() -> CGPath {
            let p = CGMutablePath()
            let cx: CGFloat = 12, cy: CGFloat = 12.8, ro: CGFloat = 9.5, ri: CGFloat = 4.3
            for i in 0..<10 {
                let a = (-90 + CGFloat(i) * 36) * .pi / 180
                let r = i % 2 == 0 ? ro : ri
                let q = CGPoint(x: cx + cos(a) * r, y: cy + sin(a) * r)
                if i == 0 { p.move(to: q) } else { p.addLine(to: q) }
            }
            p.closeSubpath()
            return p
        }

        /// Ingranaggio a 8 denti.
        static func gear() -> CGPath {
            let p = CGMutablePath()
            let cx: CGFloat = 12, cy: CGFloat = 12, ro: CGFloat = 9.5, ri: CGFloat = 7.2
            var first = true
            for i in 0..<8 {
                let a = CGFloat(i) * 45
                let ang = [a - 17, a - 9, a + 9, a + 17], rad = [ri, ro, ro, ri]
                for k in 0..<4 {
                    let t = ang[k] * .pi / 180
                    let q = CGPoint(x: cx + cos(t) * rad[k], y: cy + sin(t) * rad[k])
                    if first { p.move(to: q); first = false } else { p.addLine(to: q) }
                }
            }
            p.closeSubpath()
            return p
        }

        /// Mano con l'indice alzato ("disegna col dito").
        static func hand() -> CGPath {
            let p = CGMutablePath()
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
            p.move(to: pt(9, 15.3))
            p.addLine(to: pt(9, 4.5))
            arc(p, 9, 3, 12, 6, 180, 180, forceMove: false)      // punta dell'indice
            p.addLine(to: pt(12, 11))
            arc(p, 12, 9.5, 15, 12.5, 180, 180, forceMove: false) // nocca medio
            arc(p, 15, 10.5, 18, 13.5, 180, 180, forceMove: false) // nocca anulare
            p.addLine(to: pt(18, 16))
            p.addCurve(to: pt(13, 21), control1: pt(18, 19.5), control2: pt(15.5, 21))
            p.addLine(to: pt(12, 21))
            p.addCurve(to: pt(6.5, 18), control1: pt(9.5, 21), control2: pt(8, 20))
            p.addLine(to: pt(4.4, 15))                            // pollice
            p.addCurve(to: pt(5.1, 12.8), control1: pt(3.9, 14.2), control2: pt(4.2, 13.1))
            p.addCurve(to: pt(7.4, 13.5), control1: pt(5.9, 12.5), control2: pt(6.8, 12.8))
            p.closeSubpath()
            return p
        }

        /// Stella a quattro punte con i lati incurvati.
        static func sparkle(_ cx: CGFloat, _ cy: CGFloat, _ r: CGFloat, _ k: CGFloat) -> CGPath {
            let p = CGMutablePath()
            p.move(to: CGPoint(x: cx, y: cy - r))
            p.addQuadCurve(to: CGPoint(x: cx + r, y: cy), control: CGPoint(x: cx + k, y: cy - k))
            p.addQuadCurve(to: CGPoint(x: cx, y: cy + r), control: CGPoint(x: cx + k, y: cy + k))
            p.addQuadCurve(to: CGPoint(x: cx - r, y: cy), control: CGPoint(x: cx - k, y: cy + k))
            p.addQuadCurve(to: CGPoint(x: cx, y: cy - r), control: CGPoint(x: cx - k, y: cy - k))
            p.closeSubpath()
            return p
        }
    }
}

/// L'icona come `Shape` SwiftUI (sagoma piena: si colora con `.fill`).
struct IconShape: Shape {
    let name: String
    init(_ name: String) { self.name = name }

    func path(in rect: CGRect) -> Path {
        var t = CGAffineTransform(translationX: rect.minX, y: rect.minY).scaledBy(x: rect.width / 24, y: rect.height / 24)
        let p = Icons.outline(name)
        return Path(p.copy(using: &t) ?? p)
    }
}

/// Icona SwiftUI pronta: quadrata, del lato e colore indicati.
struct IconView: View {
    let name: String
    var size: CGFloat = 20
    var color: Color = Color(uiColor: Theme.ink)

    init(_ name: String, size: CGFloat = 20, color: Color = Color(uiColor: Theme.ink)) {
        self.name = name; self.size = size; self.color = color
    }

    var body: some View {
        IconShape(name).fill(color).frame(width: size, height: size).accessibilityHidden(true)
    }
}
