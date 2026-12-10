import SwiftUI
import UniformTypeIdentifiers

/// Cosa si sta trascinando dentro l'app (stato locale del trascinamento, come su Android).
enum LibraryDrag: Equatable {
    case notes([String])
    case folder(String)
}

/// Dove cade una cartella trascinata su una riga.
enum DropZone { case before, inside, after, root }

/// Fogli e finestre della libreria.
enum LibrarySheet: Identifiable {
    case newFolder(parent: String)
    case folderColor(Folder)
    case moveFolder(Folder)
    case moveNotes([Note])
    case newNote
    case newWhiteboard
    case settings
    case whatsNew(title: String, markdown: String)
    case scan
    case study

    var id: String {
        switch self {
        case .newFolder(let p): return "newFolder" + p
        case .folderColor(let f): return "color" + f.id
        case .moveFolder(let f): return "moveFolder" + f.id
        case .moveNotes(let n): return "moveNotes" + n.map { $0.id }.joined()
        case .newNote: return "newNote"
        case .newWhiteboard: return "newWhiteboard"
        case .settings: return "settings"
        case .whatsNew(let t, _): return "whatsNew" + t
        case .scan: return "scan"
        case .study: return "study"
        }
    }
}

enum LibraryAlert {
    case renameFolder(Folder)
    case renameNote(Note)
    case deleteFolder(Folder)
    case deleteNotes([Note])
    case restore(URL)
}

enum ImportKind { case pdf, backup }

/// Stato e azioni della libreria (porting della logica di MainActivity).
@MainActor
final class LibraryModel: ObservableObject {
    static let secAll = "all", secRecent = "recent", secAudio = "audio", secPdf = "pdf", subjPrefix = "s:"
    static let sortNames = ["Modificate di recente", "Titolo A–Z", "Create di recente"]
    static let folderColors: [ARGB] = [0xFF2F5D8A, 0xFF5B8A6B, 0xFFC0643F, 0xFFC9A03A, 0xFF7D4E7A, 0xFF5E6B78, 0xFFA8433F, 0xFF2F7F86]
    static let week: Int64 = 7 * 24 * 60 * 60 * 1000

    let store = Store.shared
    private let defaults = UserDefaults.standard

    @Published private(set) var notes: [Note] = []
    @Published private(set) var folders: [Folder] = []
    @Published private(set) var thumbStamps: [String: Double] = [:]
    @Published private(set) var loadedOnce = false
    @Published var section: String { didSet { defaults.set(section, forKey: "section") } }
    @Published var query = ""
    @Published var sortMode: Int { didSet { defaults.set(sortMode, forKey: "sort") } }

    // selezione multipla
    @Published var selecting = false
    @Published var selected = Set<String>()

    // trascinamento
    @Published var dragging: LibraryDrag?
    @Published var dropHover: (id: String, zone: DropZone)?

    // finestre
    @Published var sheet: LibrarySheet?
    @Published var alert: LibraryAlert?
    @Published var promptText = ""
    @Published var showBackupChoice = false
    @Published var importKind: ImportKind?
    @Published var exportFile: URLDocument?
    @Published var openNoteID: String?
    @Published var toast: String?
    @Published var busy = false

    private var loadGen = 0
    private var toastTask: Task<Void, Never>?

    init() {
        section = UserDefaults.standard.string(forKey: "section") ?? LibraryModel.secAll
        sortMode = max(0, min(2, UserDefaults.standard.integer(forKey: "sort")))
    }

    // MARK: - Dati

    func reload() {
        loadGen += 1
        let gen = loadGen
        let store = self.store
        DispatchQueue.global(qos: .userInitiated).async {
            store.waitForPendingWrites()
            let list = store.listNotes()
            let subs = store.loadFolders()
            var stamps: [String: Double] = [:]
            for n in list {
                let t = n.file("thumb.png")
                let d = (try? t.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
                stamps[n.id] = d?.timeIntervalSince1970 ?? 0
            }
            DispatchQueue.main.async {
                guard gen == self.loadGen else { return }
                self.notes = list
                self.folders = subs
                let ids = Set(list.map { $0.id })
                self.selected.formIntersection(ids)
                self.thumbStamps = stamps
                self.loadedOnce = true
                if self.section.hasPrefix(LibraryModel.subjPrefix) && self.folder(self.subjectId(of: self.section)) == nil {
                    self.section = LibraryModel.secAll
                }
            }
        }
    }

    /// Le cartelle sono classi: dopo una modifica si avvisa la vista e si salva.
    func foldersChanged(save: Bool = true) {
        objectWillChange.send()
        if save { store.saveFolders(folders) }
    }

    func folder(_ id: String) -> Folder? {
        id.isEmpty ? nil : folders.first { $0.id == id }
    }

    /// La cartella id è `folder` o sta dentro `folder` (a qualsiasi profondità).
    func within(_ id: String, _ folder: String) -> Bool {
        var seen = Set<String>()
        var cur: String? = id
        while let c = cur, !c.isEmpty, seen.insert(c).inserted {
            if c == folder { return true }
            cur = self.folder(c)?.parent
        }
        return false
    }

    /// Cartella madre esistente ("" se al primo livello o se la madre non c'è più).
    func parentOf(_ s: Folder) -> String {
        !s.parent.isEmpty && folder(s.parent) != nil && s.parent != s.id ? s.parent : ""
    }

    func children(_ parent: String) -> [Folder] { folders.filter { parentOf($0) == parent } }

    /// Cartelle in ordine di albero con la profondità (per gli elenchi a scelta).
    func tree(_ parent: String = "", depth: Int = 0, skip: String? = nil) -> [(Folder, Int)] {
        var out: [(Folder, Int)] = []
        for s in children(parent) where s.id != skip {
            out.append((s, depth))
            out += tree(s.id, depth: depth + 1, skip: skip)
        }
        return out
    }

    func subjectId(of sec: String) -> String {
        sec.hasPrefix(LibraryModel.subjPrefix) ? String(sec.dropFirst(LibraryModel.subjPrefix.count)) : ""
    }

    var currentFolderId: String { subjectId(of: section) }

    func inSection(_ n: Note, _ sec: String, now: Int64) -> Bool {
        switch sec {
        case LibraryModel.secAll: return true
        case LibraryModel.secRecent: return now - n.modified <= LibraryModel.week
        case LibraryModel.secAudio: return !n.recordings.isEmpty
        case LibraryModel.secPdf: return n.hasPdf
        default: return sec.hasPrefix(LibraryModel.subjPrefix) && within(n.subject, subjectId(of: sec))
        }
    }

    func countIn(_ sec: String) -> Int {
        let now = Store.nowMs()
        return notes.reduce(0) { $0 + (inSection($1, sec, now: now) ? 1 : 0) }
    }

    func sectionName(_ sec: String) -> String {
        switch sec {
        case LibraryModel.secAll: return "Tutte le note"
        case LibraryModel.secRecent: return "Recenti"
        case LibraryModel.secAudio: return "Con audio"
        case LibraryModel.secPdf: return "PDF"
        default: return folder(subjectId(of: sec))?.name ?? "Tutte le note"
        }
    }

    func selectSection(_ sec: String) {
        section = sec
    }

    func folderColor(of id: String) -> ARGB? { folder(id)?.color }

    // MARK: - Filtro e ricerca

    /// Minuscole, senza accenti, spazi compattati: «Perché  Così» → «perche cosi».
    static func fold(_ s: String) -> String {
        let n = s.lowercased().folding(options: [.diacriticInsensitive], locale: Locale(identifier: "it_IT"))
        return n.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
    }

    /// Note mostrate nella sezione, filtrate e ordinate, con l'eventuale estratto trovato nel contenuto.
    var shown: [(note: Note, snippet: String?)] {
        let now = Store.nowMs()
        let q = LibraryModel.fold(query)
        var out: [(Note, String?)] = []
        for n in notes where inSection(n, section, now: now) {
            if !q.isEmpty {
                if !LibraryModel.fold(n.title).contains(q) {
                    // punto d'aggancio della ricerca nella scrittura a mano
                    guard let snip = LibraryHooks.contentMatch?(n, q) else { continue }
                    out.append((n, snip))
                    continue
                }
            }
            out.append((n, nil))
        }
        switch sortMode {
        case 1:
            out.sort { $0.0.title.compare($1.0.title, options: [.caseInsensitive], locale: Locale(identifier: "it_IT")) == .orderedAscending }
        case 2:
            out.sort { $0.0.created > $1.0.created }
        default:
            out.sort { $0.0.modified > $1.0.modified }
        }
        return out.map { (note: $0.0, snippet: $0.1) }
    }

    func cycleSort() {
        sortMode = (sortMode + 1) % 3
        show("Ordinamento: " + LibraryModel.sortNames[sortMode])
    }

    func emptyText(shownEmpty: Bool) -> String? {
        guard loadedOnce, shownEmpty else { return nil }
        if !query.trimmingCharacters(in: .whitespaces).isEmpty { return "Nessuna nota corrisponde a «\(query.trimmingCharacters(in: .whitespaces))»" }
        if notes.isEmpty || section == LibraryModel.secAll || section.hasPrefix(LibraryModel.subjPrefix) {
            return "Ancora nessuna nota: tocca «Nuova nota» per iniziare"
        }
        return "Nessuna nota in questa sezione"
    }

    // MARK: - Messaggi

    func show(_ text: String) {
        toastTask?.cancel()
        withAnimation(.easeOut(duration: 0.15)) { toast = text }
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.2)) { self?.toast = nil }
        }
    }

    // MARK: - Cartelle

    /// Colore proposto per una nuova cartella: il primo non ancora usato.
    var nextFolderColor: ARGB {
        for c in LibraryModel.folderColors where !folders.contains(where: { $0.color == c }) { return c }
        return LibraryModel.folderColors[folders.count % LibraryModel.folderColors.count]
    }

    func createFolder(name: String, color: ARGB, parent: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { show("Scrivi un nome per la cartella"); return }
        let s = Folder()
        s.id = UUID().uuidString.lowercased()
        s.name = n
        s.color = color
        s.parent = parent
        folder(parent)?.collapsed = false
        folders.append(s)
        foldersChanged()
        selectSection(LibraryModel.subjPrefix + s.id)
    }

    func renameFolder(_ s: Folder, _ name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return }
        s.name = n
        foldersChanged()
    }

    func setColor(_ s: Folder, _ c: ARGB) {
        s.color = c
        foldersChanged()
    }

    func toggleCollapsed(_ s: Folder) {
        s.collapsed.toggle()
        foldersChanged()
    }

    /// La cartella può andare lì? Non dentro sé stessa né dentro una sua sottocartella.
    func canDrop(_ f: String, on target: String, zone: DropZone) -> Bool {
        if zone == .root { return true }
        return f != target && !within(target, f)
    }

    /// Sposta la cartella: dentro un'altra, prima o dopo un'altra (stessa madre), o al primo livello.
    func moveFolder(_ f: Folder, to targetId: String, zone: DropZone) {
        let target = folder(targetId)
        folders.removeAll { $0 === f }
        if zone == .root || target == nil {
            f.parent = ""
            folders.append(f)
        } else if let target, zone == .inside {
            f.parent = target.id
            target.collapsed = false
            folders.append(f)
            show("«\(f.name)» spostata in «\(target.name)»")
        } else if let target {
            f.parent = parentOf(target)
            let i = folders.firstIndex { $0 === target } ?? folders.count
            folders.insert(f, at: zone == .before ? i : min(folders.count, i + 1))
        }
        foldersChanged()
    }

    func deleteFolder(_ s: Folder) {
        let up = parentOf(s)
        for k in folders where k.parent == s.id { k.parent = up }
        folders.removeAll { $0 === s }
        foldersChanged()
        let affected = notes.filter { $0.subject == s.id }
        for n in affected { n.subject = up; store.saveMetaAsync(n) }
        if section == LibraryModel.subjPrefix + s.id {
            section = up.isEmpty ? LibraryModel.secAll : LibraryModel.subjPrefix + up
        }
        objectWillChange.send()
    }

    func deleteFolderMessage(_ s: Folder) -> String {
        let up = folder(parentOf(s))
        let whereTo = up != nil ? "nella cartella «\(up!.name)»" : "fuori dalle cartelle"
        return "Le note e le sottocartelle di «\(s.name)» non verranno eliminate: passeranno \(whereTo)."
    }

    // MARK: - Note

    func open(_ id: String) {
        openNoteID = id
    }

    /// Nome di una nuova nota secondo il modello delle impostazioni.
    func newNoteName() -> String {
        let sid = currentFolderId
        var n = 1
        for x in notes where sid.isEmpty || sid == x.subject { n += 1 }
        return Settings.formatNoteName(Settings.noteName, folder: folder(sid)?.name ?? "", when: Date(), n: n)
    }

    func newNoteTapped() {
        if Settings.quickNew {
            createNote(LibraryPaper(template: Settings.defaultTemplate, paper: Settings.defaultPaper, sizeIndex: Settings.defaultSize))
        } else {
            sheet = .newNote
        }
    }

    func createNote(_ c: LibraryPaper) {
        let size = c.sizeIndex >= 0 && c.sizeIndex < Page.sizes.count ? c.sizeIndex : 0
        defaults.set(Int(c.template), forKey: "new_template")
        defaults.set(Int(Int32(bitPattern: c.paper)), forKey: "new_paper")
        defaults.set(size, forKey: "new_size")
        let n = store.create(title: newNoteName(), folder: currentFolderId)
        n.template = c.template
        n.paper = c.paper
        n.sizeIndex = size
        n.pages = [n.newPage()]
        n.pageCount = 1
        do { try store.save(n) } catch { show("Impossibile creare la nota"); return }
        notes.insert(n, at: 0)
        open(n.id)
    }

    var whiteboardDefaults: LibraryPaper {
        let t = defaults.object(forKey: "wb_template") != nil ? Int32(truncatingIfNeeded: defaults.integer(forKey: "wb_template")) : TemplateID.dotsBig
        let p = defaults.object(forKey: "wb_paper") != nil ? ARGB(truncatingIfNeeded: defaults.integer(forKey: "wb_paper")) : 0xFFFFFFFF
        return LibraryPaper(template: t, paper: p, sizeIndex: 0)
    }

    func createWhiteboard(_ c: LibraryPaper) {
        defaults.set(Int(c.template), forKey: "wb_template")
        defaults.set(Int(Int32(bitPattern: c.paper)), forKey: "wb_paper")
        let n = store.createWhiteboard(title: "Lavagna " + LibraryModel.titleDate.string(from: Date()),
                                       folder: currentFolderId, template: c.template, paper: c.paper)
        do { try store.save(n) } catch { show("Impossibile creare la lavagna"); return }
        notes.insert(n, at: 0)
        open(n.id)
    }

    static let titleDate: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "it_IT"); f.dateFormat = "d MMM yyyy"; return f
    }()

    static let cardDate: DateFormatter = {
        let f = DateFormatter(); f.locale = Locale(identifier: "it_IT"); f.dateFormat = "dd MMM yyyy, HH:mm"; return f
    }()

    func renameNote(_ n: Note, _ name: String) {
        let t = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        n.title = t
        objectWillChange.send()
        store.saveMetaAsync(n)
    }

    /// Sposta le note nella cartella indicata ("" = nessuna cartella).
    func moveNotes(_ list: [Note], to folderId: String) {
        let moved = store.move(list, to: folderId)
        objectWillChange.send()
        guard moved > 0 else { return }
        if let s = folder(folderId) {
            show(moved == 1 ? "Nota spostata in «\(s.name)»" : "\(moved) note spostate in «\(s.name)»")
        } else {
            show(moved == 1 ? "Nota tolta dalla cartella" : "\(moved) note tolte dalla cartella")
        }
    }

    func duplicate(_ list: [Note]) {
        guard !list.isEmpty else { return }
        let store = self.store
        DispatchQueue.global(qos: .userInitiated).async {
            var ok = 0
            for n in list { if (try? store.duplicate(n)) != nil { ok += 1 } }
            DispatchQueue.main.async {
                if ok == 0 { self.show(list.count == 1 ? "Impossibile duplicare la nota" : "Impossibile duplicare le note") }
                else { self.show(ok == 1 ? "Nota duplicata" : "\(ok) note duplicate") }
                self.exitSelection()
                self.reload()
            }
        }
    }

    func deleteTitle(_ list: [Note]) -> String { list.count == 1 ? "Eliminare la nota?" : "Eliminare \(list.count) note?" }

    func deleteMessage(_ list: [Note]) -> String {
        list.count == 1 ? "«\(list[0].title)» verrà eliminata definitivamente." : "Le note selezionate verranno eliminate definitivamente."
    }

    func delete(_ list: [Note]) {
        let ids = Set(list.map { $0.id })
        notes.removeAll { ids.contains($0.id) }
        selected.subtract(ids)
        exitSelection()
        let store = self.store
        store.ioQueue.async {
            for n in list { store.delete(n) }
            DispatchQueue.main.async { self.reload() }
        }
    }

    /// Esporta in PDF tramite l'editor e condivide i file.
    func exportPDF(_ list: [Note]) {
        guard !list.isEmpty else { return }
        guard let hook = LibraryHooks.exportPDF else { show("Esportazione PDF non ancora disponibile"); return }
        show("Esportazione…")
        Task {
            do {
                let urls = try await hook(list)
                if urls.isEmpty { show("Esportazione non riuscita"); return }
                exitSelection()
                presentShareSheet(urls)
            } catch {
                show("Esportazione non riuscita")
            }
        }
    }

    /// Condivide la nota come file .tratto (lo stesso formato del backup).
    func shareTratto(_ n: Note) {
        let store = self.store
        DispatchQueue.global(qos: .userInitiated).async {
            let url = try? Backup.makeNoteFile(n, store: store)
            DispatchQueue.main.async {
                guard let url else { self.show("Impossibile esportare la nota"); return }
                presentShareSheet([url])
            }
        }
    }

    // MARK: - Selezione multipla

    func enterSelection(_ first: String? = nil) {
        selecting = true
        selected.removeAll()
        if let first { selected.insert(first) }
    }

    func exitSelection() {
        guard selecting else { return }
        selecting = false
        selected.removeAll()
    }

    func toggleSelected(_ n: Note) {
        if selected.contains(n.id) { selected.remove(n.id) } else { selected.insert(n.id) }
    }

    func allShownSelected(_ shownIds: [String]) -> Bool {
        !shownIds.isEmpty && shownIds.allSatisfy { selected.contains($0) }
    }

    func toggleSelectAll(_ shownIds: [String]) {
        if allShownSelected(shownIds) { selected.subtract(shownIds) } else { selected.formUnion(shownIds) }
    }

    /// Note selezionate ancora presenti, nell'ordine della libreria.
    var selectedNotes: [Note] { notes.filter { selected.contains($0.id) } }

    /// Esegue un'azione sulle note selezionate, avvisando se non ce ne sono.
    func withSelection(_ action: ([Note]) -> Void) {
        let l = selectedNotes
        if l.isEmpty { show("Nessuna nota selezionata"); return }
        action(l)
    }

    var selectionTitle: String {
        let c = selected.count
        return c == 0 ? "Tocca le note da selezionare" : c == 1 ? "1 selezionata" : "\(c) selezionate"
    }

    // MARK: - Trascinamento

    func notesForDrag(_ n: Note) -> [String] {
        if selecting && selected.contains(n.id) { return selectedNotes.map { $0.id } }
        return [n.id]
    }

    /// Rilascio su una riga della barra laterale: `targetId` "" = «Tutte le note» (via dalla cartella / primo livello).
    func performDrop(on targetId: String, zone: DropZone) -> Bool {
        defer { dragging = nil; dropHover = nil }
        switch dragging {
        case .notes(let ids):
            let list = notes.filter { ids.contains($0.id) }
            moveNotes(list, to: targetId)
            return true
        case .folder(let fid):
            guard let f = folder(fid), canDrop(fid, on: targetId, zone: zone) else { return false }
            moveFolder(f, to: targetId, zone: zone)
            return true
        case nil:
            return false
        }
    }

    // MARK: - PDF, backup e ripristino

    func importPDF(_ url: URL, title: String? = nil) {
        guard let hook = LibraryHooks.importPDF else { show("Importazione PDF non ancora disponibile"); return }
        let folderId = currentFolderId
        show("Importazione…")
        Task {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            do {
                let id = try await hook(url, folderId, title)
                reload()
                open(id)
            } catch {
                show(title != nil ? "Impossibile importare la scansione" : "Impossibile importare il PDF")
            }
        }
    }

    func exportBackup() {
        show("Salvataggio del backup…")
        let store = self.store
        DispatchQueue.global(qos: .userInitiated).async {
            let url = try? Backup.makeBackupFile(store: store)
            DispatchQueue.main.async {
                guard let url else { self.show("Impossibile salvare il backup"); return }
                self.exportFile = URLDocument(url: url)
            }
        }
    }

    func restoreBackup(_ url: URL) {
        show("Ripristino…")
        let store = self.store
        DispatchQueue.global(qos: .userInitiated).async {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            // si copia prima in una cartella temporanea: il file scelto può stare su un fornitore remoto
            var count = -1
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".zip")
            do {
                try? FileManager.default.removeItem(at: tmp)
                try FileManager.default.copyItem(at: url, to: tmp)
                defer { try? FileManager.default.removeItem(at: tmp) }
                count = try Backup.importAll(from: tmp, store: store)
            } catch {
                print("Tratto: ripristino non riuscito", error)
            }
            DispatchQueue.main.async {
                if count < 0 { self.show("Impossibile ripristinare il backup"); return }
                self.show(count == 1 ? "Ripristinata 1 nota" : "Ripristinate \(count) note")
                self.reload()
            }
        }
    }

    /// File aperto da fuori (Files, AirDrop): una nota .tratto o un backup .zip, oppure un PDF.
    func openExternal(_ url: URL) {
        if url.pathExtension.lowercased() == "pdf" { importPDF(url); return }
        alert = .restore(url)
    }
}

/// Documento che avvolge un file già pronto, per fileExporter (iOS 16).
struct URLDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.zip, .data] }
    static var writableContentTypes: [UTType] { [.zip, .data] }
    let url: URL

    init(url: URL) { self.url = url }

    init(configuration: ReadConfiguration) throws { throw CocoaError(.fileReadUnsupportedScheme) }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        try FileWrapper(url: url, options: .immediate)
    }
}

extension UTType {
    /// Nota singola di Tratto (zip nel formato del backup).
    static var trattoNote: UTType { UTType(filenameExtension: Backup.noteExtension, conformingTo: .zip) ?? .zip }
}
