import CoreGraphics
import Foundation
import UIKit

// Importazione ed esportazione PDF, sfondo delle pagine, miniature e immagini da condividere (PdfTools.java).

// MARK: - Sfondo delle pagine

/// Sfondo di una nota per la tela, le miniature e l'esportazione: pagina del PDF sorgente (source.pdf) e/o
/// modello del foglio (Templates). La carta la riempie già chi chiama (Renderer.drawBackground).
final class NoteBackground {
    let whiteboard: Bool
    let pdf: CGPDFDocument?

    init(note: Note) {
        whiteboard = note.whiteboard
        let src = note.file("source.pdf")
        if note.hasPdf, FileManager.default.fileExists(atPath: src.path), let doc = CGPDFDocument(src as CFURL) {
            if doc.isEncrypted && !doc.isUnlocked { _ = doc.unlockWithPassword("") }
            pdf = doc
        } else {
            pdf = nil
        }
    }

    /// Disegna lo sfondo di `page` limitato a `rect` (unità pagina, asse y in basso).
    func draw(_ ctx: CGContext, _ page: Page, _ rect: CGRect) {
        if page.pdfIndex >= 0, let pdf, let pg = pdf.page(at: Int(page.pdfIndex) + 1) {
            PdfTools.drawPDFPage(pg, in: ctx, size: CGSize(width: page.w, height: page.h))
            if page.template == TemplateID.blank { return }
        }
        if whiteboard {
            Templates.drawRegion(ctx, template: page.template, paper: page.paper, region: rect)
            return
        }
        if page.template != TemplateID.blank {
            Templates.drawPattern(ctx, template: page.template, paper: page.paper, w: page.w, h: page.h)
        }
        Templates.drawFrame(ctx, w: page.w, h: page.h, paper: page.paper)
    }

    var closure: Renderer.Background { { [self] c, p, r in self.draw(c, p, r) } }
}

enum PdfTools {
    static let thumbWidth = 360

    // MARK: - Pagine PDF

    /// Grandezza della pagina come si vede (cropBox ruotato secondo /Rotate).
    static func displaySize(_ pg: CGPDFPage) -> CGSize {
        let b = pg.getBoxRect(.cropBox)
        let rot = ((pg.rotationAngle % 360) + 360) % 360
        return rot % 180 == 0 ? b.size : CGSize(width: b.height, height: b.width)
    }

    /// Disegna una pagina PDF in un rettangolo (0, 0, size) di un contesto con l'asse y in basso, tenendo conto
    /// della rotazione della pagina. Resta vettoriale nei contesti PDF.
    static func drawPDFPage(_ pg: CGPDFPage, in ctx: CGContext, size: CGSize) {
        let box = pg.getBoxRect(.cropBox)
        guard box.width > 0, box.height > 0 else { return }
        let rot = ((pg.rotationAngle % 360) + 360) % 360
        let shown = displaySize(pg)
        ctx.saveGState()
        ctx.translateBy(x: 0, y: size.height)
        ctx.scaleBy(x: 1, y: -1)
        ctx.scaleBy(x: size.width / shown.width, y: size.height / shown.height)
        switch rot {
        case 90: ctx.translateBy(x: 0, y: box.width); ctx.rotate(by: -.pi / 2)
        case 180: ctx.translateBy(x: box.width, y: box.height); ctx.rotate(by: .pi)
        case 270: ctx.translateBy(x: box.height, y: 0); ctx.rotate(by: .pi / 2)
        default: break
        }
        ctx.translateBy(x: -box.minX, y: -box.minY)
        ctx.clip(to: box)
        ctx.interpolationQuality = .high
        ctx.drawPDFPage(pg)
        ctx.restoreGState()
    }

    // MARK: - Importazione

    /// Crea una nota da un PDF: una pagina per pagina del PDF, con il PDF come sfondo (source.pdf).
    @MainActor
    static func importPDF(_ url: URL, folder: String, title: String?) async throws -> String {
        var t = (title ?? url.deletingPathExtension().lastPathComponent).trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { t = "PDF importato" }
        let store = Store.shared
        let note = store.create(title: t, folder: folder)
        do {
            let src = note.file("source.pdf")
            try? FileManager.default.removeItem(at: src)
            try FileManager.default.copyItem(at: url, to: src)
            guard let doc = CGPDFDocument(src as CFURL) else { throw StoreError.badFormat("Impossibile leggere il PDF") }
            if doc.isEncrypted && !doc.isUnlocked && !doc.unlockWithPassword("") {
                throw StoreError.badFormat("Il PDF è protetto da password")
            }
            let count = doc.numberOfPages
            guard count > 0 else { throw StoreError.badFormat("Il PDF non contiene pagine") }
            var pages: [Page] = []
            for i in 0..<count {
                let pg = Page()
                pg.w = Page.width
                if let p = doc.page(at: i + 1) {
                    let s = displaySize(p)
                    pg.h = s.width > 0 ? Page.width * s.height / s.width : 1414
                } else {
                    pg.h = 1414
                }
                pg.pdfIndex = Int32(i)
                pg.template = TemplateID.blank
                pg.paper = 0xFFFFFFFF
                pages.append(pg)
            }
            note.pages = pages
            note.pageCount = pages.count
            note.hasPdf = true
            note.template = TemplateID.blank
            note.paper = 0xFFFFFFFF
            try store.save(note)
            if let img = thumbnail(note, background: NoteBackground(note: note).closure) { saveThumbnail(note, img) }
            return note.id
        } catch {
            store.delete(note)
            throw error
        }
    }

    /// PDF temporaneo con un'immagine per pagina (larghe 595 punti, come un A4), per le scansioni.
    static func makePDF(from images: [UIImage]) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("scan-\(UUID().uuidString).pdf")
        let r = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842))
        try r.writePDF(to: url) { ctx in
            for img in images {
                let w: CGFloat = 595
                let h = max(1, w * img.size.height / max(1, img.size.width))
                ctx.beginPage(withBounds: CGRect(x: 0, y: 0, width: w, height: h), pageInfo: [:])
                // JPEG: il PDF resta leggero
                let src = img.jpegData(compressionQuality: 0.82).flatMap { UIImage(data: $0) } ?? img
                src.draw(in: CGRect(x: 0, y: 0, width: w, height: h))
            }
        }
        return url
    }

    // MARK: - Esportazione

    /// Zona da esportare di una pagina: tutta la pagina, o per la lavagna solo la zona scritta.
    static func exportArea(_ page: Page, whiteboard: Bool) -> CGRect {
        guard whiteboard else { return CGRect(x: 0, y: 0, width: page.w, height: page.h) }
        var r: CGRect?
        for it in page.items {
            let b = it.bounds
            if b.isNull { continue }
            r = r?.union(b) ?? b
        }
        let a = r ?? CGRect(x: page.w / 2 - 500, y: page.h / 2 - 700, width: 1000, height: 1400)
        return a.insetBy(dx: -80, dy: -80)
    }

    /// PDF vettoriale della nota (pagine già caricate) in un file temporaneo.
    @MainActor
    static func exportPDF(_ note: Note) throws -> URL {
        guard let pages = note.pages, !pages.isEmpty else { throw StoreError.notFound }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("PDF", isDirectory: true)
            .appendingPathComponent(note.id, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(safeName(note.title) + ".pdf")
        let bg = NoteBackground(note: note).closure
        let info: [String: Any] = [kCGPDFContextTitle as String: note.title, kCGPDFContextCreator as String: "Tratto"]
        let fmt = UIGraphicsPDFRendererFormat()
        fmt.documentInfo = info
        let r = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842), format: fmt)
        defer { Templates.strokeBoost = 1; Templates.minStep = 0 }
        try r.writePDF(to: url) { ctx in
            for page in pages {
                let area = exportArea(page, whiteboard: note.whiteboard)
                // la zona scritta della lavagna diventa larga come un A4 (al massimo 1,5 volte la scala del quaderno)
                var base = 595 / area.width
                if note.whiteboard { base = min(base, 595 / Page.width * 1.5) }
                let big = max(area.width, area.height) * base
                if big > 14000 { base *= 14000 / big }
                let pw = max(1, (area.width * base).rounded()), ph = max(1, (area.height * base).rounded())
                // righe del modello spesse almeno 1 punto e mai più fitte di 4 punti
                Templates.strokeBoost = max(1, 1 / (1.1 * base))
                Templates.minStep = 4 / base
                ctx.beginPage(withBounds: CGRect(x: 0, y: 0, width: pw, height: ph), pageInfo: [:])
                CanvasView.renderPage(page, in: ctx.cgContext, scale: base, note: note, background: bg,
                                      region: note.whiteboard ? area : nil, inverted: false)
                Templates.strokeBoost = 1
                Templates.minStep = 0
            }
        }
        return url
    }

    /// Immagine PNG di una pagina da condividere (la lavagna: solo la zona scritta con il modello sotto).
    @MainActor
    static func pageImageFile(_ note: Note, page index: Int) throws -> URL {
        guard let pages = note.pages, index >= 0, index < pages.count else { throw StoreError.notFound }
        let p = pages[index]
        let bg = NoteBackground(note: note).closure
        let img: UIImage?
        if note.whiteboard {
            let area = exportArea(p, whiteboard: true)
            let sc = min(2.4, 4096 / max(area.width, area.height))
            img = CanvasView.pageImage(p, note: note, pixelWidth: max(1, Int(area.width * sc)), background: bg, region: area)
        } else {
            img = CanvasView.pageImage(p, note: note, pixelWidth: 2000, background: bg)
        }
        guard let data = img?.pngData() else { throw StoreError.writeFailed }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Condivisi", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name = note.whiteboard ? safeName(note.title) + ".png" : safeName(note.title) + " - pagina \(index + 1).png"
        let url = dir.appendingPathComponent(name)
        try data.write(to: url, options: .atomic)
        return url
    }

    static func safeName(_ s: String) -> String {
        let r = s.replacingOccurrences(of: "[\\\\/:*?\"<>|]", with: "_", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return r.isEmpty ? "Nota" : r
    }

    // MARK: - Miniature

    /// Miniatura della prima pagina (lavagna: solo la zona scritta), larga 360 pixel.
    @MainActor
    static func thumbnail(_ note: Note, background: Renderer.Background?) -> UIImage? {
        guard let page = note.pages?.first else { return nil }
        let w = CGFloat(thumbWidth)
        if note.whiteboard {
            let h = (w * 1.3).rounded()
            var r = CanvasView.contentRect(of: page, margin: 0)
                ?? CGRect(x: page.w / 2 - 500, y: page.h / 2 - 650, width: 1000, height: 1300)
            r = r.insetBy(dx: -120, dy: -120)
            let s = min(w / r.width, h / r.height)
            let view = CGRect(x: r.midX - w / 2 / s, y: r.midY - h / 2 / s, width: w / s, height: h / s)
            return CanvasView.pageImage(page, note: note, pixelWidth: thumbWidth, background: background, region: view)
        }
        return CanvasView.pageImage(page, note: note, pixelWidth: thumbWidth, background: background)
    }

    /// Scrive thumb.png nella cartella della nota, sulla coda dei salvataggi (la libreria la aspetta).
    static func saveThumbnail(_ note: Note, _ img: UIImage) {
        guard let data = img.pngData() else { return }
        let dst = note.file("thumb.png")
        Store.shared.ioQueue.async {
            try? data.write(to: dst, options: .atomic)
        }
    }

    // MARK: - Immagini

    /// Salva un'immagine nella cartella della nota come JPEG (orientamento già applicato, lato lungo ≤ 4096).
    /// Restituisce nome del file e grandezza in pixel.
    static func saveImage(_ image: UIImage, dir: URL, prefix: String = "img_") throws -> (String, CGSize) {
        let maxSide: CGFloat = 4096
        let px = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let k = min(1, maxSide / max(px.width, px.height))
        let out = CGSize(width: max(1, (px.width * k).rounded()), height: max(1, (px.height * k).rounded()))
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        fmt.opaque = false
        let flat = UIGraphicsImageRenderer(size: out, format: fmt).image { _ in
            image.draw(in: CGRect(origin: .zero, size: out))
        }
        guard let data = flat.jpegData(compressionQuality: 0.9) else { throw StoreError.writeFailed }
        let name = prefix + UUID().uuidString.lowercased() + ".jpg"
        try data.write(to: dir.appendingPathComponent(name), options: .atomic)
        return (name, out)
    }
}
