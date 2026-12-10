import UIKit

/// Casella di testo che non scorre mai al suo interno: cresce con il testo e resta ferma sul foglio (TextBox).
final class TextBox: UITextView {
    var onSelection: (() -> Void)?

    override init(frame: CGRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
        isScrollEnabled = false
        backgroundColor = .clear
        textContainerInset = .zero
        self.textContainer.lineFragmentPadding = 0
        autocapitalizationType = .sentences
        tintColor = Theme.accent
        accessibilityLabel = "Casella di testo"
    }

    required init?(coder: NSCoder) { fatalError() }

    override func scrollRectToVisible(_ rect: CGRect, animated: Bool) {}
}

/// Maniglia sul bordo destro della casella: trascinandola cambia la larghezza del testo.
final class TextWidthHandle: UIView {
    override init(frame: CGRect) {
        super.init(frame: CGRect(x: 0, y: 0, width: 28, height: 44))
        backgroundColor = .clear
        isAccessibilityElement = true
        accessibilityLabel = "Cambia la larghezza della casella"
    }

    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ rect: CGRect) {
        let r = CGRect(x: bounds.midX - 5, y: bounds.midY - 14, width: 10, height: 28)
        let p = UIBezierPath(roundedRect: r, cornerRadius: 5)
        Theme.surface.setFill(); p.fill()
        Theme.accent.setStroke(); p.lineWidth = 1.5; p.stroke()
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        setNeedsDisplay()
    }
}

/// Modifica delle caselle di testo sopra la tela (onEditText/commitText di EditorActivity). La casella mostra il testo
/// già formattato come sulla pagina; i pezzi formattati (TextItem.Run) stanno nel testo come attributi propri,
/// così seguono il testo mentre si scrive. Con una selezione (o il cursore dentro una parola) la formattazione
/// vale solo lì, altrimenti per tutta la casella.
@MainActor
final class TextEditController: NSObject, UITextViewDelegate {
    unowned let model: EditorModel
    var canvas: CanvasView { model.canvas }

    let box = TextBox()
    let handle = TextWidthHandle()
    private(set) var item: TextItem?
    private var before: TextItem?
    private(set) var page = 0
    private var isNew = false
    private var busy = false
    private var lastScale: CGFloat = 0

    static let kinds: [Int32] = [TextItem.bold, TextItem.italic, TextItem.underline, TextItem.strike, TextItem.highlight,
                                 TextItem.runColor, TextItem.runSize]
    static func key(_ kind: Int32) -> NSAttributedString.Key { NSAttributedString.Key("tratto.run.\(kind)") }

    init(model: EditorModel) {
        self.model = model
        super.init()
        box.delegate = self
        let pan = UIPanGestureRecognizer(target: self, action: #selector(dragHandle(_:)))
        handle.addGestureRecognizer(pan)
    }

    var isEditing: Bool { item != nil }

    // MARK: - Inizio e fine

    func begin(page pi: Int, item it: TextItem, isNew new: Bool) {
        commit()
        guard pi >= 0, pi < canvas.pages.count else { return }
        item = it
        before = it.copy() as? TextItem
        page = pi
        isNew = new
        if !new {
            canvas.textStyle = it.style
            canvas.textSize = it.size
        }
        it.hidden = true
        canvas.pageContentChanged(pi)
        lastScale = canvas.scale
        box.attributedText = display()
        let host = model.host
        host.addSubview(box)
        host.addSubview(handle)
        position()
        box.becomeFirstResponder()
        box.selectedRange = NSRange(location: (box.text as NSString).length, length: 0)
        updateTyping()
        model.textBegan()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in self?.keepCaretVisible() }
    }

    /// Chiude la casella in modifica e la consegna alla tela (che registra l'annulla).
    func commit() {
        guard let it = item else { return }
        collect(into: it)
        item = nil
        box.delegate = nil
        box.resignFirstResponder()
        box.delegate = self
        box.removeFromSuperview()
        handle.removeFromSuperview()
        canvas.finishText(page, it, isNew: isNew, before: before)
        before = nil
        model.textEnded()
    }

    private func collect(into it: TextItem) {
        it.text = box.text ?? ""
        it.runs = runsFromStorage()
    }

    // MARK: - Aspetto

    /// Testo come appare sulla pagina, alla scala della tela, con i pezzi formattati come attributi propri.
    private func display() -> NSAttributedString {
        guard let it = item else { return NSAttributedString() }
        let s = canvas.scale
        let base = Renderer.attributedText(it, shownColor: { [canvas] c in canvas.shownColor(c) })
        let m = NSMutableAttributedString(attributedString: base)
        scale(m, by: s)
        let len = m.length
        for r in it.runs {
            let a = max(0, min(len, Int(r.start))), b = max(0, min(len, Int(r.end)))
            if b > a { m.addAttribute(TextEditController.key(r.kind), value: NSNumber(value: r.value), range: NSRange(location: a, length: b - a)) }
        }
        return m
    }

    private func scale(_ m: NSMutableAttributedString, by s: CGFloat) {
        let all = NSRange(location: 0, length: m.length)
        m.enumerateAttribute(.font, in: all) { v, r, _ in
            if let f = v as? UIFont { m.addAttribute(.font, value: f.withSize(max(1, f.pointSize * s)), range: r) }
        }
        m.enumerateAttribute(.paragraphStyle, in: all) { v, r, _ in
            guard let p = (v as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle else { return }
            p.minimumLineHeight *= s
            p.maximumLineHeight *= s
            m.addAttribute(.paragraphStyle, value: p, range: r)
        }
    }

    /// Attributi del testo vuoto (carattere, colore, paragrafo della casella).
    private func baseAttributes() -> [NSAttributedString.Key: Any] {
        guard let it = item else { return [:] }
        let probe = it.copy() as! TextItem
        probe.text = " "
        probe.runs = []
        let m = NSMutableAttributedString(attributedString: Renderer.attributedText(probe, shownColor: { [canvas] c in canvas.shownColor(c) }))
        scale(m, by: canvas.scale)
        return m.attributes(at: 0, effectiveRange: nil)
    }

    /// Riapplica l'aspetto (dopo una modifica o un cambio di zoom), senza toccare testo e selezione.
    func restyle() {
        guard item != nil, box.markedTextRange == nil else { return }
        let full = display()
        let ts = box.textStorage
        guard ts.string == full.string else { return }
        let sel = box.selectedRange
        ts.beginEditing()
        full.enumerateAttributes(in: NSRange(location: 0, length: full.length)) { attrs, r, _ in
            ts.setAttributes(attrs, range: r)
        }
        ts.endEditing()
        box.selectedRange = sel
        updateTyping()
        lastScale = canvas.scale
    }

    private func updateTyping() {
        let ts = box.textStorage
        let loc = box.selectedRange.location
        if ts.length == 0 { box.typingAttributes = baseAttributes(); return }
        let at = loc > 0 ? min(loc - 1, ts.length - 1) : 0
        var a = ts.attributes(at: at, effectiveRange: nil)
        if loc == 0 {
            // all'inizio non si eredita la formattazione di una parte
            for k in TextEditController.kinds { a[TextEditController.key(k)] = nil }
            for (k, v) in baseAttributes() { a[k] = v }
        }
        box.typingAttributes = a
    }

    /// Posizione e grandezza della casella sopra la pagina.
    func position() {
        guard let it = item, page < canvas.pages.count else { return }
        let s = canvas.scale
        if abs(s - lastScale) > 1e-4 { restyle() }
        let p = canvas.pageToScreen(page, it.x, it.y)
        let w = max(20, it.w * s)
        let shift = Renderer.lineShift(it) * s
        let fit = box.sizeThatFits(CGSize(width: w, height: .greatestFiniteMagnitude))
        let h = max(fit.height, it.size * 1.4 * s)
        box.frame = CGRect(x: p.x, y: p.y - shift, width: w, height: h)
        handle.center = CGPoint(x: p.x + w, y: box.frame.minY + max(22, h / 2))
    }

    @objc private func dragHandle(_ g: UIPanGestureRecognizer) {
        guard let it = item, page < canvas.pages.count else { return }
        let s = canvas.scale
        let p = canvas.pageToScreen(page, it.x, it.y)
        let x = g.location(in: model.host).x
        let pg = canvas.pages[page]
        it.w = max(60, min(pg.w - it.x, (x - p.x) / s))
        position()
    }

    /// Se la riga in cui si scrive finisce sotto la barra o la tastiera, sposta il foglio.
    func keepCaretVisible() {
        guard item != nil, let end = box.selectedTextRange?.end else { return }
        let host = model.host
        let r = box.convert(box.caretRect(for: end), to: host)
        guard r.height.isFinite, !r.isNull else { return }
        let limit = host.bounds.height - 52 - 16
        if r.maxY > limit { canvas.panBy(0, -(r.maxY - limit + 24)); return }
        if r.minY < 8 { canvas.panBy(0, 8 - r.minY + 24) }
    }

    // MARK: - UITextViewDelegate

    func textViewDidChange(_ textView: UITextView) { changed() }

    private func changed() {
        guard let it = item else { return }
        if box.markedTextRange != nil { it.text = box.text ?? ""; position(); return }
        collect(into: it)
        restyle()
        position()
        model.textBar.rev &+= 1
        DispatchQueue.main.async { [weak self] in self?.keepCaretVisible() }
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        guard item != nil else { return }
        if box.markedTextRange == nil { updateTyping() }
        model.textBar.rev &+= 1
    }

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        guard !busy, text == "\n", range.length == 0 else { return true }
        return !continueList(at: range.location)
    }

    // MARK: - Parte del testo da formattare

    /// La selezione o la parola col cursore dentro; nil = tutta la casella.
    func formatRange() -> NSRange? {
        guard item != nil else { return nil }
        let r = box.selectedRange
        if r.location == NSNotFound { return nil }
        if r.length > 0 { return r }
        let ns = box.text as NSString
        let word = CharacterSet.alphanumerics
        func isWord(_ i: Int) -> Bool {
            guard i >= 0, i < ns.length, let u = Unicode.Scalar(ns.character(at: i)) else { return false }
            return word.contains(u)
        }
        var s = r.location, e = r.location
        while s > 0 && isWord(s - 1) { s -= 1 }
        while e < ns.length && isWord(e) { e += 1 }
        return s < r.location && e > r.location ? NSRange(location: s, length: e - s) : nil
    }

    /// Vero se ogni carattere di r ha già quel tipo di formattazione.
    private func rangeHas(_ kind: Int32, _ r: NSRange) -> Bool {
        guard r.length > 0 else { return false }
        var all = true
        box.textStorage.enumerateAttribute(TextEditController.key(kind), in: r) { v, _, stop in
            if v == nil { all = false; stop.pointee = true }
        }
        return all
    }

    func bitActive(_ bit: Int32) -> Bool {
        if canvas.textStyle & bit != 0 { return true }
        guard let r = formatRange() else { return false }
        return rangeHas(bit, r)
    }

    /// Fattore di grandezza del pezzo in cui cade la posizione (1 = come la casella).
    func sizeFactor(at pos: Int) -> CGFloat {
        let ts = box.textStorage
        guard pos >= 0, pos < ts.length, let n = ts.attribute(TextEditController.key(TextItem.runSize), at: pos, effectiveRange: nil) as? NSNumber
        else { return 1 }
        let f = CGFloat(Float(bitPattern: UInt32(bitPattern: n.int32Value)))
        return f > 0.05 && f < 20 ? f : 1
    }

    /// Grandezza mostrata nella barra, in punti.
    var shownSizePt: Int {
        var units = canvas.textSize
        if let it = item, let r = formatRange() { units = it.size * sizeFactor(at: r.location) }
        return Int((units * EditorModel.ptPerUnit).rounded())
    }

    private func runsFromStorage() -> [TextItem.Run] {
        let ts = box.textStorage
        let all = NSRange(location: 0, length: ts.length)
        var out: [TextItem.Run] = []
        for k in TextEditController.kinds {
            var cur: (s: Int, e: Int, v: Int32)?
            ts.enumerateAttribute(TextEditController.key(k), in: all) { v, r, _ in
                guard let n = v as? NSNumber else {
                    if let c = cur { out.append(TextItem.Run(start: Int32(c.s), end: Int32(c.e), kind: k, value: c.v)) }
                    cur = nil
                    return
                }
                let val = n.int32Value
                if let c = cur, c.e == r.location, c.v == val {
                    cur?.e = NSMaxRange(r)
                } else {
                    if let c = cur { out.append(TextItem.Run(start: Int32(c.s), end: Int32(c.e), kind: k, value: c.v)) }
                    cur = (r.location, NSMaxRange(r), val)
                }
            }
            if let c = cur { out.append(TextItem.Run(start: Int32(c.s), end: Int32(c.e), kind: k, value: c.v)) }
        }
        return out
    }

    private func afterFormat() {
        guard let it = item else { return }
        collect(into: it)
        restyle()
        position()
        model.textBar.rev &+= 1
    }

    // MARK: - Formattazione

    /// Grassetto, corsivo, sottolineato, barrato, evidenziato: sulla parte scelta o su tutta la casella.
    func toggleBit(_ bit: Int32) {
        guard item != nil, let r = formatRange() else {
            canvas.textStyle ^= bit
            applyStyle()
            return
        }
        let ts = box.textStorage
        let key = TextEditController.key(bit)
        if canvas.textStyle & bit != 0 {
            // era su tutta la casella: diventa un pezzo, così lo si può togliere solo da una parte
            canvas.textStyle &= ~bit
            item?.style = canvas.textStyle
            if ts.length > 0 { ts.addAttribute(key, value: NSNumber(value: Int32(0)), range: NSRange(location: 0, length: ts.length)) }
        }
        let on = rangeHas(bit, r)
        ts.removeAttribute(key, range: r)
        if !on { ts.addAttribute(key, value: NSNumber(value: Int32(0)), range: r) }
        applyStyle()
    }

    /// Colore: della parte scelta, altrimenti di tutta la casella.
    func applyColor(_ c: ARGB) {
        guard let it = item else { return }
        if let r = formatRange() {
            let key = TextEditController.key(TextItem.runColor)
            box.textStorage.removeAttribute(key, range: r)
            if c != it.color { box.textStorage.addAttribute(key, value: NSNumber(value: Int32(bitPattern: c)), range: r) }
        } else {
            it.color = c
        }
        afterFormat()
    }

    /// Un punto in più o in meno: della parte scelta (relativa alla casella) o di tutta la casella.
    func stepSize(_ dir: Int) {
        let pt = EditorModel.ptPerUnit
        if let it = item, let r = formatRange() {
            let base = it.size
            let cur = Int((base * sizeFactor(at: r.location) * pt).rounded())
            let npt = max(6, min(96, cur + dir))
            let f = CGFloat(npt) / pt / base
            let key = TextEditController.key(TextItem.runSize)
            box.textStorage.removeAttribute(key, range: r)
            if abs(f - 1) > 0.01 {
                box.textStorage.addAttribute(key, value: NSNumber(value: Int32(bitPattern: Float(f).bitPattern)), range: r)
            }
            afterFormat()
            DispatchQueue.main.async { [weak self] in self?.keepCaretVisible() }
            return
        }
        var p = Int((canvas.textSize * pt).rounded()) + dir
        p = max(6, min(96, p))
        canvas.textSize = max(10, (CGFloat(p) / pt).rounded())
        applyStyle()
    }

    /// Porta stile e grandezza correnti della tela sulla casella in modifica (applyTextStyleToEditing).
    func applyStyle() {
        model.bump()
        guard let it = item else { return }
        it.style = canvas.textStyle
        it.size = canvas.textSize
        if it.lineStep > 0, page < canvas.pages.count, let lg = canvas.textGrid?(canvas.pages[page]) {
            it.snapToLines(lg.top, lg.step)
        }
        afterFormat()
    }

    // MARK: - Liste e rientri

    private static let listRegex = try! NSRegularExpression(pattern: "^( *)(☐ |☑ |• |\\d+\\. )?")

    private func listMatch(_ line: String) -> (indent: String, prefix: String?, end: Int) {
        let ns = line as NSString
        guard let m = TextEditController.listRegex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else {
            return ("", nil, 0)
        }
        let ind = m.range(at: 1).location != NSNotFound ? ns.substring(with: m.range(at: 1)) : ""
        let pre = m.range(at: 2).location != NSNotFound ? ns.substring(with: m.range(at: 2)) : nil
        return (ind, pre, m.range.length)
    }

    private static func isNumbered(_ p: String) -> Bool { p.range(of: "^\\d+\\. $", options: .regularExpression) != nil }

    /// Tipo di lista della riga col cursore ("☐ ", "• ", "3. " …) o nil.
    var currentListType: String? {
        guard item != nil else { return nil }
        let ns = box.text as NSString
        let pos = max(0, min(ns.length, box.selectedRange.location))
        let ls = lineStart(ns, pos)
        let le = lineEnd(ns, ls)
        return listMatch(ns.substring(with: NSRange(location: ls, length: le - ls))).prefix
    }

    func listActive(_ prefix: String) -> Bool {
        guard let cur = currentListType else { return false }
        if prefix == "☐ " { return cur == "☐ " || cur == "☑ " }
        if prefix == "1. " { return TextEditController.isNumbered(cur) }
        return cur == prefix
    }

    private func lineStart(_ ns: NSString, _ pos: Int) -> Int {
        var i = min(pos, ns.length)
        while i > 0 && ns.character(at: i - 1) != 10 { i -= 1 }
        return i
    }

    private func lineEnd(_ ns: NSString, _ pos: Int) -> Int {
        var i = pos
        while i < ns.length && ns.character(at: i) != 10 { i += 1 }
        return i
    }

    private func replace(_ r: NSRange, with s: String) {
        guard let a = box.position(from: box.beginningOfDocument, offset: r.location),
              let b = box.position(from: a, offset: r.length),
              let tr = box.textRange(from: a, to: b) else { return }
        busy = true
        box.replace(tr, withText: s)
        busy = false
    }

    /// Andando a capo dentro una lista la continua; su una voce vuota la chiude. Vero se ha già fatto tutto lei.
    private func continueList(at nl: Int) -> Bool {
        let ns = box.text as NSString
        let ls = lineStart(ns, nl)
        let prev = ns.substring(with: NSRange(location: ls, length: nl - ls))
        let m = listMatch(prev)
        guard let g = m.prefix else {
            if m.indent.isEmpty { return false }
            replace(NSRange(location: nl, length: 0), with: "\n" + m.indent)
            changed()
            return true
        }
        let rest = (prev as NSString).substring(from: m.end)
        if rest.trimmingCharacters(in: .whitespaces).isEmpty {
            // voce vuota: la lista finisce
            replace(NSRange(location: ls, length: nl - ls), with: m.indent)
            changed()
            return true
        }
        var next = g
        if TextEditController.isNumbered(g), let n = Int(g.dropLast(2)) { next = "\(n + 1). " }
        else if g == "☑ " { next = "☐ " }
        replace(NSRange(location: nl, length: 0), with: "\n" + m.indent + next)
        changed()
        return true
    }

    /// Attiva o toglie una lista sulle righe selezionate.
    func toggleList(_ prefix: String) {
        guard item != nil else { return }
        let ns = box.text as NSString
        let sel = box.selectedRange
        let ls = lineStart(ns, sel.location)
        let le = lineEnd(ns, NSMaxRange(sel))
        let lines = ns.substring(with: NSRange(location: ls, length: le - ls)).components(separatedBy: "\n")
        let numbered = prefix == "1. "
        var all = true
        for l in lines {
            let g = listMatch(l).prefix
            let same = g != nil && (numbered ? TextEditController.isNumbered(g!)
                                    : prefix == "☐ " ? (g == "☐ " || g == "☑ ") : g == prefix)
            if !same { all = false }
        }
        var out: [String] = []
        for (i, l) in lines.enumerated() {
            let m = listMatch(l)
            let rest = (l as NSString).substring(from: m.end)
            out.append(m.indent + (all ? "" : numbered ? "\(i + 1). " : prefix) + rest)
        }
        let s = out.joined(separator: "\n")
        replace(NSRange(location: ls, length: le - ls), with: s)
        box.selectedRange = NSRange(location: min((box.text as NSString).length, ls + (s as NSString).length), length: 0)
        changed()
    }

    /// Rientro di quattro spazi in più o in meno sulle righe selezionate.
    func indent(_ inward: Bool) {
        guard item != nil else { return }
        let ns = box.text as NSString
        let sel = box.selectedRange
        let ls = lineStart(ns, sel.location)
        let le = lineEnd(ns, NSMaxRange(sel))
        let lines = ns.substring(with: NSRange(location: ls, length: le - ls)).components(separatedBy: "\n")
        let out = lines.map { l -> String in
            if inward { return "    " + l }
            var k = 0
            for c in l { if k < 4 && c == " " { k += 1 } else { break } }
            return String(l.dropFirst(k))
        }
        let s = out.joined(separator: "\n")
        replace(NSRange(location: ls, length: le - ls), with: s)
        box.selectedRange = NSRange(location: min((box.text as NSString).length, ls + (s as NSString).length), length: 0)
        changed()
    }

    /// Allineamento successivo: sinistra → centro → destra.
    func cycleAlign() {
        let n = (Int((canvas.textStyle >> TextItem.alignShift) & 3) + 1) % 3
        canvas.textStyle = (canvas.textStyle & ~TextItem.alignMask) | (Int32(n) << TextItem.alignShift)
        applyStyle()
    }

    func setFont(_ f: Int) {
        canvas.textStyle = (canvas.textStyle & ~TextItem.fontMask) | (Int32(f) << 8)
        applyStyle()
    }
}
