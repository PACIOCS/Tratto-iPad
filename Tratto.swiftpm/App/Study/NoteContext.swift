import PDFKit
import UIKit

/// Prepara una nota per Gemini (porting di NoteContext.java): ogni pagina diventa un'immagine JPEG (così si legge
/// anche la scrittura a mano, i disegni e lo sfondo PDF); si aggiungono il testo delle caselle e, su iPad/iPhone,
/// anche il testo riconosciuto dalla scrittura a mano (Vision), come aiuto alla lettura delle immagini.
@MainActor
enum NoteContext {
    /// Pagine inviate al massimo in una richiesta (oltre, le immagini diventano troppo pesanti).
    static let maxPages = 40
    /// Pagine al massimo da riconoscere al momento (le altre solo se già nell'indice), per non far aspettare troppo.
    static let maxFreshRecognition = 6
    private static let width = 1100

    final class Pages {
        var jpegBase64: [String] = []
        var typedText = ""
        var inkText = ""
        var from = 0, to = 0
        var truncated = false
    }

    /// Pagine from…to (comprese, da 0).
    /// images = false (Apple Intelligence): niente immagini, e tutta la scrittura viene riconosciuta come testo.
    static func render(_ note: Note, from: Int, to: Int, images: Bool = true) async -> Pages {
        let out = Pages()
        guard let pages = note.pages, !pages.isEmpty else { return out }
        let from = max(0, min(from, pages.count - 1))
        var to = max(from, min(to, pages.count - 1))
        if to - from + 1 > maxPages { to = from + maxPages - 1; out.truncated = true }
        out.from = from
        out.to = to
        let pdf = note.hasPdf ? PDFDocument(url: note.file("source.pdf")) : nil
        let bg = background(note, pdf)
        var typed = "", ink = ""
        var fresh = 0
        for i in from...to {
            let p = pages[i]
            if images, let jpg = image(note, p, bg)?.jpegData(compressionQuality: 0.78) {
                out.jpegBase64.append(jpg.base64EncodedString())
            }
            let pt = p.items.compactMap { ($0 as? TextItem)?.text.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            if !pt.isEmpty { typed += "[Pagina \(i + 1)]\n" + pt.joined(separator: "\n") + "\n" }
            let hw = await StudyIndex.handwriting(p, note: note, recognize: !images || fresh < maxFreshRecognition)
            if hw.fresh { fresh += 1 }
            if let t = hw.text, !t.isEmpty { ink += "[Pagina \(i + 1)]\n" + t + "\n" }
            await Task.yield()
        }
        out.typedText = typed
        out.inkText = ink
        return out
    }

    /// Modello del foglio (o pagina PDF) sotto all'inchiostro, come lo disegna l'editor.
    static func background(_ note: Note, _ pdf: PDFDocument?) -> Renderer.Background {
        { ctx, page, rect in
            if page.pdfIndex >= 0, let pdf, let pp = pdf.page(at: Int(page.pdfIndex)) {
                let box = pp.bounds(for: .cropBox)
                guard box.width > 0, box.height > 0 else { return }
                ctx.saveGState()
                ctx.translateBy(x: 0, y: page.h)
                ctx.scaleBy(x: page.w / box.width, y: -page.h / box.height)
                ctx.translateBy(x: -box.minX, y: -box.minY)
                pp.draw(with: .cropBox, to: ctx)
                ctx.restoreGState()
            } else if note.whiteboard || max(page.w, page.h) >= Note.whiteboardSize {
                Templates.drawRegion(ctx, template: page.template, paper: page.paper, region: rect)
            } else {
                Templates.drawPattern(ctx, template: page.template, paper: page.paper, w: page.w, h: page.h)
                Templates.drawFrame(ctx, w: page.w, h: page.h, paper: page.paper)
            }
        }
    }

    private static func image(_ note: Note, _ p: Page, _ bg: @escaping Renderer.Background) -> UIImage? {
        if note.whiteboard { return whiteboardImage(note, p, bg) }
        let w = width
        var h = max(1, Int((CGFloat(w) * p.h / p.w).rounded()))
        if h > w * 3 { h = w * 3 } // pagine lunghe: basta la parte alta in buona risoluzione
        guard let ctx = Renderer.bitmapContext(width: w, height: h) else { return nil }
        CanvasView.renderPage(p, in: ctx, scale: CGFloat(w) / p.w, note: note, background: bg)
        return ctx.makeImage().map { UIImage(cgImage: $0) }
    }

    /// Lavagna: solo la zona scritta.
    private static func whiteboardImage(_ note: Note, _ p: Page, _ bg: @escaping Renderer.Background) -> UIImage? {
        var area: CGRect?
        for it in p.items {
            let b = it.bounds
            if b.isNull { continue }
            area = area?.union(b) ?? b
        }
        var a = area ?? CGRect(x: p.w / 2 - 500, y: p.h / 2 - 700, width: 1000, height: 1400)
        a = a.insetBy(dx: -60, dy: -60)
        let sc = min(1.6, 1600 / max(a.width, a.height))
        let w = max(1, Int(a.width * sc)), h = max(1, Int(a.height * sc))
        guard let ctx = Renderer.bitmapContext(width: w, height: h) else { return nil }
        CanvasView.renderPage(p, in: ctx, scale: sc, note: note, background: bg, region: a)
        return ctx.makeImage().map { UIImage(cgImage: $0) }
    }

    /// Materiale in solo testo (per Apple Intelligence): scrittura riconosciuta e caselle di testo, pagina per pagina.
    static func materialText(note: Note?, title: String, pages: Pages) -> String {
        let range = pages.from == pages.to ? "la pagina \(pages.from + 1)" : "le pagine da \(pages.from + 1) a \(pages.to + 1)"
        var s = "Materiale di studio: nota «" + (note?.title ?? title) + "», " + range + "."
        if pages.inkText.isEmpty && pages.typedText.isEmpty {
            return s + "\n(Nelle pagine non c'è testo leggibile: forse solo disegni, o la scrittura non è stata riconosciuta.)"
        }
        if !pages.inkText.isEmpty {
            s += "\n\nTesto riconosciuto automaticamente dalla scrittura a mano (può contenere errori di lettura):\n" + pages.inkText
        }
        if !pages.typedText.isEmpty { s += "\n\nTesto scritto da tastiera:\n" + pages.typedText }
        return s
    }

    /// Aggiunge le pagine al turno: prima una riga che le descrive, poi le immagini, poi il testo.
    static func addTo(_ t: Gemini.Turn, note: Note?, title: String, pages: Pages) {
        let range = pages.from == pages.to ? "la pagina \(pages.from + 1)" : "le pagine da \(pages.from + 1) a \(pages.to + 1)"
        t.text("Materiale di studio: nota «" + (note?.title ?? title) + "», " + range + " (immagini qui sotto, una per pagina, "
            + "con scrittura a mano, disegni ed eventuale PDF di sfondo).")
        for jpg in pages.jpegBase64 { t.inline("image/jpeg", jpg) }
        if !pages.typedText.isEmpty { t.text("Testo scritto da tastiera nelle stesse pagine:\n" + pages.typedText) }
        if !pages.inkText.isEmpty {
            t.text("Testo riconosciuto automaticamente dalla scrittura a mano nelle stesse pagine (può contenere errori di "
                + "lettura: in caso di dubbio fanno fede le immagini):\n" + pages.inkText)
        }
    }
}
