import UIKit

/// Strumenti di studio (porting di StudyTools.java): richieste a Gemini (testi e schemi JSON) con gli stessi prompt
/// di Android e conversione dei risultati in note, PDF e lavagne.
enum StudyTools {

    static let system =
        "Sei l'assistente di studio di Tratto, un'app di appunti a mano per tablet. "
        + "Rispondi in italiano, a meno che lo studente non scriva in un'altra lingua. "
        + "Quando ti viene dato del materiale (pagine di una nota, anche scritte a mano), basati su quello: "
        + "se qualcosa non c'è dillo chiaramente, e se aggiungi conoscenze tue distinguile dal materiale. "
        + "Se la scrittura a mano non si legge, dillo invece di inventare. "
        + "Usa Markdown semplice: titoli con #, elenchi, **grassetto**. Non usare LaTeX: scrivi le formule in testo "
        + "con simboli Unicode (x², √, π, ≤, →, Δ). Sii chiaro, preciso e didattico.\n\n"
        + "Affidabilità, prima di tutto: non inventare mai fatti, definizioni, date, numeri, nomi, citazioni o fonti. "
        + "Se non sei sicuro di qualcosa dillo esplicitamente («non ne sono sicuro», «da verificare sul libro») invece di "
        + "tirare a indovinare. Nei calcoli e nelle dimostrazioni procedi per passaggi e ricontrolla il risultato prima di "
        + "darlo. Se negli appunti c'è un errore, segnalalo con garbo e spiega la versione corretta. Non dire che hai fatto "
        + "cose che non puoi fare (cercare online, aprire file, ricordare altre conversazioni). Se la domanda è ambigua "
        + "chiedi un chiarimento breve."

    /// Strumenti che correggono o valutano: servono il modello più forte e il ragionamento al massimo.
    private static let highTools: Set<String> = ["exam", "check", "oral"]

    private static let hardWords = [
        "dimostra", "dimostrazione", "teorema", "calcola", "risolvi", "esercizi", "esercizio", "derivat", "integral",
        "equazion", "disequazion", "limite", "matrice", "probabilit", "formula", "problema", "perché", "perche",
        "confronta", "analizza", "valuta", "correggi", "spiega", "differenza", "codice", "algoritmo", "programma",
        "fisica", "chimica", "reazione", "bilancia", "traduci", "versione", "grammatica", "commenta", "tema", "saggio"]

    /// Quanto è impegnativa la richiesta (per scegliere modello e ragionamento in automatico): correzioni e
    /// interrogazioni sempre al massimo, le domande brevi e semplici col modello veloce.
    static func effortFor(_ userTexts: [String], pages: Int) -> Gemini.Effort {
        let last = userTexts.last ?? ""
        for t in userTexts {
            for tool in textTools where tool.prompt == t && highTools.contains(tool.id) { return .high }
        }
        for tool in textTools where tool.prompt == last { return pages > 12 ? .high : .medium }
        let l = last.lowercased()
        var score = 0
        if hardWords.contains(where: { l.contains($0) }) { score += 2 }
        if l.range(of: "[0-9]+\\s*[-+*/^=<>²√∫]", options: .regularExpression) != nil { score += 2 }
        if last.count > 300 { score += 1 }
        if pages >= 4 { score += 1 }
        if userTexts.count > 6 { score += 1 }
        if score >= 2 { return .high }
        if score == 0 && last.count < 60 && pages == 0 { return .low }
        return .medium
    }

    // MARK: - Strumenti a testo

    struct Tool: Identifiable {
        let id: String, label: String, icon: String, prompt: String
    }

    static let textTools: [Tool] = [
        Tool(id: "summary", label: "Riassunto", icon: "list", prompt:
            "Fai un riassunto completo e ben organizzato del materiale: un titolo per ogni argomento, elenchi puntati con i concetti chiave, "
            + "definizioni e formule importanti in grassetto. Chiudi con una sezione «In breve» di 3-5 righe."),
        Tool(id: "explain", label: "Spiegamelo semplice", icon: "text", prompt:
            "Spiegami il materiale come a uno studente che lo vede per la prima volta: parti dall'idea generale, "
            + "usa esempi concreti e analogie, poi entra nei dettagli. Chiudi con 3 domande veloci per verificare se ho capito."),
        Tool(id: "outline", label: "Schema e glossario", icon: "bullets", prompt:
            "Crea uno schema gerarchico del materiale (argomenti, sottoargomenti, punti) e poi un glossario dei termini da sapere "
            + "con una definizione breve per ciascuno. Aggiungi formule, date e nomi importanti se ci sono."),
        Tool(id: "exam", label: "Domande d'esame", icon: "checklist", prompt:
            "Elenca le 8-12 domande più probabili a un esame o un'interrogazione su questo materiale, dalla più importante. "
            + "Per ognuna scrivi una risposta modello sintetica ma completa."),
        Tool(id: "check", label: "Controlla i miei appunti", icon: "check", prompt:
            "Controlla i miei appunti: segnala errori, imprecisioni e parti poco chiare, indicando la pagina, e dimmi quali concetti "
            + "importanti mancano per avere una preparazione completa sull'argomento."),
        Tool(id: "oral", label: "Interrogami", icon: "mic", prompt:
            "Fammi un'interrogazione orale sul materiale. Fai UNA domanda alla volta e aspetta la mia risposta. Dopo ogni risposta: "
            + "correggila, spiega cosa mancava, dai un voto da 1 a 10 e poi fai la domanda successiva. Dopo 5 domande fai un bilancio "
            + "con il voto finale e cosa ripassare. Inizia ora con la prima domanda."),
    ]

    // MARK: - Flashcard

    static func flashcardRequest(_ count: Int) -> Gemini.Request {
        let r = Gemini.Request()
        r.system = system
        r.schema = Gemini.object([
            "title": Gemini.str(),
            "cards": Gemini.list(Gemini.object(["front": Gemini.str(), "back": Gemini.str()], "front", "back")),
        ], "title", "cards")
        r.temperature = 0.4
        return r
    }

    static func flashcardPrompt(_ count: Int) -> String {
        "Crea \(count) flashcard per studiare il materiale. Fronte: una domanda precisa o un termine; retro: la risposta "
            + "corretta e breve (al massimo 2-3 frasi o una formula). Copri tutti gli argomenti importanti, senza doppioni. "
            + "Dai al mazzo un titolo breve (max 5 parole)."
    }

    static func parseDeck(_ store: StudyStore, _ o: [String: Any]) -> StudyStore.Deck {
        let d = store.newDeck()
        d.title = o["title"] as? String ?? "Flashcard"
        for c in o["cards"] as? [[String: Any]] ?? [] {
            let k = StudyStore.Card()
            k.front = (c["front"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            k.back = (c["back"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !k.front.isEmpty { d.cards.append(k) }
        }
        return d
    }

    // MARK: - Quiz

    static func quizRequest() -> Gemini.Request {
        let r = Gemini.Request()
        r.system = system
        let q = Gemini.object([
            "type": ["type": "STRING", "enum": ["multipla", "vero_falso", "aperta"]],
            "question": Gemini.str(),
            "options": Gemini.list(Gemini.str()),
            "correct": Gemini.integer(),
            "answer": Gemini.str(),
            "explanation": Gemini.str(),
        ], "type", "question", "answer", "explanation")
        r.schema = Gemini.object(["title": Gemini.str(), "questions": Gemini.list(q)], "title", "questions")
        r.temperature = 0.5
        return r
    }

    static func quizPrompt(_ count: Int) -> String {
        "Crea un quiz di verifica di \(count) domande sul materiale. Mescola i tipi: circa metà «multipla» (4 opzioni in "
            + "options, indice della giusta da 0 in correct), qualche «vero_falso» (options = [\"Vero\", \"Falso\"], correct 0 o 1) "
            + "e 2-3 «aperta» (options vuoto, correct -1). In answer metti sempre la risposta corretta in parole, in explanation "
            + "una spiegazione breve. Difficoltà crescente. Titolo breve."
    }

    /// Correzione di una risposta aperta: {score 0-10, correct, feedback}.
    static func gradeRequest(question: String, expected: String, given: String) -> Gemini.Request {
        let r = Gemini.Request()
        r.system = system
        r.schema = Gemini.object(["score": Gemini.integer(), "correct": ["type": "BOOLEAN"], "feedback": Gemini.str()],
                                 "score", "correct", "feedback")
        r.temperature = 0.2
        r.effort = .high
        r.turns.append(Gemini.Turn("user").text("Correggi la risposta di uno studente.\nDomanda: " + question
            + "\nRisposta attesa: " + expected + "\nRisposta dello studente: " + given
            + "\nDai un punteggio da 0 a 10, correct = true se il punteggio è almeno 6, e un commento breve e incoraggiante "
            + "che spieghi cosa manca o cosa è sbagliato."))
        return r
    }

    // MARK: - Mappa concettuale

    static func mapRequest() -> Gemini.Request {
        let r = Gemini.Request()
        r.system = system
        let item = Gemini.object(["label": Gemini.str(), "details": Gemini.list(Gemini.str())], "label")
        let branch = Gemini.object(["label": Gemini.str(), "items": Gemini.list(item)], "label", "items")
        r.schema = Gemini.object(["center": Gemini.str(), "branches": Gemini.list(branch)], "center", "branches")
        r.temperature = 0.3
        return r
    }

    static let mapPrompt = "Crea una mappa concettuale del materiale: un concetto centrale (center, max 4 parole), "
        + "da 3 a 7 rami principali (branches) e per ogni ramo da 2 a 5 concetti (items) con al massimo 2 dettagli brevi ciascuno. "
        + "Etichette brevi, massimo 5 parole."

    /// La mappa come testo Markdown (per la chat).
    static func mapToMarkdown(_ m: [String: Any]) -> String {
        var sb = "# " + (m["center"] as? String ?? "") + "\n"
        for b in m["branches"] as? [[String: Any]] ?? [] {
            sb += "\n## " + (b["label"] as? String ?? "") + "\n"
            for it in b["items"] as? [[String: Any]] ?? [] {
                sb += "- **" + (it["label"] as? String ?? "") + "**"
                let ds = (it["details"] as? [Any] ?? []).map { "\($0)" }
                if !ds.isEmpty { sb += ": " + ds.joined(separator: "; ") }
                sb += "\n"
            }
        }
        return sb
    }

    // MARK: - Esportazioni

    private static let margin = 18 * Page.mm

    /// Nuova nota a righe con il testo (senza simboli markdown), divisa sulle pagine necessarie.
    @MainActor
    static func textToNote(title: String, markdown: String) throws -> Note {
        let store = Store.shared
        let n = store.create(title: title, folder: "")
        n.template = TemplateID.lines
        n.paper = 0xFFFFFFFF
        n.sizeIndex = 0
        var pages: [Page] = []
        let pageH = Page.sizes[0].height
        let grid = Templates.lineGrid(TemplateID.lines, pageH: pageH, whiteboard: false) ?? (22 * Page.mm, 8 * Page.mm)
        let top = grid.top, step = grid.step
        let text = Markdown.plain(markdown)
        let proto = TextItem()
        proto.size = 24
        proto.w = Page.width - 2 * margin
        proto.lineStep = step * CGFloat(TextItem.linesFor(proto.size, step))
        // righe come le impagina il renderer della casella
        let probe = proto.copy() as! TextItem
        probe.text = text
        let storage = NSTextStorage(attributedString: Renderer.attributedText(probe))
        let lm = NSLayoutManager()
        storage.addLayoutManager(lm)
        let tc = NSTextContainer(size: CGSize(width: proto.w, height: .greatestFiniteMagnitude))
        tc.lineFragmentPadding = 0
        lm.addTextContainer(tc)
        var lineRanges: [NSRange] = []
        lm.enumerateLineFragments(forGlyphRange: lm.glyphRange(for: tc)) { _, _, _, g, _ in
            lineRanges.append(lm.characterRange(forGlyphRange: g, actualGlyphRange: nil))
        }
        let ns = text as NSString
        let linesPerPage = max(1, Int((pageH - top - 14 * Page.mm) / proto.lineStep))
        var line = 0
        let total = lineRanges.count
        repeat {
            let p = n.newPage()
            let last = min(total, line + linesPerPage)
            if last > line {
                let s = lineRanges[line].location, e = NSMaxRange(lineRanges[last - 1])
                let chunk = ns.substring(with: NSRange(location: s, length: e - s))
                    .replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
                if !chunk.isEmpty {
                    let t = proto.copy() as! TextItem
                    t.text = chunk
                    t.x = margin
                    t.y = top + step - step * 0.12 - t.firstBaseline
                    p.items.append(t)
                }
            }
            pages.append(p)
            line = last
        } while line < total
        n.pages = pages
        n.pageCount = pages.count
        try store.save(n)
        StudyIndex.noteSaved(n)
        return n
    }

    /// PDF A4 con il testo formattato; restituisce il file (cartella temporanea) da condividere.
    static func textToPdf(title: String, markdown: String) throws -> URL {
        let W: CGFloat = 595, H: CGFloat = 842, M: CGFloat = 50
        var st = Markdown.Style()
        st.size = 11
        st.ink = UIColor(argb: 0xFF1B1B1F)
        st.muted = UIColor(argb: 0xFF6C6C72)
        st.codeBg = UIColor(argb: 0xFFEFEFF2)
        st.lineHeight = 1.15
        st.indent = 14
        let body = Markdown.render("# " + title + "\n\n" + markdown, st)
        let storage = NSTextStorage(attributedString: body)
        let lm = NSLayoutManager()
        storage.addLayoutManager(lm)
        var ranges: [NSRange] = []
        while true {
            let tc = NSTextContainer(size: CGSize(width: W - 2 * M, height: H - 2 * M))
            tc.lineFragmentPadding = 0
            lm.addTextContainer(tc)
            let r = lm.glyphRange(for: tc)
            if r.length == 0 { break }
            ranges.append(r)
            if NSMaxRange(r) >= lm.numberOfGlyphs || ranges.count > 2000 { break }
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("tratto-share", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(safeName(title) + ".pdf")
        let fmt = UIGraphicsPDFRendererFormat()
        fmt.documentInfo = [kCGPDFContextTitle as String: title, kCGPDFContextCreator as String: "Tratto"]
        let renderer = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: W, height: H), format: fmt)
        try renderer.writePDF(to: url) { ctx in
            if ranges.isEmpty { ctx.beginPage() }
            for r in ranges {
                ctx.beginPage()
                lm.drawBackground(forGlyphRange: r, at: CGPoint(x: M, y: M))
                lm.drawGlyphs(forGlyphRange: r, at: CGPoint(x: M, y: M))
            }
        }
        return url
    }

    /// Mazzo → nota con il modello Flashcard (due carte per pagina, domanda e risposta nelle loro zone).
    @MainActor
    static func deckToNote(_ d: StudyStore.Deck) throws -> Note {
        let store = Store.shared
        let n = store.create(title: d.title, folder: "")
        n.template = TemplateID.flashcard
        n.sizeIndex = 0
        var pages: [Page] = []
        let zs = Templates.zones(TemplateID.flashcard, w: Page.sizes[0].width, h: Page.sizes[0].height)
        var p: Page?
        for (i, c) in d.cards.enumerated() {
            if i % 2 == 0 { let np = n.newPage(); pages.append(np); p = np }
            let base = (i % 2) * 2
            guard zs.count >= base + 2, let p else { continue }
            p.items.append(zoneText(zs[base], c.front, bold: true))
            p.items.append(zoneText(zs[base + 1], c.back, bold: false))
        }
        if pages.isEmpty { pages.append(n.newPage()) }
        n.pages = pages
        n.pageCount = pages.count
        try store.save(n)
        StudyIndex.noteSaved(n)
        return n
    }

    private static func zoneText(_ z: Templates.Zone, _ s: String, bold: Bool) -> TextItem {
        let t = TextItem()
        t.size = 24
        t.style = bold ? TextItem.bold : 0
        t.x = z.rect.minX + 2 * Page.mm
        t.y = z.rect.minY + 2 * Page.mm
        t.w = z.rect.width - 4 * Page.mm
        t.text = s
        return t
    }

    /// Mappa concettuale → lavagna infinita con riquadri, collegamenti e testo.
    @MainActor
    static func mapToWhiteboard(_ m: [String: Any]) throws -> Note {
        let store = Store.shared
        let center0 = m["center"] as? String ?? ""
        let n = store.createWhiteboard(title: "Mappa · " + (center0.isEmpty ? "concetti" : center0), folder: "",
                                       template: TemplateID.dotsBig, paper: 0xFFFFFFFF)
        guard let p = n.pages?.first else { throw StudyError("Lavagna non creata") }
        let cx = p.w / 2, cy = p.h / 2
        // carta e inchiostro: accento solo per il concetto centrale, ardesia per i rami, inchiostro per le voci
        let accent: ARGB = 0xFF1E63C4, slate: ARGB = 0xFF4A5566, ink: ARGB = 0xFF1B1B1F, line: ARGB = 0xFFB4B4BA
        let center = box(p, cx, cy, center0, 40, 360, accent, bold: true)
        let bs = m["branches"] as? [[String: Any]] ?? []
        let nb = bs.count
        for (i, b) in bs.enumerated() {
            let ang = -Double.pi / 2 + Double(i) * 2 * Double.pi / Double(nb)
            let bx = cx + CGFloat(cos(ang)) * 900, by = cy + CGFloat(sin(ang)) * 640
            p.items.insert(connector(center.midX, center.midY, bx, by, line, 3.5), at: 0)
            let br = box(p, bx, by, b["label"] as? String ?? "", 30, 300, slate, bold: true)
            let its = b["items"] as? [[String: Any]] ?? []
            let ni = its.count
            for (k, it) in its.enumerated() {
                let spread = min(Double.pi * 0.9, 0.5 * Double(ni - 1))
                let a2 = ang + (ni == 1 ? 0 : -spread / 2 + Double(k) * spread / Double(ni - 1))
                let ix = bx + CGFloat(cos(a2)) * 560, iy = by + CGFloat(sin(a2)) * 400
                var label = it["label"] as? String ?? ""
                for d in it["details"] as? [Any] ?? [] { label += "\n\(d)" }
                p.items.insert(connector(br.midX, br.midY, ix, iy, line, 2.5), at: 0)
                _ = box(p, ix, iy, label, 22, 300, ink, bold: false)
            }
        }
        p.touch()
        try store.save(n)
        StudyIndex.noteSaved(n)
        return n
    }

    /// Riquadro arrotondato con testo centrato; restituisce il rettangolo.
    @MainActor
    private static func box(_ p: Page, _ cx: CGFloat, _ cy: CGFloat, _ text: String, _ size: CGFloat, _ w: CGFloat,
                            _ color: ARGB, bold: Bool) -> CGRect {
        let t = TextItem()
        t.text = text
        t.size = size
        t.w = w
        t.color = color
        t.style = (bold ? TextItem.bold : 0) | (1 << TextItem.alignShift)
        let h = Renderer.measure(t)
        t.x = cx - w / 2
        t.y = cy - h / 2
        let r = CGRect(x: t.x - 24, y: t.y - 18, width: w + 48, height: h + 36)
        p.items.append(roundRect(r, 22, color, bold ? 3.5 : 2.5))
        p.items.append(t)
        return r
    }

    /// Contorno di un rettangolo arrotondato come tratto uniforme, con un punto ogni 6 unità.
    private static func roundRect(_ r: CGRect, _ rad: CGFloat, _ color: ARGB, _ width: CGFloat) -> Stroke {
        var pts: [CGPoint] = []
        func arc(_ c: CGPoint, _ a0: CGFloat, _ a1: CGFloat) {
            for k in 0...12 {
                let a = a0 + (a1 - a0) * CGFloat(k) / 12
                pts.append(CGPoint(x: c.x + cos(a) * rad, y: c.y + sin(a) * rad))
            }
        }
        let h = CGFloat.pi / 2
        pts.append(CGPoint(x: r.minX + rad, y: r.minY))
        arc(CGPoint(x: r.maxX - rad, y: r.minY + rad), -h, 0)
        arc(CGPoint(x: r.maxX - rad, y: r.maxY - rad), 0, h)
        arc(CGPoint(x: r.minX + rad, y: r.maxY - rad), h, 2 * h)
        arc(CGPoint(x: r.minX + rad, y: r.minY + rad), 2 * h, 3 * h)
        pts.append(CGPoint(x: r.minX + rad, y: r.minY))
        let s = Stroke()
        s.color = color
        s.width = width
        s.uniform = true
        // ricampionamento a passo costante (PathMeasure di Android)
        var carry: CGFloat = 0
        s.add(pts[0].x, pts[0].y, 0.5)
        for i in 1..<pts.count {
            let a = pts[i - 1], b = pts[i]
            let len = hypot(b.x - a.x, b.y - a.y)
            var d = 6 - carry
            while d <= len {
                let t = d / len
                s.add(a.x + (b.x - a.x) * t, a.y + (b.y - a.y) * t, 0.5)
                d += 6
            }
            carry = len - (d - 6)
        }
        s.add(pts[0].x, pts[0].y, 0.5)
        return s
    }

    private static func connector(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat, _ color: ARGB, _ width: CGFloat) -> Stroke {
        let s = Stroke()
        s.color = color
        s.width = width
        s.uniform = true
        let steps = max(2, Int(hypot(x1 - x0, y1 - y0) / 8))
        for i in 0...steps {
            let t = CGFloat(i) / CGFloat(steps)
            s.add(x0 + (x1 - x0) * t, y0 + (y1 - y0) * t, 0.5)
        }
        return s
    }

    static func safeName(_ s: String) -> String {
        let r = s.replacingOccurrences(of: "[\\\\/:*?\"<>|]", with: "_", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        return r.isEmpty ? "Tratto" : r
    }

    static func shorten(_ s: String, _ max: Int) -> String {
        let t = s.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        return t.count <= max ? t : String(t.prefix(max - 1)).trimmingCharacters(in: .whitespaces) + "…"
    }
}
