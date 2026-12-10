import UIKit
import Vision

/// Riconoscimento della scrittura a mano (al posto di ML Kit di Ink.java): i tratti vengono disegnati in nero su
/// bianco e letti con Vision. Righe dall'alto in basso unite con "\n"; l'evidenziatore viene ignorato.
enum InkRecognizer {

    /// Riconosce i tratti (selezione del lazo, "In testo"). La risposta arriva sul thread principale.
    static func recognize(_ strokes: [Stroke], languages: [String] = ["it-IT", "en-US"],
                          completion: @escaping (String?, Error?) -> Void) {
        let ink = strokes.filter { $0.tool != Stroke.Tool.highlighter && $0.n > 0 }
        guard !ink.isEmpty, let img = image(of: ink) else { completion("", nil); return }
        DispatchQueue.global(qos: .userInitiated).async {
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            req.usesLanguageCorrection = true
            req.recognitionLanguages = languages
            do {
                try VNImageRequestHandler(cgImage: img, options: [:]).perform([req])
                let obs = (req.results ?? []).sorted { $0.boundingBox.midY > $1.boundingBox.midY }
                let text = obs.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
                DispatchQueue.main.async { completion(text.trimmingCharacters(in: .whitespacesAndNewlines), nil) }
            } catch {
                DispatchQueue.main.async { completion(nil, error) }
            }
        }
    }

    /// Testo di una pagina (scrittura riconosciuta + caselle di testo), per l'indice di ricerca.
    static func recognizePage(_ page: Page, completion: @escaping (String) -> Void) {
        let strokes = page.items.compactMap { $0 as? Stroke }
        let texts = page.items.compactMap { ($0 as? TextItem)?.text.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        recognize(strokes) { s, _ in
            completion(([s ?? ""] + texts).filter { !$0.isEmpty }.joined(separator: "\n"))
        }
    }

    /// Tratti in nero su bianco, con la scrittura alta circa 48 pixel per riga.
    private static func image(of strokes: [Stroke]) -> CGImage? {
        var b = strokes[0].bounds
        for s in strokes { b = b.union(s.bounds) }
        b = b.insetBy(dx: -20, dy: -20)
        let s = max(0.5, min(4, 2400 / max(b.width, b.height)))
        let w = Int(b.width * s), h = Int(b.height * s)
        guard let ctx = Renderer.bitmapContext(width: w, height: h) else { return nil }
        ctx.setFillColor(UIColor.white.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.scaleBy(x: s, y: s)
        ctx.translateBy(x: -b.minX, y: -b.minY)
        for st in strokes {
            let k = st.copy() as! Stroke
            k.color = 0xFF000000
            k.style = Stroke.Style.ballpoint
            k.width = max(st.width, 2 / s)
            Renderer.drawStroke(ctx, k, Renderer.Options())
        }
        return ctx.makeImage()
    }
}
