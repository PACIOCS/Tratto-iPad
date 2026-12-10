import SwiftUI
import UIKit

/// Markdown essenziale delle risposte di Gemini → testo formattato (porting di Markdown.java):
/// titoli (#), **grassetto**, *corsivo*, `codice`, elenchi puntati e numerati, citazioni, righe orizzontali.
enum Markdown {

    struct Style {
        var size: CGFloat = 16
        var ink: UIColor = Theme.ink
        var muted: UIColor = Theme.muted
        var codeBg: UIColor = Theme.dyn(0x11000000, 0x22FFFFFF)
        /// Interlinea (setLineSpacing(0, 1.25) delle risposte).
        var lineHeight: CGFloat = 1.25
        /// Rientro di un livello di elenco.
        var indent: CGFloat = 16
    }

    static func render(_ md: String, _ st: Style = Style()) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let lines = md.replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n")
        var inCode = false
        let body = UIFont.systemFont(ofSize: st.size)
        let base: [NSAttributedString.Key: Any] = [.font: body, .foregroundColor: st.ink, .paragraphStyle: para(st, 0, 0)]
        let mono = UIFont.monospacedSystemFont(ofSize: st.size * 0.92, weight: .regular)

        func append(_ s: String, _ attrs: [NSAttributedString.Key: Any] = [:]) {
            out.append(NSAttributedString(string: s, attributes: base.merging(attrs) { $1 }))
        }
        func setPara(_ from: Int, _ p: NSParagraphStyle) {
            out.addAttribute(.paragraphStyle, value: p, range: NSRange(location: from, length: out.length - from))
        }

        for (li, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") { inCode.toggle(); continue }
            var start = out.length
            if inCode {
                append(line, [.font: mono, .backgroundColor: st.codeBg])
                append("\n")
                continue
            }
            if trimmed.range(of: "^(-{3,}|\\*{3,}|_{3,})$", options: .regularExpression) != nil {
                append("———", [.foregroundColor: st.muted])
                append("\n")
                continue
            }
            let hashes = trimmed.prefix { $0 == "#" }.count
            if hashes > 0 && hashes <= 6 && trimmed.count > hashes && trimmed.dropFirst(hashes).first == " " {
                if out.length > 0 && !endsWithBlank(out) { append("\n") }
                start = out.length
                inline(out, String(trimmed.dropFirst(hashes + 1)).trimmingCharacters(in: .whitespaces), base, st, mono)
                // titoli a peso 500: la gerarchia la fanno dimensione e peso medio, non il grassetto
                let size = st.size * (hashes == 1 ? 1.25 : hashes == 2 ? 1.125 : 1)
                restyle(out, from: start, size: size, weight: .medium)
                append("\n")
                continue
            }
            let lead = line.prefix { $0 == " " || $0 == "\t" }.count
            let level = CGFloat(min(3, lead / 2))
            if trimmed.range(of: "^[-*+] ", options: .regularExpression) != nil {
                append("•\t")
                inline(out, String(trimmed.dropFirst(2)), base, st, mono)
                setPara(start, para(st, st.indent * level, st.indent * level + st.size * 1.1))
                append("\n")
                continue
            }
            if let r = trimmed.range(of: "^(\\d+)[.)] ", options: .regularExpression) {
                let num = trimmed[r].dropLast(2)
                append(num + ".\t")
                inline(out, String(trimmed[r.upperBound...]), base, st, mono)
                setPara(start, para(st, st.indent * level + 4, st.indent * (level + 1) + st.size * 0.6))
                append("\n")
                continue
            }
            if trimmed.hasPrefix("> ") {
                inline(out, String(trimmed.dropFirst(2)), base, st, mono)
                out.addAttribute(.foregroundColor, value: st.muted, range: NSRange(location: start, length: out.length - start))
                setPara(start, para(st, st.indent, st.indent))
                append("\n")
                continue
            }
            inline(out, line, base, st, mono)
            if li < lines.count - 1 { append("\n") }
        }
        while out.length > 0 && out.string.hasSuffix("\n") { out.deleteCharacters(in: NSRange(location: out.length - 1, length: 1)) }
        return out
    }

    private static func para(_ st: Style, _ first: CGFloat, _ rest: CGFloat) -> NSParagraphStyle {
        let p = NSMutableParagraphStyle()
        p.lineHeightMultiple = st.lineHeight
        p.firstLineHeadIndent = first
        p.headIndent = rest
        p.tabStops = [NSTextTab(textAlignment: .left, location: rest)]
        p.defaultTabInterval = max(1, rest)
        return p
    }

    private static func endsWithBlank(_ b: NSAttributedString) -> Bool { b.string.hasSuffix("\n\n") }

    /// Cambia grandezza e peso mantenendo grassetto/corsivo/codice già applicati.
    private static func restyle(_ out: NSMutableAttributedString, from: Int, size: CGFloat, weight: UIFont.Weight) {
        let r = NSRange(location: from, length: out.length - from)
        out.enumerateAttribute(.font, in: r) { v, sub, _ in
            guard let f = v as? UIFont else { return }
            let traits = f.fontDescriptor.symbolicTraits
            var nf: UIFont = traits.contains(.traitMonoSpace) ? .monospacedSystemFont(ofSize: size * 0.92, weight: .regular)
                : .systemFont(ofSize: size, weight: traits.contains(.traitBold) ? .bold : weight)
            if traits.contains(.traitItalic), let d = nf.fontDescriptor.withSymbolicTraits(nf.fontDescriptor.symbolicTraits.union(.traitItalic)) {
                nf = UIFont(descriptor: d, size: size)
            }
            out.addAttribute(.font, value: nf, range: sub)
        }
    }

    private static func withTrait(_ out: NSMutableAttributedString, from: Int, _ t: UIFontDescriptor.SymbolicTraits) {
        let r = NSRange(location: from, length: out.length - from)
        out.enumerateAttribute(.font, in: r) { v, sub, _ in
            guard let f = v as? UIFont, let d = f.fontDescriptor.withSymbolicTraits(f.fontDescriptor.symbolicTraits.union(t)) else { return }
            out.addAttribute(.font, value: UIFont(descriptor: d, size: f.pointSize), range: sub)
        }
    }

    /// Grassetto, corsivo e codice dentro una riga.
    private static func inline(_ out: NSMutableAttributedString, _ str: String, _ base: [NSAttributedString.Key: Any],
                               _ st: Style, _ mono: UIFont) {
        let s = Array(str)
        func find(_ mark: [Character], from: Int) -> Int? {
            guard from <= s.count - mark.count else { return nil }
            var i = from
            while i <= s.count - mark.count {
                if Array(s[i..<(i + mark.count)]) == mark { return i }
                i += 1
            }
            return nil
        }
        var plain = ""
        func flush() { if !plain.isEmpty { out.append(NSAttributedString(string: plain, attributes: base)); plain = "" } }
        var i = 0
        while i < s.count {
            if i + 1 < s.count, (s[i] == "*" && s[i + 1] == "*") || (s[i] == "_" && s[i + 1] == "_") {
                let mark = [s[i], s[i + 1]]
                if let end = find(mark, from: i + 2), end > i + 2 {
                    flush()
                    let st0 = out.length
                    inline(out, String(s[(i + 2)..<end]), base, st, mono)
                    withTrait(out, from: st0, .traitBold)
                    i = end + 2
                    continue
                }
            }
            let ch = s[i]
            if ch == "`", let end = find(["`"], from: i + 1), end > i + 1 {
                flush()
                out.append(NSAttributedString(string: String(s[(i + 1)..<end]),
                                              attributes: base.merging([.font: mono, .backgroundColor: st.codeBg]) { $1 }))
                i = end + 1
                continue
            }
            if (ch == "*" || ch == "_") && i + 1 < s.count && s[i + 1] != " " {
                let wordish = ch == "*" || i == 0 || !(s[i - 1].isLetter || s[i - 1].isNumber)
                if let end = find([ch], from: i + 1), end > i + 1, wordish, s[end - 1] != " " {
                    flush()
                    let st0 = out.length
                    out.append(NSAttributedString(string: String(s[(i + 1)..<end]), attributes: base))
                    withTrait(out, from: st0, .traitItalic)
                    i = end + 1
                    continue
                }
            }
            plain.append(ch)
            i += 1
        }
        flush()
    }

    /// Testo semplice senza simboli markdown (per salvarlo in una nota o copiarlo).
    static func plain(_ md: String) -> String {
        render(md).string.replacingOccurrences(of: "\t", with: " ")
    }
}

/// Testo Markdown selezionabile (UITextView non modificabile) che si adatta alla larghezza disponibile.
struct StudyMarkdownView: UIViewRepresentable {
    let text: NSAttributedString

    /// Testi già impaginati: la chat si ridisegna a ogni pezzo di risposta in arrivo.
    private static let cache: NSCache<NSString, NSAttributedString> = {
        let c = NSCache<NSString, NSAttributedString>()
        c.countLimit = 200
        return c
    }()

    init(_ md: String, size: CGFloat = 16) {
        let key = "\(size)|\(md)" as NSString
        if let t = Self.cache.object(forKey: key) { text = t; return }
        var st = Markdown.Style()
        st.size = size
        text = Markdown.render(md, st)
        Self.cache.setObject(text, forKey: key)
    }

    init(attributed: NSAttributedString) { text = attributed }

    func makeUIView(context: Context) -> UITextView {
        let v = UITextView()
        v.isEditable = false
        v.isSelectable = true
        v.isScrollEnabled = false
        v.backgroundColor = .clear
        v.textContainerInset = .zero
        v.textContainer.lineFragmentPadding = 0
        v.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        v.dataDetectorTypes = [.link]
        return v
    }

    func updateUIView(_ v: UITextView, context: Context) {
        if v.attributedText != text { v.attributedText = text }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        let w = proposal.width ?? 600
        guard w.isFinite, w > 0 else { return nil }
        let s = uiView.sizeThatFits(CGSize(width: w, height: .greatestFiniteMagnitude))
        return CGSize(width: w, height: ceil(s.height))
    }
}
