import Foundation
import UIKit

/// Indice della scrittura a mano per la ricerca in libreria (come Ink.indexNote/indexedText di Android).
///
/// Dopo ogni salvataggio l'editor chiama `StudyIndex.noteSaved(note)`: in background (Vision, via InkRecognizer)
/// la scrittura di ogni pagina viene riconosciuta e salvata in `ink.txt` nella cartella della nota, con lo stesso
/// formato di Android: prima riga `#ink1 <impronta>`, poi il testo (righe scritte a mano e caselle di testo,
/// pagine separate da una riga vuota). Il riconoscimento di ogni pagina resta anche in `ink-pages.json`
/// (impronta della pagina → testo), così si rifanno solo le pagine cambiate e l'assistente lo riusa come contesto.
@MainActor
enum StudyIndex {
    nonisolated static let header = "#ink1 "
    nonisolated static let fileName = "ink.txt", pagesFileName = "ink-pages.json"

    private static var pending: [String: Task<Void, Never>] = [:]
    private static var chain: Task<Void, Never>?

    // MARK: - API per l'editor

    /// Da chiamare dopo ogni salvataggio della nota (con `note.pages` caricato). Aspetta un attimo che l'utente
    /// smetta di scrivere, poi aggiorna ink.txt in background. Non fa nulla se l'indicizzazione è spenta.
    static func noteSaved(_ note: Note) {
        guard Settings.indexing, note.pages != nil, !note.id.isEmpty else { return }
        let id = note.id
        pending[id]?.cancel()
        pending[id] = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            if Task.isCancelled { return }
            pending[id] = nil
            schedule(note)
        }
    }

    /// Mette in coda l'indicizzazione (una nota alla volta); il Task finisce quando ink.txt è scritto.
    @discardableResult
    static func schedule(_ note: Note) -> Task<Void, Never> {
        let prev = chain
        let t = Task { @MainActor in
            await prev?.value
            await index(note)
        }
        chain = t
        return t
    }

    /// Testo riconosciuto salvato in ink.txt (senza intestazione), oppure "".
    nonisolated static func indexedText(_ note: Note) -> String {
        guard let d = try? Data(contentsOf: note.file(fileName)) else { return "" }
        let s = String(decoding: d, as: UTF8.self)
        guard s.hasPrefix(header) else { return s }
        guard let nl = s.firstIndex(of: "\n") else { return "" }
        return String(s[s.index(after: nl)...])
    }

    // MARK: - Indicizzazione

    private static func index(_ note: Note) async {
        guard Settings.indexing, let pages = note.pages else { return }
        let lang = Settings.inkLanguage
        // fotografia dei dati sul thread principale: l'editor può continuare a modificare le pagine
        var strokes: [[Stroke]] = [], texts: [[String]] = [], keys: [String] = []
        var nh = FNV()
        nh.mix(lang)
        for p in pages {
            let ss = p.items.compactMap { $0 as? Stroke }.filter { $0.tool != Stroke.Tool.highlighter && $0.n > 0 }
            let ts = p.items.compactMap { ($0 as? TextItem)?.text.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            let k = pageKey(ss, lang)
            strokes.append(ss.map { $0.copy() as! Stroke })
            texts.append(ts)
            keys.append(k)
            nh.mix(0x50414745) // separatore di pagina
            nh.mix(k)
            for t in ts { nh.mix(t) }
        }
        let hash = nh.hex
        let out = note.file(fileName)
        if readHash(out) == hash { return }
        let old = loadPageCache(note)
        var cache: [String: String] = [:]
        var all: [String] = []
        for i in 0..<strokes.count {
            var lines: [String] = []
            if !strokes[i].isEmpty {
                let ink: String
                if let c = old[keys[i]] { ink = c } else { ink = await recognize(strokes[i]) }
                cache[keys[i]] = ink
                if !ink.isEmpty { lines.append(ink) }
            }
            lines += texts[i]
            if !lines.isEmpty { all.append(lines.joined(separator: "\n")) }
        }
        // la nota potrebbe essere stata eliminata nel frattempo: si scrive solo se la cartella c'è ancora
        guard FileManager.default.fileExists(atPath: note.dir.path) else { return }
        try? Data((header + hash + "\n" + all.joined(separator: "\n\n")).utf8).write(to: out, options: .atomic)
        savePageCache(note, cache)
        matchCache[note.id] = nil
    }

    /// Scrittura a mano di una pagina (senza le caselle di testo), dalla cache se la pagina non è cambiata.
    /// Con recognize = false il testo è nil se non è in cache; fresh = è stato appena riconosciuto.
    static func handwriting(_ page: Page, note: Note, recognize allow: Bool = true) async -> (text: String?, fresh: Bool) {
        let ss = page.items.compactMap { $0 as? Stroke }.filter { $0.tool != Stroke.Tool.highlighter && $0.n > 0 }
        if ss.isEmpty { return ("", false) }
        let k = pageKey(ss, Settings.inkLanguage)
        if let c = loadPageCache(note)[k] { return (c, false) }
        guard allow else { return (nil, false) }
        let s = await recognize(ss.map { $0.copy() as! Stroke })
        var cache = loadPageCache(note)
        cache[k] = s
        savePageCache(note, cache)
        return (s, true)
    }

    /// Lingue di Vision per la lingua scelta nelle impostazioni (con l'inglese di riserva).
    static var languages: [String] {
        let m = ["it": "it-IT", "en": "en-US", "es": "es-ES", "fr": "fr-FR", "de": "de-DE", "pt": "pt-BR"]
        let l = m[Settings.inkLanguage] ?? "it-IT"
        return l == "en-US" ? [l] : [l, "en-US"]
    }

    static func recognize(_ strokes: [Stroke]) async -> String {
        await withCheckedContinuation { c in
            InkRecognizer.recognize(strokes, languages: languages) { s, _ in c.resume(returning: s ?? "") }
        }
    }

    private static func pageKey(_ ss: [Stroke], _ lang: String) -> String {
        var h = FNV()
        h.mix(lang)
        for s in ss {
            h.mix(Int64(s.n))
            for i in 0..<s.n {
                h.mix(Int64((s.xs[i] * 4).rounded()))
                h.mix(Int64((s.ys[i] * 4).rounded()))
            }
        }
        return h.hex
    }

    private nonisolated static func readHash(_ f: URL) -> String? {
        guard let h = try? FileHandle(forReadingFrom: f) else { return nil }
        defer { try? h.close() }
        let d = h.readData(ofLength: 128)
        let s = String(decoding: d, as: UTF8.self)
        guard s.hasPrefix(header) else { return nil }
        let line = s.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
        return line.dropFirst(header.count).trimmingCharacters(in: .whitespaces)
    }

    private static func loadPageCache(_ note: Note) -> [String: String] {
        Store.readJSON(note.file(pagesFileName)) as? [String: String] ?? [:]
    }

    private static func savePageCache(_ note: Note, _ c: [String: String]) {
        guard FileManager.default.fileExists(atPath: note.dir.path),
              let d = try? JSONSerialization.data(withJSONObject: c) else { return }
        try? d.write(to: note.file(pagesFileName), options: .atomic)
    }

    // MARK: - Note mai indicizzate

    /// Indicizza in background le note che non hanno ancora ink.txt (create prima, importate da un backup…).
    static func backfill() {
        guard Settings.indexing else { return }
        Task.detached(priority: .background) {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            let notes = Store.shared.listNotes()
            for n in notes where !FileManager.default.fileExists(atPath: n.file(fileName).path) {
                guard await MainActor.run(body: { Settings.indexing }) else { return }
                guard let full = try? Store.shared.load(id: n.id) else { continue }
                await StudyIndex.schedule(full).value
            }
        }
    }

    // MARK: - Ricerca (LibraryHooks.contentMatch)

    /// Testo normalizzato con la mappa verso i caratteri del testo originale.
    private struct ContentIndex {
        let stamp: Date
        let raw: [Character]
        let folded: [Character]
        let map: [Int]
    }

    private static var matchCache: [String: ContentIndex] = [:]

    /// Cerca la ricerca (già normalizzata) nel testo indicizzato della nota e restituisce l'estratto, o nil.
    static func contentMatch(_ note: Note, _ q: String) -> String? {
        let qa = Array(q)
        guard !qa.isEmpty else { return nil }
        let url = note.file(fileName)
        guard let stamp = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate else {
            matchCache[note.id] = nil
            return nil
        }
        var ci = matchCache[note.id]
        if ci == nil || ci!.stamp != stamp {
            ci = build(indexedText(note), stamp)
            matchCache[note.id] = ci
        }
        guard let ci, ci.folded.count >= qa.count else { return nil }
        guard let idx = find(qa, in: ci.folded) else { return nil }
        let start = ci.map[idx]
        let end = ci.map[min(ci.folded.count - 1, idx + qa.count - 1)] + 1
        return snippet(ci.raw, start, end)
    }

    private static let it = Locale(identifier: "it_IT")

    /// Stessa normalizzazione di LibraryModel.fold (minuscole, senza accenti, spazi compattati), carattere per carattere.
    private static func build(_ text: String, _ stamp: Date) -> ContentIndex {
        let raw = Array(text)
        var folded: [Character] = []
        var map: [Int] = []
        folded.reserveCapacity(raw.count)
        map.reserveCapacity(raw.count)
        for (i, ch) in raw.enumerated() {
            if ch.isWhitespace {
                if folded.last != " " { folded.append(" "); map.append(i) }
                continue
            }
            let f: String
            if ch.isASCII { f = ch.lowercased() }
            else { f = String(ch).lowercased().folding(options: [.diacriticInsensitive], locale: it) }
            for c in f { folded.append(c); map.append(i) }
        }
        return ContentIndex(stamp: stamp, raw: raw, folded: folded, map: map)
    }

    private static func find(_ q: [Character], in s: [Character]) -> Int? {
        let n = s.count, m = q.count
        guard m <= n else { return nil }
        let first = q[0]
        var i = 0
        while i <= n - m {
            if s[i] == first {
                var k = 1
                while k < m && s[i + k] == q[k] { k += 1 }
                if k == m { return i }
            }
            i += 1
        }
        return nil
    }

    private static func snippet(_ raw: [Character], _ start: Int, _ end: Int) -> String {
        var from = max(0, start - 28)
        if from > 0, let sp = raw[from...].firstIndex(of: " "), sp < start { from = sp + 1 }
        var to = min(raw.count, max(end, start) + 60)
        if to < raw.count, let sp = raw[...to].lastIndex(of: " "), sp > end { to = sp }
        let body = String(raw[from..<max(from, to)])
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        return "«" + (from > 0 ? "…" : "") + body + (to < raw.count ? "…" : "") + "»"
    }
}

/// Impronta FNV-1a a 64 bit (come mix() di Ink.java).
struct FNV {
    private(set) var h: UInt64 = 0xcbf29ce484222325

    mutating func mix(_ v: Int64) {
        let u = UInt64(bitPattern: v)
        for i in 0..<8 {
            h ^= (u >> UInt64(i * 8)) & 0xff
            h = h &* 0x100000001b3
        }
    }

    mutating func mix(_ s: String) {
        for b in s.utf8 { h ^= UInt64(b); h = h &* 0x100000001b3 }
        mix(Int64(s.utf8.count))
    }

    var hex: String { String(h, radix: 16) }
}
