import Foundation

/// Backup e ripristino dell'intera libreria in un file zip, come BackupTools.java:
/// manifest.json, subjects.json, groups.json e notes/<id>/** (i file *.tmp sono esclusi).
/// Una nota singola si esporta nello stesso formato con l'estensione .tratto.
enum Backup {
    static let app = "Tratto"
    static let version = 1
    static let noteExtension = "tratto"
    private static let manifest = "manifest.json", subjects = "subjects.json", groups = "groups.json", notes = "notes/"

    // MARK: - Esportazione

    /// Scrive il backup di tutte le note in `url`.
    static func exportAll(to url: URL, store: Store = .shared) throws {
        store.waitForPendingWrites()
        let zip = try ZipWriter(url: url)
        try writeHeader(zip, store: store)
        let fm = FileManager.default
        let dirs = (try? fm.contentsOfDirectory(at: store.root, includingPropertiesForKeys: nil)) ?? []
        for d in dirs where fm.fileExists(atPath: d.appendingPathComponent("meta.json").path) {
            try addDir(zip, prefix: notes + d.lastPathComponent + "/", dir: d)
        }
        try zip.finish()
    }

    /// Backup di una sola nota (ripristinabile con importAll).
    static func exportNote(id: String, to url: URL, store: Store = .shared) throws {
        store.waitForPendingWrites()
        let zip = try ZipWriter(url: url)
        try writeHeader(zip, store: store)
        try addDir(zip, prefix: notes + id + "/", dir: store.dir(of: id))
        try zip.finish()
    }

    /// File temporaneo "<titolo>.tratto" pronto da condividere.
    static func makeNoteFile(_ n: Note, store: Store = .shared) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("share-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent(safeFileName(n.title) + "." + noteExtension)
        try exportNote(id: n.id, to: url, store: store)
        return url
    }

    /// File temporaneo "Tratto backup <data>.zip" pronto da salvare.
    static func makeBackupFile(store: Store = .shared) throws -> URL {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("backup-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("Tratto backup \(f.string(from: Date())).zip")
        try exportAll(to: url, store: store)
        return url
    }

    private static func writeHeader(_ zip: ZipWriter, store: Store) throws {
        var m = JSONOut()
        m.object { o in
            o.key("app"); o.string(app); o.key("version"); o.int(Int64(version)); o.key("created"); o.int(Store.nowMs())
        }
        try zip.add(manifest, data: Data(m.text.utf8))
        let fm = FileManager.default
        if fm.fileExists(atPath: store.subjectsFile.path) { try zip.addFile(subjects, url: store.subjectsFile) }
        if fm.fileExists(atPath: store.groupsFile.path) { try zip.addFile(groups, url: store.groupsFile) }
    }

    private static func addDir(_ zip: ZipWriter, prefix: String, dir: URL) throws {
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        for f in items {
            let name = f.lastPathComponent
            if (try? f.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                try addDir(zip, prefix: prefix + name + "/", dir: f)
            } else if !name.hasSuffix(".tmp") {
                try zip.addFile(prefix + name, url: f)
            }
        }
    }

    static func safeFileName(_ s: String) -> String {
        var r = s.replacingOccurrences(of: "[\\\\/:*?\"<>|\\p{Cntrl}]", with: "_", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        if r.count > 80 { r = String(r.prefix(80)).trimmingCharacters(in: .whitespaces) }
        if r.isEmpty || r.hasPrefix(".") { r = "Nota" + r }
        return r
    }

    // MARK: - Ripristino

    /// Importa un backup (.zip) o una nota (.tratto). Le note il cui id esiste già vengono importate
    /// come copie con un nuovo id; le cartelle vengono unite per id. Restituisce il numero di note importate.
    @discardableResult
    static func importAll(from url: URL, store: Store = .shared) throws -> Int {
        let fm = FileManager.default
        let staging = store.base.appendingPathComponent("restore-" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }
        let zip = try ZipReader(url: url)
        var manifestOk = false
        for e in zip.entries {
            try checkName(e.name)
            if e.isDirectory { continue }
            if e.name == manifest {
                manifestOk = checkManifest(try zip.read(e))
            } else if e.name == subjects || e.name == groups || (e.name.hasPrefix(notes) && !e.name.hasSuffix(".tmp")) {
                let dst = staging.appendingPathComponent(e.name)
                // checkName ha già escluso ".." e i percorsi assoluti: basta il controllo sul prefisso
                guard dst.path.hasPrefix(staging.path + "/") else {
                    throw StoreError.badFormat("Voce non valida nel backup: \(e.name)")
                }
                try fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
                try zip.read(e).write(to: dst)
            }
        }
        guard manifestOk else { throw StoreError.badFormat("Il file non è un backup di Tratto") }

        // note
        var count = 0
        try? fm.createDirectory(at: store.root, withIntermediateDirectories: true)
        let dirs = (try? fm.contentsOfDirectory(at: staging.appendingPathComponent("notes"), includingPropertiesForKeys: nil)) ?? []
        for d in dirs {
            let meta = d.appendingPathComponent("meta.json")
            guard fm.fileExists(atPath: meta.path),
                  let data = try? Data(contentsOf: meta),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            var id = d.lastPathComponent
            if !safeId(id) || fm.fileExists(atPath: store.dir(of: id).path) { id = UUID().uuidString.lowercased() }
            if id != (obj["id"] as? String) {
                // si riscrive meta.json con il nuovo id, mantenendo le altre chiavi
                if let n = store.loadMeta(d) {
                    n.id = id
                    try Store.writeTextAtomic(meta, Store.metaJSON(n))
                }
            }
            let target = store.dir(of: id)
            do { try fm.moveItem(at: d, to: target) } catch { try fm.copyItem(at: d, to: target) }
            count += 1
        }

        // divisori e cartelle
        let grp = staging.appendingPathComponent(groups)
        if fm.fileExists(atPath: grp.path) { mergeGroups(store, grp) }
        let subj = staging.appendingPathComponent(subjects)
        if fm.fileExists(atPath: subj.path) { mergeFolders(store, subj) }
        return count
    }

    /// Rifiuta percorsi assoluti e qualsiasi risalita di cartella.
    private static func checkName(_ name: String) throws {
        if name.isEmpty || name.contains("..") || name.hasPrefix("/") || name.hasPrefix("\\") || name.contains("\\")
            || name.contains(":") || name.contains("\u{0}") {
            throw StoreError.badFormat("Voce non valida nel backup: \(name)")
        }
    }

    private static func safeId(_ id: String) -> Bool {
        !id.isEmpty && id.count <= 64 && id.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil
    }

    private static func checkManifest(_ data: Data) -> Bool {
        guard let m = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return false }
        return (m["app"] as? String) == app && Store.optInt(m, "version", 0) >= 1
    }

    private static func mergeGroups(_ store: Store, _ f: URL) {
        var list = store.loadGroups()
        var ids = Set(list.map { $0.id })
        guard let a = Store.readJSON(f) as? [Any] else { return }
        var changed = false
        for x in a {
            guard let o = x as? [String: Any] else { continue }
            let id = o["id"] as? String ?? ""
            if id.isEmpty || ids.contains(id) { continue }
            list.append(Store.Group(id: id, name: o["name"] as? String ?? "Divisore",
                                    collapsed: Store.optBool(o, "collapsed", false), order: list.count))
            ids.insert(id)
            changed = true
        }
        if changed { store.saveGroups(list) }
    }

    private static func mergeFolders(_ store: Store, _ f: URL) {
        var list = store.loadFolders()
        var ids = Set(list.map { $0.id })
        guard let a = Store.readJSON(f) as? [Any] else { return }
        var changed = false
        for x in a {
            guard let o = x as? [String: Any] else { continue }
            let id = o["id"] as? String ?? ""
            if id.isEmpty || ids.contains(id) { continue }
            let s = Folder()
            s.id = id
            s.name = o["name"] as? String ?? "Materia"
            s.color = Store.optARGB(o, "color", 0xFF3A6EA5)
            // Android qui conserva solo il vecchio divisore; si tiene anche la cartella madre
            let parent = o["parent"] as? String ?? ""
            s.parent = parent.isEmpty ? (o["group"] as? String ?? "") : parent
            s.collapsed = Store.optBool(o, "collapsed", false)
            list.append(s)
            ids.insert(id)
            changed = true
        }
        if changed { store.saveFolders(list) }
    }
}
