import CoreGraphics
import Foundation

// Archivio delle note, compatibile byte per byte con NoteStore.java di Tratto Android:
// una cartella per nota in Documents/notes/<id>/ con meta.json, content.bin, thumb.png, audio, immagini e pdf;
// le cartelle della libreria in Documents/subjects.json (si chiamavano "materie").

enum StoreError: LocalizedError {
    case notFound, badFormat(String), writeFailed
    var errorDescription: String? {
        switch self {
        case .notFound: return "Nota non trovata"
        case .badFormat(let s): return s
        case .writeFailed: return "Salvataggio fallito"
        }
    }
}

final class Store: @unchecked Sendable {
    static let shared = Store()

    static let magic: Int32 = 0x54524154 // "TRAT"
    static let version: Int32 = 3

    /// Cartella dei documenti dell'app (equivale a getFilesDir() su Android).
    let base: URL
    /// Documents/notes: una sottocartella per nota.
    let root: URL
    let subjectsFile: URL
    let groupsFile: URL

    /// Coda seriale per i salvataggi in background (come l'executor "io" di Android).
    let ioQueue = DispatchQueue(label: "tratto.store.io", qos: .utility)
    private let ioKey = DispatchSpecificKey<Bool>()
    private let fm = FileManager.default

    init(base: URL? = nil) {
        let b = base ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        self.base = b
        root = b.appendingPathComponent("notes", isDirectory: true)
        subjectsFile = b.appendingPathComponent("subjects.json")
        groupsFile = b.appendingPathComponent("groups.json")
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        ioQueue.setSpecific(key: ioKey, value: true)
        Settings.registerDefaults()
    }

    func dir(of id: String) -> URL { root.appendingPathComponent(id, isDirectory: true) }

    // MARK: - Cartelle (subjects.json)

    /// Divisore delle versioni precedenti (groups.json): viene trasformato in cartella.
    struct Group { var id = "", name = "", collapsed = false, order = 0 }

    func loadFolders() -> [Folder] {
        var list: [(Folder, String)] = [] // cartella e vecchio "group"
        if let a = Store.readJSON(subjectsFile) as? [Any] {
            for (i, x) in a.enumerated() {
                guard let o = x as? [String: Any], let id = o["id"] as? String, let name = o["name"] as? String else { continue }
                let f = Folder()
                f.id = id
                f.name = name
                f.color = Store.optARGB(o, "color", 0xFF3A6EA5)
                f.parent = o["parent"] as? String ?? ""
                f.collapsed = Store.optBool(o, "collapsed", false)
                f.order = Store.optInt(o, "order", i)
                list.append((f, o["group"] as? String ?? ""))
            }
        }
        // ordinamento stabile come Collections.sort
        list = list.enumerated().sorted { a, b in
            a.element.0.order != b.element.0.order ? a.element.0.order < b.element.0.order : a.offset < b.offset
        }.map { $0.element }
        return migrateGroups(list)
    }

    /// I divisori delle versioni precedenti diventano cartelle, con dentro le loro materie.
    private func migrateGroups(_ list: [(Folder, String)]) -> [Folder] {
        guard fm.fileExists(atPath: groupsFile.path) else { return list.map { $0.0 } }
        let gs = loadGroups()
        let ids = Set(gs.map { $0.id })
        var out: [Folder] = list.filter { $0.1.isEmpty || !ids.contains($0.1) }.map { $0.0 }
        for g in gs {
            let f = Folder()
            f.id = g.id
            f.name = g.name
            f.color = 0xFF8A8A92
            f.collapsed = g.collapsed
            out.append(f)
            for (s, grp) in list where grp == g.id {
                s.parent = g.id
                out.append(s)
            }
        }
        saveFolders(out)
        let migrated = base.appendingPathComponent("groups.migrated.json")
        try? fm.removeItem(at: migrated)
        try? fm.moveItem(at: groupsFile, to: migrated)
        return out
    }

    func loadGroups() -> [Group] {
        guard let a = Store.readJSON(groupsFile) as? [Any] else { return [] }
        var list: [Group] = []
        for (i, x) in a.enumerated() {
            guard let o = x as? [String: Any], let id = o["id"] as? String, let name = o["name"] as? String else { continue }
            list.append(Group(id: id, name: name, collapsed: Store.optBool(o, "collapsed", false), order: Store.optInt(o, "order", i)))
        }
        return list.enumerated().sorted { a, b in
            a.element.order != b.element.order ? a.element.order < b.element.order : a.offset < b.offset
        }.map { $0.element }
    }

    func saveGroups(_ list: [Group]) {
        var j = JSONOut()
        j.array(list.enumerated().map { i, g in
            var o = JSONOut()
            o.object { o in
                o.key("id"); o.string(g.id); o.key("name"); o.string(g.name)
                o.key("collapsed"); o.bool(g.collapsed); o.key("order"); o.int(Int64(i))
            }
            return o.text
        })
        try? Store.writeTextAtomic(groupsFile, j.text)
    }

    func saveFolders(_ list: [Folder]) {
        var j = JSONOut()
        j.array(list.enumerated().map { i, s in
            var o = JSONOut()
            o.object { o in
                o.key("id"); o.string(s.id); o.key("name"); o.string(s.name)
                o.key("color"); o.int(Int64(Int32(bitPattern: s.color)))
                o.key("parent"); o.string(s.parent); o.key("collapsed"); o.bool(s.collapsed)
                o.key("order"); o.int(Int64(i))
            }
            return o.text
        })
        do { try Store.writeTextAtomic(subjectsFile, j.text) } catch { print("Tratto: cartelle non salvate", error) }
    }

    // MARK: - Note

    /// Nuova nota con una pagina (non ancora salvata: chiamare save).
    func create(title: String, folder: String) -> Note {
        let n = Note()
        n.id = UUID().uuidString.lowercased()
        n.dir = dir(of: n.id)
        try? fm.createDirectory(at: n.dir, withIntermediateDirectories: true)
        n.title = title
        n.subject = folder
        n.created = Store.nowMs()
        n.modified = n.created
        n.horizontal = Settings.defaultHorizontal
        n.pages = [n.newPage()]
        n.pageCount = 1
        return n
    }

    /// Nuova lavagna infinita (non ancora salvata).
    func createWhiteboard(title: String, folder: String, template: Int32, paper: ARGB) -> Note {
        let n = create(title: title, folder: folder)
        n.whiteboard = true
        n.template = template
        n.paper = paper
        n.pages = [n.newPage()]
        return n
    }

    /// Tutte le note con i soli metadati (senza pagine), dalla modificata più di recente.
    func listNotes() -> [Note] {
        guard let dirs = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey]) else { return [] }
        var list: [Note] = []
        for d in dirs where (try? d.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            if let n = loadMeta(d) { list.append(n) }
        }
        return list.sorted { $0.modified > $1.modified }
    }

    func loadMeta(_ d: URL) -> Note? {
        guard let o = Store.readJSON(d.appendingPathComponent("meta.json")) as? [String: Any],
              let id = o["id"] as? String else { return nil }
        let n = Note()
        n.dir = d
        n.id = id
        n.title = o["title"] as? String ?? "Senza titolo"
        n.subject = o["subject"] as? String ?? ""
        n.created = Store.optLong(o, "created", 0)
        n.modified = Store.optLong(o, "modified", 0)
        n.template = Int32(truncatingIfNeeded: Store.optInt(o, "template", Int(TemplateID.lines)))
        n.sizeIndex = Store.optInt(o, "size", 0)
        n.paper = Store.optARGB(o, "paper", 0xFFFFFFFF)
        n.hasPdf = Store.optBool(o, "pdf", false)
        n.whiteboard = Store.optBool(o, "whiteboard", false)
        n.horizontal = Store.optBool(o, "horizontal", false)
        n.pageCount = Store.optInt(o, "pages", 1)
        n.nextRecId = Store.optInt(o, "nextRecId", 1)
        if let recs = o["recordings"] as? [Any] {
            for x in recs {
                guard let r = x as? [String: Any], let file = r["file"] as? String else { continue }
                n.recordings.append(Note.Recording(id: Store.optInt(r, "id", 0), file: file,
                                                   durationMs: Store.optLong(r, "duration", 0),
                                                   created: Store.optLong(r, "created", 0)))
            }
        }
        return n
    }

    /// Nota completa di pagine (per l'editor). Aspetta i salvataggi ancora in coda.
    func load(id: String) throws -> Note {
        waitForPendingWrites()
        let d = dir(of: id)
        guard let n = loadMeta(d) else { throw StoreError.notFound }
        let c = d.appendingPathComponent("content.bin")
        if let data = try? Data(contentsOf: c) {
            n.pages = try NoteCodec.decode(data)
        } else {
            n.pages = []
        }
        if n.pages?.isEmpty ?? true { n.pages = [n.newPage()] }
        return n
    }

    /// Aspetta che i salvataggi in coda siano scritti (non fa nulla se chiamato dalla coda stessa).
    func waitForPendingWrites() {
        if DispatchQueue.getSpecific(key: ioKey) == true { return }
        ioQueue.sync {}
    }

    // MARK: - Salvataggio

    /// Fotografia della nota pronta da scrivere: si prepara sul thread principale, si scrive altrove.
    struct Snapshot {
        let dir: URL
        let content: Data?
        let meta: String
    }

    func snapshot(_ n: Note) -> Snapshot {
        var content: Data?
        if let pages = n.pages {
            n.pageCount = pages.count
            content = NoteCodec.encode(pages)
        }
        return Snapshot(dir: n.dir, content: content, meta: Store.metaJSON(n))
    }

    func write(_ s: Snapshot) throws {
        try fm.createDirectory(at: s.dir, withIntermediateDirectories: true)
        if let c = s.content {
            try c.write(to: s.dir.appendingPathComponent("content.bin"), options: .atomic)
        }
        try Store.writeTextAtomic(s.dir.appendingPathComponent("meta.json"), s.meta)
    }

    /// Salvataggio sincrono.
    func save(_ n: Note) throws { try write(snapshot(n)) }

    /// Salvataggio in background: la fotografia si fa subito (chiamare dal thread principale).
    func saveAsync(_ n: Note, completion: ((Error?) -> Void)? = nil) {
        let s = snapshot(n)
        ioQueue.async {
            var err: Error?
            do { try self.write(s) } catch { err = error; print("Tratto: salvataggio non riuscito", error) }
            if let completion { DispatchQueue.main.async { completion(err) } }
        }
    }

    func saveMeta(_ n: Note) throws {
        try Store.writeTextAtomic(n.dir.appendingPathComponent("meta.json"), Store.metaJSON(n))
    }

    /// Salva solo meta.json in background (rinomina, spostamento).
    func saveMetaAsync(_ n: Note) {
        let dir = n.dir, meta = Store.metaJSON(n)
        ioQueue.async { try? Store.writeTextAtomic(dir.appendingPathComponent("meta.json"), meta) }
    }

    func delete(_ n: Note) { try? fm.removeItem(at: n.dir) }

    func delete(id: String) { try? fm.removeItem(at: dir(of: id)) }

    /// Copia della nota con un nuovo id e il titolo "… (copia)".
    func duplicate(_ src: Note) throws -> Note {
        waitForPendingWrites()
        let id = UUID().uuidString.lowercased()
        let d = dir(of: id)
        try fm.copyItem(at: src.dir, to: d)
        guard let n = loadMeta(d) else { throw StoreError.notFound }
        n.id = id
        n.title = src.title + " (copia)"
        n.created = Store.nowMs()
        n.modified = n.created
        try saveMeta(n)
        return n
    }

    /// Sposta le note nella cartella indicata ("" = nessuna). Restituisce quante sono cambiate.
    @discardableResult
    func move(_ notes: [Note], to folder: String) -> Int {
        var moved = 0
        for n in notes where n.subject != folder {
            n.subject = folder
            saveMetaAsync(n)
            moved += 1
        }
        return moved
    }

    // MARK: - meta.json (stesse chiavi e stesso ordine di Android)

    static func metaJSON(_ n: Note) -> String {
        var j = JSONOut()
        j.object { o in
            o.key("id"); o.string(n.id)
            o.key("title"); o.string(n.title)
            o.key("subject"); o.string(n.subject)
            o.key("created"); o.int(n.created)
            o.key("modified"); o.int(n.modified)
            o.key("template"); o.int(Int64(n.template))
            o.key("size"); o.int(Int64(n.sizeIndex))
            o.key("paper"); o.int(Int64(Int32(bitPattern: n.paper)))
            o.key("pdf"); o.bool(n.hasPdf)
            o.key("whiteboard"); o.bool(n.whiteboard)
            o.key("horizontal"); o.bool(n.horizontal)
            o.key("pages"); o.int(Int64(n.pageCount))
            o.key("nextRecId"); o.int(Int64(n.nextRecId))
            o.key("recordings")
            o.array(n.recordings.map { r in
                var x = JSONOut()
                x.object { x in
                    x.key("id"); x.int(Int64(r.id)); x.key("file"); x.string(r.file)
                    x.key("duration"); x.int(r.durationMs); x.key("created"); x.int(r.created)
                }
                return x.text
            })
        }
        return j.text
    }

    // MARK: - Utilità

    static func nowMs() -> Int64 { Int64((Date().timeIntervalSince1970 * 1000).rounded()) }

    static func readJSON(_ url: URL) -> Any? {
        guard let d = try? Data(contentsOf: url) else { return nil }
        return try? JSONSerialization.jsonObject(with: d, options: [.fragmentsAllowed])
    }

    static func writeTextAtomic(_ url: URL, _ s: String) throws {
        try Data(s.utf8).write(to: url, options: .atomic)
    }

    static func optLong(_ o: [String: Any], _ k: String, _ def: Int64) -> Int64 {
        if let n = o[k] as? NSNumber { return n.int64Value }
        if let s = o[k] as? String, let v = Int64(s) { return v }
        return def
    }

    static func optInt(_ o: [String: Any], _ k: String, _ def: Int) -> Int {
        guard o[k] != nil else { return def }
        // come optInt di Java: i valori fuori dai 32 bit vengono troncati
        return Int(Int32(truncatingIfNeeded: optLong(o, k, Int64(def))))
    }

    static func optARGB(_ o: [String: Any], _ k: String, _ def: ARGB) -> ARGB {
        guard o[k] != nil else { return def }
        return ARGB(truncatingIfNeeded: optLong(o, k, Int64(def)))
    }

    static func optBool(_ o: [String: Any], _ k: String, _ def: Bool) -> Bool {
        if let b = o[k] as? Bool { return b }
        if let s = o[k] as? String { return s.lowercased() == "true" ? true : s.lowercased() == "false" ? false : def }
        return def
    }
}

// MARK: - JSON in uscita come org.json di Android (ordine delle chiavi, "\/", numeri interi)

struct JSONOut {
    private(set) var text = ""
    private var first = true

    mutating func object(_ body: (inout JSONOut) -> Void) {
        var inner = JSONOut()
        body(&inner)
        text += "{" + inner.text + "}"
    }

    mutating func array(_ items: [String]) {
        text += "[" + items.joined(separator: ",") + "]"
    }

    mutating func key(_ k: String) {
        if !first { text += "," }
        first = false
        text += JSONOut.quote(k) + ":"
    }

    mutating func string(_ s: String) { text += JSONOut.quote(s) }
    mutating func int(_ v: Int64) { text += String(v) }
    mutating func bool(_ v: Bool) { text += v ? "true" : "false" }

    static func quote(_ s: String) -> String {
        var out = "\""
        for u in s.unicodeScalars {
            switch u {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "/": out += "\\/"
            case "\t": out += "\\t"
            case "\u{8}": out += "\\b"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\u{C}": out += "\\f"
            default:
                if u.value <= 0x1F { out += String(format: "\\u%04x", u.value) } else { out.unicodeScalars.append(u) }
            }
        }
        return out + "\""
    }
}

// MARK: - content.bin (DataOutputStream/DataInputStream di Java: big-endian, UTF modificato)

enum NoteCodec {
    static func encode(_ pages: [Page]) -> Data {
        var w = BinWriter()
        w.i32(Store.magic)
        w.i32(Store.version)
        w.i32(Int32(pages.count))
        for pg in pages {
            w.f32(pg.w); w.f32(pg.h); w.i32(pg.pdfIndex)
            w.i32(pg.template); w.u32(pg.paper)
            w.i32(Int32(pg.items.count))
            for it in pg.items {
                w.u8(it.type)
                if let s = it as? Stroke {
                    w.u8(s.tool); w.u8(s.style); w.u32(s.color); w.f32(s.width)
                    w.bool(s.uniform); w.i32(s.recId); w.i32(s.timeMs)
                    let n = min(s.xs.count, s.ys.count, s.ps.count)
                    w.i32(Int32(n))
                    for k in 0..<n { w.f32(s.xs[k]); w.f32(s.ys[k]); w.f32(s.ps[k]) }
                } else if let t = it as? TextItem {
                    w.f32(t.x); w.f32(t.y); w.f32(t.w); w.f32(t.size)
                    w.u32(t.color); w.i32(t.style); w.utf(t.text)
                    w.f32(t.lineStep)
                    w.i32(Int32(t.runs.count))
                    for r in t.runs { w.i32(r.start); w.i32(r.end); w.i32(r.kind); w.i32(r.value) }
                } else if let im = it as? ImageItem {
                    w.f32(im.x); w.f32(im.y); w.f32(im.w); w.f32(im.h)
                    w.utf(im.file)
                }
            }
        }
        return w.data
    }

    static func decode(_ data: Data) throws -> [Page] {
        var r = BinReader(data)
        guard try r.i32() == Store.magic else { throw StoreError.badFormat("Formato non valido") }
        let version = try r.i32()
        let pc = try r.i32()
        var pages: [Page] = []
        for _ in 0..<max(0, pc) {
            let pg = Page()
            pg.w = try r.f32(); pg.h = try r.f32(); pg.pdfIndex = try r.i32()
            pg.template = try r.i32(); pg.paper = try r.u32()
            let ic = try r.i32()
            for _ in 0..<max(0, ic) {
                let t = try r.u8()
                if t == Item.typeStroke {
                    let s = Stroke()
                    s.tool = try r.u8(); s.style = try r.u8(); s.color = try r.u32(); s.width = try r.f32()
                    s.uniform = try r.bool(); s.recId = try r.i32(); s.timeMs = try r.i32()
                    let np = Int(try r.i32())
                    guard np >= 0, np * 12 <= r.remaining else { throw StoreError.badFormat("Tratto non valido") }
                    var xs = [CGFloat](), ys = [CGFloat](), ps = [CGFloat]()
                    xs.reserveCapacity(np); ys.reserveCapacity(np); ps.reserveCapacity(np)
                    for _ in 0..<np { xs.append(try r.f32()); ys.append(try r.f32()); ps.append(try r.f32()) }
                    s.xs = xs; s.ys = ys; s.ps = ps
                    s.invalidate()
                    pg.items.append(s)
                } else if t == Item.typeText {
                    let ti = TextItem()
                    ti.x = try r.f32(); ti.y = try r.f32(); ti.w = try r.f32(); ti.size = try r.f32()
                    ti.color = try r.u32(); ti.style = try r.i32(); ti.text = try r.utf()
                    if version >= 2 { ti.lineStep = try r.f32() }
                    if version >= 3 {
                        let rc = try r.i32()
                        for _ in 0..<max(0, rc) {
                            ti.runs.append(TextItem.Run(start: try r.i32(), end: try r.i32(), kind: try r.i32(), value: try r.i32()))
                        }
                    }
                    pg.items.append(ti)
                } else if t == Item.typeImage {
                    let im = ImageItem()
                    im.x = try r.f32(); im.y = try r.f32(); im.w = try r.f32(); im.h = try r.f32()
                    im.file = try r.utf()
                    pg.items.append(im)
                } else {
                    throw StoreError.badFormat("Elemento sconosciuto \(t)")
                }
            }
            pages.append(pg)
        }
        return pages
    }
}

struct BinWriter {
    var data = Data()

    init(capacity: Int = 1 << 16) { data.reserveCapacity(capacity) }

    mutating func u8(_ v: UInt8) { data.append(v) }
    mutating func bool(_ v: Bool) { data.append(v ? 1 : 0) }
    mutating func u16(_ v: UInt16) { data.append(UInt8(v >> 8)); data.append(UInt8(v & 0xFF)) }
    mutating func u32(_ v: UInt32) {
        data.append(UInt8(v >> 24)); data.append(UInt8((v >> 16) & 0xFF))
        data.append(UInt8((v >> 8) & 0xFF)); data.append(UInt8(v & 0xFF))
    }
    mutating func i32(_ v: Int32) { u32(UInt32(bitPattern: v)) }
    mutating func f32(_ v: CGFloat) { u32(Float(v).bitPattern) }

    /// writeUTF di Java: UTF-8 modificato (zero su due byte, surrogati separati) con la lunghezza su 2 byte.
    /// Java rifiuta testi oltre 65535 byte: qui si tronca al limite per non perdere tutta la nota.
    mutating func utf(_ s: String) {
        var out: [UInt8] = []
        out.reserveCapacity(s.utf16.count)
        for u in s.utf16 {
            var enc: [UInt8]
            if u >= 0x01 && u <= 0x7F {
                enc = [UInt8(u)]
            } else if u <= 0x7FF {
                enc = [UInt8(0xC0 | ((u >> 6) & 0x1F)), UInt8(0x80 | (u & 0x3F))]
            } else {
                enc = [UInt8(0xE0 | ((u >> 12) & 0x0F)), UInt8(0x80 | ((u >> 6) & 0x3F)), UInt8(0x80 | (u & 0x3F))]
            }
            if out.count + enc.count > 65535 { break }
            out.append(contentsOf: enc)
        }
        u16(UInt16(out.count))
        data.append(contentsOf: out)
    }
}

struct BinReader {
    private let b: [UInt8]
    private var pos = 0

    init(_ d: Data) { b = [UInt8](d) }

    var remaining: Int { b.count - pos }

    private mutating func need(_ n: Int) throws {
        if pos + n > b.count { throw StoreError.badFormat("File troncato") }
    }

    mutating func u8() throws -> UInt8 { try need(1); defer { pos += 1 }; return b[pos] }
    mutating func bool() throws -> Bool { try u8() != 0 }
    mutating func u16() throws -> UInt16 {
        try need(2); defer { pos += 2 }
        return UInt16(b[pos]) << 8 | UInt16(b[pos + 1])
    }
    mutating func u32() throws -> UInt32 {
        try need(4); defer { pos += 4 }
        return UInt32(b[pos]) << 24 | UInt32(b[pos + 1]) << 16 | UInt32(b[pos + 2]) << 8 | UInt32(b[pos + 3])
    }
    mutating func i32() throws -> Int32 { Int32(bitPattern: try u32()) }
    mutating func f32() throws -> CGFloat { CGFloat(Float(bitPattern: try u32())) }

    /// readUTF di Java.
    mutating func utf() throws -> String {
        let len = Int(try u16())
        try need(len)
        var units: [UInt16] = []
        units.reserveCapacity(len)
        var i = pos
        let end = pos + len
        while i < end {
            let c = UInt16(b[i])
            if c < 0x80 {
                units.append(c); i += 1
            } else if c & 0xE0 == 0xC0, i + 1 < end {
                units.append((c & 0x1F) << 6 | UInt16(b[i + 1] & 0x3F)); i += 2
            } else if c & 0xF0 == 0xE0, i + 2 < end {
                units.append((c & 0x0F) << 12 | UInt16(b[i + 1] & 0x3F) << 6 | UInt16(b[i + 2] & 0x3F)); i += 3
            } else {
                throw StoreError.badFormat("Testo non valido")
            }
        }
        pos = end
        return String(decoding: units, as: UTF16.self)
    }
}
