import CoreImage
import ImageIO
import UIKit

/// Disegna pagine ed elementi (porting di Renderer.java). Usato dalla tela, dalla finestra di zoom,
/// dalle miniature e dall'esportazione PDF. Tutte le coordinate sono in unità pagina e il contesto
/// ha l'asse y verso il basso (come UIKit). Va usato dal thread principale.
enum Renderer {

    /// Sfondo della pagina (modello del foglio, PDF): lo collega l'editor. rect = zona da disegnare in unità pagina.
    typealias Background = (CGContext, Page, CGRect) -> Void

    struct Options {
        /// Carta scura: l'inchiostro scuro si schiarisce mantenendo la tinta (impostato da drawPage per ogni pagina).
        var darkPaper = false
        /// Mappa tutti i colori come il filtro della modalità scura (per ciò che non passa dal filtro a pixel).
        var invertColors = false
        /// La pagina verrà invertita a pixel: le foto si disegnano già col filtro opposto e restano vere.
        var invertImages = false
        /// Immagini della nota per nome di file (nil = segnaposto grigio).
        var images: ((String) -> CGImage?)? = nil
        /// Riproduzione audio: i tratti non ancora "scritti" vengono sbiaditi.
        var faded: ((Stroke) -> Bool)? = nil
        /// Elementi da non disegnare (selezione in movimento, disegnata a parte).
        var exclude: Set<ObjectIdentifier> = []
        init() {}
    }

    // MARK: - Pagina

    /// Carta (con la grana da lavagna sulle carte scure) e poi lo sfondo dell'editor (modello o PDF).
    static func drawBackground(_ c: CGContext, _ p: Page, region: CGRect, background: Background?) {
        let r = region.intersection(CGRect(x: 0, y: 0, width: p.w, height: p.h))
        if r.isNull || r.isEmpty { return }
        c.setFillColor(CGColor.argb(p.paper))
        c.fill(r)
        if p.isDark, let g = Textures.grain {
            // grana da lavagna
            c.saveGState()
            c.clip(to: r)
            c.interpolationQuality = .none
            c.draw(g, in: CGRect(x: 0, y: 0, width: 256, height: 256), byTiling: true)
            c.restoreGState()
        }
        background?(c, p, r)
    }

    static func drawItems(_ c: CGContext, _ p: Page, region: CGRect?, _ o: Options) {
        var o = o
        o.darkPaper = p.isDark
        func visible(_ it: Item) -> Bool {
            if o.exclude.contains(ObjectIdentifier(it)) { return false }
            guard let region else { return true }
            var b = it.bounds
            if b.isNull { return false }
            if let s = it as? Stroke { b = b.insetBy(dx: -s.width * 3 - 2, dy: -s.width * 3 - 2) }
            return b.intersects(region)
        }
        // evidenziatore sotto all'inchiostro
        for it in p.items {
            if let s = it as? Stroke, s.tool == Stroke.Tool.highlighter, visible(s) {
                drawStroke(c, s, alpha: o.faded?(s) == true ? 0.15 : 1, o)
            }
        }
        for it in p.items where visible(it) {
            if let s = it as? Stroke {
                if s.tool == Stroke.Tool.highlighter { continue }
                drawStroke(c, s, alpha: o.faded?(s) == true ? 0.15 : 1, o)
            } else if let t = it as? TextItem {
                drawText(c, t, o)
            } else if let im = it as? ImageItem {
                drawImage(c, im, o)
            }
        }
    }

    /// Pagina intera (o solo region) nel contesto, in unità pagina.
    static func drawPage(_ c: CGContext, _ p: Page, region: CGRect? = nil, background: Background?, _ o: Options) {
        let full = CGRect(x: 0, y: 0, width: p.w, height: p.h)
        let r = region?.intersection(full) ?? full
        if r.isNull || r.isEmpty { return }
        c.saveGState()
        c.clip(to: r)
        drawBackground(c, p, region: r, background: background)
        drawItems(c, p, region: r, o)
        c.restoreGState()
    }

    // MARK: - Colori

    /// Inchiostro adattivo: sulle carte scure i colori scuri (che non si vedrebbero) diventano chiari, mantenendo
    /// la tinta: il nero diventa bianco, il blu scuro un blu chiaro. I colori già visibili restano come sono.
    static func ink(_ c: ARGB, _ o: Options) -> ARGB {
        var c = c
        if o.darkPaper { c = adaptive(c) }
        if o.invertColors { c = (invertColor(c) & 0x00FFFFFF) | (c & 0xFF000000) }
        return c
    }

    static func adaptive(_ c: ARGB) -> ARGB {
        let r = CGFloat((c >> 16) & 255), g = CGFloat((c >> 8) & 255), b = CGFloat(c & 255)
        let lum = (0.2126 * r + 0.7152 * g + 0.0722 * b) / 255
        if lum >= 0.38 { return c }
        var hsv = rgbToHSV(r, g, b)
        // luminosità ribaltata: più era scuro, più diventa chiaro
        hsv.2 = min(1, 0.62 + (0.38 - lum) / 0.38 * 0.33)
        hsv.1 = min(hsv.1, 0.65)
        return (c & 0xFF000000) | (hsvToRGB(hsv) & 0x00FFFFFF)
    }

    /// Colore invertito come lo produce il filtro della modalità scura delle pagine (per lo sfondo della lavagna).
    static func invertColor(_ c: ARGB) -> ARGB {
        let r = 255 - CGFloat((c >> 16) & 255), g = 255 - CGFloat((c >> 8) & 255), b = 255 - CGFloat(c & 255)
        let r2 = -0.574 * r + 1.43 * g + 0.144 * b, g2 = 0.426 * r + 0.43 * g + 0.144 * b, b2 = 0.426 * r + 1.43 * g - 0.856 * b
        func cl(_ v: CGFloat) -> ARGB { ARGB(max(0, min(255, v))) }
        return 0xFF000000 | cl(r2 * 0.86 + 30) << 16 | cl(g2 * 0.86 + 30) << 8 | cl(b2 * 0.86 + 32)
    }

    static func withAlpha(_ color: ARGB, _ mul: CGFloat) -> ARGB {
        let a = (CGFloat(color >> 24) * mul).rounded()
        return (color & 0x00FFFFFF) | ARGB(max(0, min(255, a))) << 24
    }

    static func mix(_ a: ARGB, _ b: ARGB, _ t: CGFloat) -> ARGB {
        func ch(_ v: ARGB, _ s: ARGB) -> CGFloat { CGFloat((v >> s) & 255) }
        func m(_ s: ARGB) -> ARGB { ARGB(Int(ch(a, s) + (ch(b, s) - ch(a, s)) * t)) & 255 }
        return (a & 0xFF000000) | m(16) << 16 | m(8) << 8 | m(0)
    }

    private static func rgbToHSV(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> (CGFloat, CGFloat, CGFloat) {
        let mx = max(r, g, b), mn = min(r, g, b), d = mx - mn
        var h: CGFloat = 0
        if d > 0 {
            if mx == r { h = (g - b) / d } else if mx == g { h = 2 + (b - r) / d } else { h = 4 + (r - g) / d }
            h *= 60
            if h < 0 { h += 360 }
        }
        return (h, mx == 0 ? 0 : d / mx, mx / 255)
    }

    private static func hsvToRGB(_ hsv: (CGFloat, CGFloat, CGFloat)) -> ARGB {
        let (h, s, v) = hsv
        let c = v * s, hp = (h.truncatingRemainder(dividingBy: 360)) / 60
        let x = c * (1 - abs(hp.truncatingRemainder(dividingBy: 2) - 1))
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        switch Int(hp) {
        case 0: (r, g, b) = (c, x, 0)
        case 1: (r, g, b) = (x, c, 0)
        case 2: (r, g, b) = (0, c, x)
        case 3: (r, g, b) = (0, x, c)
        case 4: (r, g, b) = (x, 0, c)
        default: (r, g, b) = (c, 0, x)
        }
        let m = v - c
        func q(_ u: CGFloat) -> ARGB { ARGB(max(0, min(255, ((u + m) * 255).rounded()))) }
        return 0xFF000000 | q(r) << 16 | q(g) << 8 | q(b)
    }

    // MARK: - Tratti

    static func drawStroke(_ c: CGContext, _ s: Stroke, alpha: CGFloat = 1, _ o: Options) {
        if s.n == 0 { return }
        c.saveGState()
        defer { c.restoreGState() }
        if s.tool == Stroke.Tool.highlighter {
            c.addPath(s.path)
            c.setLineWidth(s.width)
            c.setLineCap(.square)
            c.setLineJoin(.round)
            c.setStrokeColor(CGColor.argb(withAlpha(ink(s.color, o), 0.38 * alpha)))
            c.strokePath()
            return
        }
        let uni = s.isUniform
        switch s.style {
        case Stroke.Style.pencil:
            textured(c, s, uni, Textures.pencil, period: 128 * 0.6, color: withAlpha(ink(s.color, o), 0.92 * alpha))
        case Stroke.Style.chalk:
            textured(c, s, uni, Textures.chalk, period: 96 * 1.3, color: withAlpha(ink(s.color, o), 0.95 * alpha))
        case Stroke.Style.rainbow:
            let cols: [ARGB] = [0xFFE53935, 0xFFFB8C00, 0xFFFDD835, 0xFF43A047, 0xFF1E88E5, 0xFF8E24AA, 0xFFE53935]
            gradient(c, s, uni, cols.map { o.invertColors ? ink($0, Options.invertOnly) : $0 }, CGVector(dx: 260, dy: 140), alpha)
        case Stroke.Style.galaxy:
            let cols: [ARGB] = [0xFF1A0B3D, 0xFF4527A0, 0xFF1565C0, 0xFFAD1457, 0xFF1A0B3D]
            gradient(c, s, uni, cols.map { o.invertColors ? ink($0, Options.invertOnly) : $0 }, CGVector(dx: 320, dy: 220), alpha)
            let inv = o.invertColors ? Options.invertOnly : Options()
            sparkles(c, s, light: ink(0xFFFFFFFF, inv), dark: ink(0xFFB3E5FC, inv), alpha: alpha, every: 3)
        case Stroke.Style.glitter:
            let col = ink(s.color, o)
            plain(c, s, uni, withAlpha(col, alpha))
            sparkles(c, s, light: mix(col, 0xFFFFFFFF, 0.75), dark: mix(col, 0xFF000000, 0.35), alpha: alpha, every: 1)
        case Stroke.Style.neon:
            // alone sfumato (al posto del BlurMaskFilter: tratti concentrici trasparenti) e anima chiara
            let col = ink(s.color, o)
            c.setLineCap(.round)
            c.setLineJoin(.round)
            c.setStrokeColor(CGColor.argb(withAlpha(col, 0.27 * alpha)))
            for k in [5.4, 4.6, 3.8, 3.0, 2.2, 1.4] as [CGFloat] {
                c.addPath(s.path)
                c.setLineWidth(s.width * k)
                c.strokePath()
            }
            c.addPath(s.path)
            c.setLineWidth(s.width * 0.55)
            c.setStrokeColor(CGColor.argb(withAlpha(mix(col, 0xFFFFFFFF, 0.7), alpha)))
            c.strokePath()
        default:
            plain(c, s, uni, withAlpha(ink(s.color, o), alpha))
        }
    }

    private static func plain(_ c: CGContext, _ s: Stroke, _ uni: Bool, _ color: ARGB) {
        c.addPath(s.path)
        if uni {
            c.setLineWidth(s.width)
            c.setLineCap(.round)
            c.setLineJoin(.round)
            c.setStrokeColor(CGColor.argb(color))
            c.strokePath()
        } else {
            c.setFillColor(CGColor.argb(color))
            c.fillPath()
        }
    }

    private static func clip(_ c: CGContext, _ s: Stroke, _ uni: Bool) {
        c.addPath(s.path)
        if uni {
            c.setLineWidth(s.width)
            c.setLineCap(.round)
            c.setLineJoin(.round)
            c.replacePathWithStrokedPath()
        }
        c.clip()
    }

    private static func textured(_ c: CGContext, _ s: Stroke, _ uni: Bool, _ tex: Textures.Noise, period: CGFloat, color: ARGB) {
        guard let img = tex.image(color) else { plain(c, s, uni, color); return }
        clip(c, s, uni)
        c.interpolationQuality = .none
        c.draw(img, in: CGRect(x: 0, y: 0, width: period, height: period), byTiling: true)
    }

    /// Sfumatura lineare che si ripete (come LinearGradient con TileMode.REPEAT).
    private static func gradient(_ c: CGContext, _ s: Stroke, _ uni: Bool, _ cols: [ARGB], _ v: CGVector, _ alpha: CGFloat) {
        guard let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                 colors: cols.map { CGColor.argb($0) } as CFArray, locations: nil) else { return }
        let b = s.bounds
        clip(c, s, uni)
        c.setAlpha(alpha)
        let l2 = v.dx * v.dx + v.dy * v.dy
        var tMin = CGFloat.greatestFiniteMagnitude, tMax = -tMin
        for p in [CGPoint(x: b.minX, y: b.minY), CGPoint(x: b.maxX, y: b.minY), CGPoint(x: b.minX, y: b.maxY), CGPoint(x: b.maxX, y: b.maxY)] {
            let t = (p.x * v.dx + p.y * v.dy) / l2
            tMin = min(tMin, t); tMax = max(tMax, t)
        }
        let k0 = Int(floor(tMin)), k1 = Int(ceil(tMax))
        if k1 - k0 > 400 { return }
        for k in k0..<max(k0 + 1, k1) {
            let a = CGPoint(x: v.dx * CGFloat(k), y: v.dy * CGFloat(k)), e = CGPoint(x: a.x + v.dx, y: a.y + v.dy)
            var opts: CGGradientDrawingOptions = [.drawsAfterEndLocation]
            if k == k0 { opts.insert(.drawsBeforeStartLocation) }
            c.drawLinearGradient(g, start: a, end: e, options: opts)
        }
    }

    /// Puntini luminosi deterministici lungo il tratto (galassia, glitter).
    private static func sparkles(_ c: CGContext, _ s: Stroke, light: ARGB, dark: ARGB, alpha: CGFloat, every: Int) {
        let seed = Int32(bitPattern: Float(s.xs[0]).bitPattern) &* 19349663
        var i = 0
        while i < s.n {
            var h = (Int32(truncatingIfNeeded: i) &* 73856093) ^ seed
            h ^= Int32(bitPattern: UInt32(bitPattern: h) >> 13)
            let r1 = CGFloat(h & 1023) / 1023 - 0.5, r2 = CGFloat((h >> 10) & 1023) / 1023 - 0.5
            let wHalf = s.widthAt(i) * 0.5
            let x = s.xs[i] + r1 * wHalf * 1.6, y = s.ys[i] + r2 * wHalf * 1.6
            let rad = max(0.35, wHalf * (0.12 + CGFloat((h >> 20) & 15) / 60))
            let col = (h & 0x100000) != 0 ? light : dark
            c.setFillColor(CGColor.argb(withAlpha(col, alpha * (0.55 + CGFloat((h >> 24) & 7) / 16))))
            c.fillEllipse(in: CGRect(x: x - rad, y: y - rad, width: 2 * rad, height: 2 * rad))
            i += every
        }
    }

    // MARK: - Testo

    /// Carattere della casella (stile = bit di TextItem.style: grassetto, corsivo, font nei bit 8-11).
    static func font(style: Int32, size: CGFloat) -> UIFont {
        let size = max(1, size)
        let bold = style & TextItem.bold != 0, italic = style & TextItem.italic != 0
        var f: UIFont
        switch (style >> 8) & 15 {
        case 1: f = UIFont.systemFont(ofSize: size, weight: bold ? .bold : .regular).withDesign(.serif)
        case 2: f = UIFont.monospacedSystemFont(ofSize: size, weight: bold ? .bold : .regular)
        case 3: f = UIFont(name: bold ? "SnellRoundhand-Bold" : "SnellRoundhand", size: size) ?? .systemFont(ofSize: size)
        case 4: f = UIFont.systemFont(ofSize: size, weight: bold ? .bold : .regular, width: .condensed)
        default: f = UIFont.systemFont(ofSize: size, weight: bold ? .bold : .regular)
        }
        if italic, let d = f.fontDescriptor.withSymbolicTraits(f.fontDescriptor.symbolicTraits.union(.traitItalic)) {
            f = UIFont(descriptor: d, size: size)
        }
        return f
    }

    /// Testo formattato della casella (stile di tutta la casella + pezzi formattati). shownColor converte i colori
    /// (nil = inchiostro adattivo secondo le opzioni).
    static func attributedText(_ t: TextItem, _ o: Options = Options(), shownColor: ((ARGB) -> ARGB)? = nil) -> NSAttributedString {
        func col(_ c: ARGB) -> UIColor { UIColor(argb: shownColor?(c) ?? ink(c, o)) }
        let para = NSMutableParagraphStyle()
        para.alignment = t.align == 1 ? .center : t.align == 2 ? .right : .left
        para.lineBreakMode = .byWordWrapping
        if t.lineStep > 0 { para.minimumLineHeight = t.lineStep; para.maximumLineHeight = t.lineStep }
        var base: [NSAttributedString.Key: Any] = [
            .font: font(style: t.style, size: t.size), .foregroundColor: col(t.color), .paragraphStyle: para
        ]
        if t.style & TextItem.underline != 0 { base[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        if t.style & TextItem.strike != 0 { base[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        if t.style & TextItem.highlight != 0 { base[.backgroundColor] = col(TextItem.highlightColor) }
        let s = NSMutableAttributedString(string: t.text, attributes: base)
        let len = (t.text as NSString).length
        // prima grandezza e stile dei caratteri, poi il resto (che non cambia il font)
        let sorted = t.runs.sorted { ($0.kind == TextItem.runSize ? 0 : 1) < ($1.kind == TextItem.runSize ? 0 : 1) }
        for r in sorted {
            let a = max(0, min(len, Int(r.start))), b = max(0, min(len, Int(r.end)))
            if b <= a { continue }
            let range = NSRange(location: a, length: b - a)
            switch r.kind {
            case TextItem.bold, TextItem.italic, TextItem.runSize:
                s.enumerateAttribute(.font, in: range) { v, sub, _ in
                    guard let f = v as? UIFont else { return }
                    var st = t.style, size = f.pointSize
                    if f.fontDescriptor.symbolicTraits.contains(.traitBold) { st |= TextItem.bold }
                    if f.fontDescriptor.symbolicTraits.contains(.traitItalic) { st |= TextItem.italic }
                    if r.kind == TextItem.runSize {
                        let k = r.factor
                        if k > 0.05 && k < 20 { size *= k }
                    } else { st |= r.kind }
                    s.addAttribute(.font, value: font(style: st, size: size), range: sub)
                }
            case TextItem.underline: s.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: range)
            case TextItem.strike: s.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: range)
            case TextItem.highlight: s.addAttribute(.backgroundColor, value: col(TextItem.highlightColor), range: range)
            case TextItem.runColor: s.addAttribute(.foregroundColor, value: col(ARGB(bitPattern: r.value)), range: range)
            default: break
            }
        }
        return s
    }

    /// Spostamento verso l'alto del disegno quando l'interlinea segue le righe del foglio: così la prima linea
    /// di base resta a firstBaseline dal bordo superiore, come su Android.
    static func lineShift(_ t: TextItem) -> CGFloat {
        guard t.lineStep > 0 else { return 0 }
        let f = font(style: t.style, size: t.size)
        return max(0, t.lineStep - (f.ascender - f.descender))
    }

    /// Altezza del testo impaginato (aggiorna anche t.measuredHeight).
    @discardableResult static func measure(_ t: TextItem) -> CGFloat {
        let str = attributedText(t)
        let r = str.boundingRect(with: CGSize(width: max(10, t.w), height: .greatestFiniteMagnitude),
                                 options: [.usesLineFragmentOrigin], context: nil)
        let h = max(t.size * 1.2, ceil(r.height) - lineShift(t))
        t.measuredHeight = h
        return h
    }

    static func drawText(_ c: CGContext, _ t: TextItem, _ o: Options) {
        if t.hidden || t.text.isEmpty { return }
        let str = attributedText(t, o)
        let w = max(10, t.w)
        let r = str.boundingRect(with: CGSize(width: w, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin], context: nil)
        let shift = lineShift(t)
        t.measuredHeight = max(t.size * 1.2, ceil(r.height) - shift)
        UIGraphicsPushContext(c)
        str.draw(with: CGRect(x: t.x, y: t.y - shift, width: w, height: ceil(r.height) + 2), options: [.usesLineFragmentOrigin], context: nil)
        UIGraphicsPopContext()
    }

    // MARK: - Immagini

    static func drawImage(_ c: CGContext, _ im: ImageItem, _ o: Options) {
        let r = im.bounds
        if let img = o.images?(im.file) {
            c.saveGState()
            c.interpolationQuality = .high
            c.translateBy(x: r.minX, y: r.maxY)
            c.scaleBy(x: 1, y: -1)
            c.draw(img, in: CGRect(x: 0, y: 0, width: r.width, height: r.height))
            c.restoreGState()
        } else {
            c.setFillColor(CGColor.argb(0x22000000))
            c.fill(r)
        }
    }

    // MARK: - Filtri della modalità scura (a pixel)

    /// Matrice (righe R, G, B, A da 5 valori come ColorMatrix di Android) del filtro delle pagine invertite.
    static let pageInvertMatrix: [CGFloat] = {
        let inv: [CGFloat] = [-1, 0, 0, 0, 255, 0, -1, 0, 0, 255, 0, 0, -1, 0, 255, 0, 0, 0, 1, 0]
        let hue: [CGFloat] = [-0.574, 1.43, 0.144, 0, 0, 0.426, 0.43, 0.144, 0, 0, 0.426, 1.43, -0.856, 0, 0, 0, 0, 0, 1, 0]
        let soft: [CGFloat] = [0.86, 0, 0, 0, 30, 0, 0.86, 0, 0, 30, 0, 0, 0.86, 0, 32, 0, 0, 0, 1, 0]
        return concat(soft, concat(hue, inv))
    }()

    /// Filtro opposto per le foto delle pagine invertite (le due inversioni si annullano).
    static let imageInvertMatrix: [CGFloat] = [
        0.66744, -1.66279, -0.16744, 0, 290.21860,
        -0.49535, -0.50000, -0.16744, 0, 290.21860,
        -0.49535, -1.66279, 0.99535, 0, 287.89302,
        0, 0, 0, 1, 0]

    /// a·b (prima b, poi a), matrici 4x5.
    private static func concat(_ a: [CGFloat], _ b: [CGFloat]) -> [CGFloat] {
        var out = [CGFloat](repeating: 0, count: 20)
        for r in 0..<4 {
            for col in 0..<5 {
                var v: CGFloat = col == 4 ? a[r * 5 + 4] : 0
                for k in 0..<4 { v += a[r * 5 + k] * b[k * 5 + col] }
                out[r * 5 + col] = v
            }
        }
        return out
    }

    private static let ciContext = CIContext(options: [.workingColorSpace: NSNull(), .outputColorSpace: NSNull()])

    /// Applica una matrice di colore (come ColorMatrixColorFilter) a un'immagine.
    static func apply(_ m: [CGFloat], to img: CGImage) -> CGImage? {
        let ci = CIImage(cgImage: img, options: [.colorSpace: NSNull()])
        guard let f = CIFilter(name: "CIColorMatrix") else { return nil }
        f.setValue(ci, forKey: kCIInputImageKey)
        f.setValue(CIVector(x: m[0], y: m[1], z: m[2], w: m[3]), forKey: "inputRVector")
        f.setValue(CIVector(x: m[5], y: m[6], z: m[7], w: m[8]), forKey: "inputGVector")
        f.setValue(CIVector(x: m[10], y: m[11], z: m[12], w: m[13]), forKey: "inputBVector")
        f.setValue(CIVector(x: m[15], y: m[16], z: m[17], w: m[18]), forKey: "inputAVector")
        f.setValue(CIVector(x: m[4] / 255, y: m[9] / 255, z: m[14] / 255, w: m[19] / 255), forKey: "inputBiasVector")
        guard let out = f.outputImage else { return nil }
        return ciContext.createCGImage(out, from: ci.extent, format: .BGRA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
    }

    /// Immagine come la mostra la modalità scura delle pagine (per miniature e anteprime).
    static func invertedForDarkMode(_ img: CGImage) -> CGImage? { apply(pageInvertMatrix, to: img) }

    // MARK: - Bitmap

    static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

    /// Contesto bitmap con l'asse y verso il basso, pronto per disegnare in unità pagina con la scala data.
    static func bitmapContext(width: Int, height: Int) -> CGContext? {
        let ctx = CGContext(data: nil, width: max(1, width), height: max(1, height), bitsPerComponent: 8, bytesPerRow: 0,
                            space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        ctx?.translateBy(x: 0, y: CGFloat(height))
        ctx?.scaleBy(x: 1, y: -1)
        return ctx
    }

    /// Disegna una zona della pagina in un'immagine (tessere della tela, finestra di zoom, miniature).
    /// invert = modalità scura delle pagine (filtro a pixel, con le foto che restano vere).
    static func renderRegion(_ p: Page, region: CGRect, pixelScale s: CGFloat, background: Background?,
                             _ o: Options, invert: Bool, items: Bool = true) -> CGImage? {
        let w = Int((region.width * s).rounded(.up)), h = Int((region.height * s).rounded(.up))
        guard w > 0, h > 0, let ctx = bitmapContext(width: w, height: h) else { return nil }
        ctx.scaleBy(x: s, y: s)
        ctx.translateBy(x: -region.minX, y: -region.minY)
        var o = o
        o.invertImages = invert
        UIGraphicsPushContext(ctx)
        if items { drawPage(ctx, p, region: region, background: background, o) }
        else {
            ctx.saveGState()
            ctx.clip(to: region)
            drawBackground(ctx, p, region: region, background: background)
            ctx.restoreGState()
        }
        UIGraphicsPopContext()
        guard let img = ctx.makeImage() else { return nil }
        return invert ? (apply(pageInvertMatrix, to: img) ?? img) : img
    }
}

extension Renderer.Options {
    static var invertOnly: Renderer.Options { var o = Renderer.Options(); o.invertColors = true; return o }
}

private extension UIFont {
    func withDesign(_ d: UIFontDescriptor.SystemDesign) -> UIFont {
        guard let desc = fontDescriptor.withDesign(d) else { return self }
        return UIFont(descriptor: desc, size: pointSize)
    }
}

// MARK: - Texture (rumore uguale a quello di Android: stesso generatore di java.util.Random)

enum Textures {
    /// java.util.Random, per avere esattamente la stessa grana dell'app Android.
    struct JavaRandom {
        private var seed: Int64
        init(_ s: Int64) { seed = (s ^ 0x5DEECE66D) & ((1 << 48) - 1) }
        mutating func next(_ bits: Int) -> Int32 {
            seed = (seed &* 0x5DEECE66D &+ 0xB) & ((1 << 48) - 1)
            return Int32(truncatingIfNeeded: seed >> (48 - bits))
        }
        mutating func nextFloat() -> Float { Float(next(24)) / Float(1 << 24) }
        mutating func nextInt(_ bound: Int32) -> Int32 {
            if (bound & -bound) == bound { return Int32(truncatingIfNeeded: (Int64(bound) * Int64(next(31))) >> 31) }
            var bits: Int32, val: Int32
            repeat {
                bits = next(31)
                val = bits % bound
            } while bits &- val &+ (bound &- 1) < 0
            return val
        }
    }

    /// Rumore in scala di alfa (come Bitmap ALPHA_8 di Renderer.noise) e le sue versioni colorate.
    final class Noise {
        let size: Int
        let alpha: [UInt8]
        private let cache = NSCache<NSNumber, CGImage>()

        init(size: Int, seed: Int64, min: Int32, max: Int32, holes: Float) {
            self.size = size
            var r = JavaRandom(seed)
            var px = [UInt8](repeating: 0, count: size * size)
            for i in 0..<px.count {
                px[i] = r.nextFloat() < holes ? 0 : UInt8(min + r.nextInt(max - min + 1))
            }
            alpha = px
        }

        /// Tessera colorata (premoltiplicata) del rumore.
        func image(_ color: ARGB) -> CGImage? {
            let key = NSNumber(value: color)
            if let i = cache.object(forKey: key) { return i }
            let ca = UInt32(color >> 24), cr = UInt32((color >> 16) & 255), cg = UInt32((color >> 8) & 255), cb = UInt32(color & 255)
            var data = [UInt8](repeating: 0, count: size * size * 4)
            for i in 0..<(size * size) {
                let a = UInt32(alpha[i]) * ca / 255
                data[i * 4] = UInt8(cb * a / 255)
                data[i * 4 + 1] = UInt8(cg * a / 255)
                data[i * 4 + 2] = UInt8(cr * a / 255)
                data[i * 4 + 3] = UInt8(a)
            }
            let img: CGImage? = data.withUnsafeMutableBytes { buf in
                let ctx = CGContext(data: buf.baseAddress, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4,
                                    space: Renderer.sRGB,
                                    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
                return ctx?.makeImage()
            }
            if let img { cache.setObject(img, forKey: key) }
            return img
        }
    }

    static let pencil = Noise(size: 128, seed: 7, min: 70, max: 255, holes: 0.18)
    static let chalk = Noise(size: 96, seed: 13, min: 150, max: 255, holes: 0.38)
    /// Grana delle carte scure (bianco a 0x16 di alfa, come il Paint di drawBackground).
    static let grain: CGImage? = Noise(size: 256, seed: 21, min: 0, max: 40, holes: 0.5).image(0x16FFFFFF)
}

// MARK: - Immagini della nota

/// Carica le immagini della cartella della nota in background (ridotte a 2048 px) e le tiene in cache.
final class NoteImages {
    private let cache = NSCache<NSString, CGImage>()
    private var pending = Set<String>()
    private let queue = DispatchQueue(label: "tratto.images", qos: .userInitiated)
    var dir: URL?
    /// Chiamata sul thread principale quando un'immagine è pronta.
    var onLoaded: ((String) -> Void)?

    init() { cache.totalCostLimit = 160 * 1024 * 1024 }

    /// Immagine (anche invertita per le pagine in modalità scura), oppure nil se sta ancora caricando.
    func get(_ file: String, inverted: Bool = false) -> CGImage? {
        let key = (inverted ? "inv:" : "") + file
        if let i = cache.object(forKey: key as NSString) { return i }
        if inverted, let base = cache.object(forKey: file as NSString) {
            guard let inv = Renderer.apply(Renderer.imageInvertMatrix, to: base) else { return base }
            cache.setObject(inv, forKey: key as NSString, cost: inv.bytesPerRow * inv.height)
            return inv
        }
        guard let dir, pending.insert(file).inserted else { return nil }
        let url = dir.appendingPathComponent(file)
        queue.async { [weak self] in
            let img = NoteImages.load(url, maxSize: 2048)
            DispatchQueue.main.async {
                guard let self else { return }
                self.pending.remove(file)
                if let img { self.cache.setObject(img, forKey: file as NSString, cost: img.bytesPerRow * img.height) }
                self.onLoaded?(file)
            }
        }
        return nil
    }

    /// Caricamento sincrono (per esportazione e miniature).
    static func load(_ url: URL, maxSize: Int) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                     kCGImageSourceCreateThumbnailWithTransform: true,
                                     kCGImageSourceShouldCacheImmediately: true,
                                     kCGImageSourceThumbnailMaxPixelSize: maxSize]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }

    func removeAll() { cache.removeAllObjects() }
}
