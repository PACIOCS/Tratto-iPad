import Foundation
import Network
import UIKit

/// Backup delle note nella cartella «Tratto» di Google Drive (porting di DriveBackup.java).
/// In «Tratto/Backup» c'è il file "<titolo>.tratto" di ogni nota (zip nel formato del backup, ripristinabile, con
/// l'id della nota nelle appProperties), in «Tratto/PDF» il PDF leggibile; dentro entrambe le note sono divise in
/// cartelle come nella barra laterale dell'app. Si caricano solo le note cambiate; se una nota cambia cartella i suoi
/// file la seguono e le cartelle rimaste vuote vengono eliminate.
/// Le note eliminate dal dispositivo restano su Drive (è un backup, non una sincronizzazione).
/// Struttura, nomi e appProperties sono quelli di Android: i backup dei due sistemi si ripristinano a vicenda.
enum DriveBackup {
    /// Quando fare il backup.
    static let modeOnChange = 0, modeDaily = 1, modeManual = 2
    static let modeNames = ["Dopo ogni modifica", "Una volta al giorno", "Solo a mano"]
    static let modeHints = ["Pochi secondi dopo che chiudi una nota modificata", "Un controllo al giorno, quando c'è rete",
                            "Solo quando premi «Esegui il backup ora»"]

    private static let backupTop = "Backup", pdfTop = "PDF"

    // MARK: - Preferenze (stesse chiavi di Android)

    private static var d: UserDefaults { .standard }

    static var connected: Bool { !email.isEmpty }
    static var email: String { d.string(forKey: "drive_email") ?? "" }
    static var mode: Int { max(0, min(2, d.object(forKey: "drive_mode") as? Int ?? modeOnChange)) }
    static var auto: Bool { mode != modeManual }
    /// L'utente ha già scelto le opzioni di backup (finestra mostrata al primo collegamento).
    static var configured: Bool { d.bool(forKey: "drive_configured") }
    static var wifiOnly: Bool { d.bool(forKey: "drive_wifi") }
    /// Millisecondi dell'ultimo backup riuscito (0 = mai).
    static var lastRun: Int64 { Int64(d.double(forKey: "drive_last")) }
    static var lastError: String { d.string(forKey: "drive_error") ?? "" }

    static func setOptions(mode: Int, wifiOnly: Bool) {
        d.set(mode, forKey: "drive_mode")
        d.set(wifiOnly, forKey: "drive_wifi")
        d.set(true, forKey: "drive_configured")
        Task { @MainActor in DriveScheduler.shared.reschedule(soon: false) }
    }

    /// Stato per nota: "idBackup|modificata|idPdf|cartellaBackup|cartellaPdf".
    private static var state: [String: String] {
        get { d.dictionary(forKey: "drive_state") as? [String: String] ?? [:] }
        set { d.set(newValue, forKey: "drive_state") }
    }

    /// Id delle cartelle su Drive, per percorso ("Backup", "Backup/Scuola/Storia", "PDF/…").
    private static var folders: [String: String] {
        get { d.dictionary(forKey: "drive_folders") as? [String: String] ?? [:] }
        set { d.set(newValue, forKey: "drive_folders") }
    }

    private static func setFolder(_ key: String, _ id: String?) {
        var f = folders
        f[key] = id
        folders = f
    }

    static func onConnected(email: String) {
        // un altro account: i file caricati da questo dispositivo non sono suoi
        if email != self.email {
            state = [:]
            folders = [:]
            d.removeObject(forKey: "drive_folder")
            d.removeObject(forKey: "drive_last")
        }
        d.set(email, forKey: "drive_email")
        d.removeObject(forKey: "drive_error")
        Task { @MainActor in
            DriveScheduler.shared.changed()
            DriveScheduler.shared.reschedule(soon: true)
        }
    }

    static func disconnect() async {
        for k in ["drive_email", "drive_folder", "drive_error", "drive_state", "drive_folders", "drive_last", "drive_try"] {
            d.removeObject(forKey: k)
        }
        await MainActor.run { DriveScheduler.shared.cancel(); DriveScheduler.shared.changed() }
        await DriveAuth.shared.signOut()
    }

    /// Note modificate dopo l'ultimo caricamento (o mai caricate): serve un backup.
    static func hasChanges() -> Bool {
        let st = state
        for n in Store.shared.listNotes() {
            let s = (st[n.id] ?? "").components(separatedBy: "|")
            if s.count < 3 || s[0].isEmpty || s[2].isEmpty || Int64(s[1]) != n.modified { return true }
        }
        return false
    }

    // MARK: - Backup

    private static let lock = DriveLock()

    /// Carica le note nuove o modificate. Restituisce quante ne ha caricate. Un backup alla volta.
    static func run(progress: ((String) -> Void)? = nil) async throws -> Int {
        await lock.acquire()
        defer { Task { await lock.release() } }
        guard connected else { return 0 }
        d.set(Date().timeIntervalSince1970 * 1000, forKey: "drive_try")
        do {
            let n = try await runLocked(progress)
            d.set(Date().timeIntervalSince1970 * 1000, forKey: "drive_last")
            d.removeObject(forKey: "drive_error")
            await MainActor.run { DriveScheduler.shared.changed() }
            return n
        } catch {
            if !(error is CancellationError) { d.set(DriveNet.explain(error), forKey: "drive_error") }
            await MainActor.run { DriveScheduler.shared.changed() }
            throw error
        }
    }

    private static func folderId() async throws -> String {
        var id = d.string(forKey: "drive_folder") ?? ""
        if id.isEmpty {
            id = try await Drive.folder(Drive.folderName, parent: "root")
            d.set(id, forKey: "drive_folder")
        }
        return id
    }

    /// Percorso della nota dentro «Backup» o «PDF»: le cartelle dell'app, dalla più esterna; vuoto se non è in una cartella.
    private static func subPath(_ n: Note, _ byId: [String: Folder]) -> [String] {
        var out: [String] = []
        var seen = Set<String>()
        var s = n.subject.isEmpty ? nil : byId[n.subject]
        while let f = s, seen.insert(f.id).inserted {
            out.insert(safe(f.name), at: 0)
            s = f.parent.isEmpty ? nil : byId[f.parent]
        }
        return out
    }

    /// Id della cartella «Tratto/top/a/b…», creando quelle che mancano.
    private static func ensureFolder(root: String, top: String, sub: [String], used: inout Set<String>) async throws -> String {
        var key = top, parent = root
        let parts = [top] + sub
        for (i, name) in parts.enumerated() {
            if i > 0 { key += "/" + name }
            var id = folders[key] ?? ""
            if id.isEmpty {
                id = try await Drive.folder(name, parent: parent)
                setFolder(key, id)
            }
            used.insert(key)
            parent = id
        }
        return parent
    }

    /// Porta un file già caricato nella cartella giusta (la nota ha cambiato cartella, o viene da una disposizione
    /// precedente). Restituisce l'id della cartella in cui ora si trova, nil se il file non c'è più su Drive.
    private static func relocate(_ id: String, from: String, to: String) async throws -> String? {
        do {
            var from = from
            if from.isEmpty { from = try await Drive.parent(id) }
            if to != from { try await Drive.move(id, to: to, from: from) }
            return to
        } catch where error.isDriveNotFound {
            return nil
        }
    }

    /// Elimina le cartelle create da Tratto rimaste vuote (cartelle rinominate o svuotate).
    private static func cleanFolders(_ used: Set<String>) async {
        // prima le più profonde, così si svuotano anche le cartelle madri
        let keys = folders.keys.sorted { $0.split(separator: "/").count > $1.split(separator: "/").count }
        for k in keys {
            if used.contains(k) || !k.contains("/") { continue }
            guard let id = folders[k] else { continue }
            do {
                if try await Drive.hasChildren(id) { continue }
                try await Drive.delete(id)
            } catch {
                if !error.isDriveNotFound { continue }
            }
            setFolder(k, nil)
        }
    }

    private static func runLocked(_ progress: ((String) -> Void)?) async throws -> Int {
        _ = try await DriveAuth.shared.token()
        let store = Store.shared
        let notes = store.listNotes()
        var root: String
        do {
            root = try await folderId()
            // la cartella potrebbe essere stata cestinata: se non risponde la si ricrea
            _ = try await Drive.list(root)
        } catch where error.isDriveNotFound {
            d.removeObject(forKey: "drive_folder")
            folders = [:]
            state = [:]
            root = try await folderId()
        }
        // una cartella in memoria che non esiste più su Drive si ricrea
        for top in [backupTop, pdfTop] {
            guard let id = folders[top], !id.isEmpty else { continue }
            do { _ = try await Drive.parent(id) } catch where error.isDriveNotFound { folders = [:] }
        }

        var byId: [String: Folder] = [:]
        for f in store.loadFolders() { byId[f.id] = f }

        var used = Set<String>()
        progress?("Preparo le cartelle su Drive…")
        var done = 0
        for (i, n) in notes.enumerated() {
            try Task.checkCancellation()
            let s = (state[n.id] ?? "").components(separatedBy: "|")
            var fileId: String? = s.count > 0 && !s[0].isEmpty ? s[0] : nil
            let upMod: Int64 = s.count > 1 ? Int64(s[1]) ?? -1 : -1
            var pdfId: String? = s.count > 2 && !s[2].isEmpty ? s[2] : nil
            var bPar = s.count > 3 ? s[3] : "", pPar = s.count > 4 ? s[4] : ""
            let sub = subPath(n, byId)
            let bWant = try await ensureFolder(root: root, top: backupTop, sub: sub, used: &used)
            let pWant = try await ensureFolder(root: root, top: pdfTop, sub: sub, used: &used)
            if let f = fileId, bWant != bPar {
                if let p = try await relocate(f, from: bPar, to: bWant) { bPar = p } else { bPar = ""; fileId = nil }
            }
            if let f = pdfId, pWant != pPar {
                if let p = try await relocate(f, from: pPar, to: pWant) { pPar = p } else { pPar = ""; pdfId = nil }
            }
            if upMod != n.modified || fileId == nil || pdfId == nil {
                progress?("Carico «\(n.title)» (\(i + 1)/\(notes.count))")
                let name = safe(n.title)
                // backup completo per il ripristino, in «Tratto/Backup/…»
                let zip = try Backup.makeNoteFile(n, store: store)
                defer { try? FileManager.default.removeItem(at: zip.deletingLastPathComponent()) }
                fileId = try await uploadOrCreate(folder: bWant, id: fileId, name: name + ".tratto", mime: "application/zip",
                                                  props: ["noteId": n.id, "modified": String(n.modified), "kind": "note"], file: zip)
                // PDF leggibile, in «Tratto/PDF/…» (si disegna sul thread principale, come nella libreria)
                if let export = await MainActor.run(body: { LibraryHooks.exportPDF }),
                   let pf = try await export([n]).first {
                    defer { try? FileManager.default.removeItem(at: pf) }
                    pdfId = try await uploadOrCreate(folder: pWant, id: pdfId, name: name + ".pdf", mime: "application/pdf",
                                                     props: ["noteId": n.id, "kind": "pdf"], file: pf)
                }
                done += 1
            }
            var st = state
            st[n.id] = [fileId ?? "", String(n.modified), pdfId ?? "", bWant, pWant].joined(separator: "|")
            state = st
        }
        await cleanFolders(used)
        return done
    }

    /// Aggiorna il file esistente; se nel frattempo è stato eliminato da Drive ne crea uno nuovo.
    private static func uploadOrCreate(folder: String, id: String?, name: String, mime: String,
                                       props: [String: String], file: URL) async throws -> String {
        if let id {
            do { return try await Drive.upload(parent: folder, existingId: id, name: name, mime: mime, appProps: props, content: file) }
            catch where error.isDriveNotFound {}
        }
        return try await Drive.upload(parent: folder, existingId: nil, name: name, mime: mime, appProps: props, content: file)
    }

    /// Nome di file e cartelle su Drive, come safe() di Android (così i percorsi coincidono).
    static func safe(_ s: String) -> String {
        let r = s.replacingOccurrences(of: "[\\\\/:*?\"<>|\\n\\r]", with: "_", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        return r.isEmpty ? "Nota" : r
    }

    // MARK: - Ripristino

    struct RemoteBackup: Identifiable, Hashable {
        var fileId = "", name = "", noteId = ""
        var size: Int64 = 0
        var existsLocally = false
        var id: String { fileId }
    }

    /// I backup delle note presenti nella cartella «Tratto» (anche quelli fatti da Android).
    static func listBackups() async throws -> [RemoteBackup] {
        _ = try await DriveAuth.shared.token()
        let local = Set(Store.shared.listNotes().map { $0.id })
        var out: [RemoteBackup] = []
        var seen = Set<String>()
        for f in try await Drive.listByKind("note") {
            guard f.props["kind"] == "note", seen.insert(f.id).inserted else { continue }
            var b = RemoteBackup()
            b.fileId = f.id
            b.name = f.name.hasSuffix(".tratto") ? String(f.name.dropLast(7)) : f.name
            b.noteId = f.props["noteId"] ?? ""
            b.size = f.size
            b.existsLocally = local.contains(b.noteId)
            out.append(b)
        }
        return out.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Scarica e importa i backup scelti. Le note già presenti vengono importate come copie.
    static func restore(_ chosen: [RemoteBackup], progress: ((String) -> Void)? = nil) async throws -> Int {
        let store = Store.shared
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("drive-down", isDirectory: true)
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        var n = 0
        for b in chosen {
            try Task.checkCancellation()
            progress?("Ripristino «\(b.name)»")
            let f = tmp.appendingPathComponent(b.fileId + ".tratto")
            defer { try? FileManager.default.removeItem(at: f) }
            try await Drive.download(b.fileId, to: f)
            n += try Backup.importAll(from: f, store: store)
            if !b.existsLocally, let rn = store.loadMeta(store.dir(of: b.noteId)) {
                // la nota ripristinata ha lo stesso id: è già allineata con il file su Drive
                var st = state
                st[rn.id] = "\(b.fileId)|\(rn.modified)|"
                state = st
            }
        }
        return n
    }
}

/// Un backup alla volta (il LOCK di Android), senza bloccare i thread.
private actor DriveLock {
    private var busy = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func acquire() async {
        if !busy { busy = true; return }
        await withCheckedContinuation { waiting.append($0) }
    }

    func release() {
        if waiting.isEmpty { busy = false } else { waiting.removeFirst().resume() }
    }
}

// MARK: - Pianificazione

/// Backup automatico. Android usa JobScheduler (un lavoro 20 s dopo aver chiuso una nota modificata, con nuovi
/// tentativi, e un controllo ogni 24 ore con rete). iOS non lascia lavorare le app chiuse senza BGTaskScheduler
/// (che richiede voci nell'Info.plist): qui il backup gira mentre l'app è aperta, finisce in background con
/// beginBackgroundTask e il controllo giornaliero si fa all'apertura dell'app e ogni ora mentre è aperta.
@MainActor
final class DriveScheduler: ObservableObject {
    static let shared = DriveScheduler()

    /// Cambia quando cambia lo stato (collegamento, ultimo backup, errore): la UI si aggiorna.
    @Published private(set) var rev = 0
    /// Backup in corso (automatico o a mano).
    @Published private(set) var running = false

    private static let soonDelay: UInt64 = 20, retryBase: UInt64 = 60, maxRetries = 5
    private static let day: Double = 24 * 3600 * 1000

    private var soonTask: Task<Void, Never>?
    private var autoTask: Task<Void, Never>?
    private var bgTask: UIBackgroundTaskIdentifier = .invalid
    private var hourly: Timer?
    private let monitor = NWPathMonitor()
    private var path: NWPath?
    /// Backup in attesa della rete giusta (true = dopo una modifica).
    private var waitingNet: Bool?
    private var installed = false

    func install() {
        guard !installed else { return }
        installed = true
        monitor.pathUpdateHandler = { [weak self] p in
            Task { @MainActor in self?.pathChanged(p) }
        }
        monitor.start(queue: DispatchQueue(label: "tratto.drive.net"))
        let nc = NotificationCenter.default
        nc.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in DriveScheduler.shared.checkDaily() }
        }
        nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in DriveScheduler.shared.enteredBackground() }
        }
        hourly = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { _ in
            Task { @MainActor in DriveScheduler.shared.checkDaily() }
        }
    }

    func changed() { rev += 1 }

    var online: Bool { path.map { $0.status == .satisfied } ?? true }

    /// La rete va bene per il backup automatico (con «Solo con Wi‑Fi» niente dati mobili).
    private var networkOK: Bool {
        guard let p = path else { return true }
        return p.status == .satisfied && (!DriveBackup.wifiOnly || !p.isExpensive)
    }

    private func pathChanged(_ p: NWPath) {
        path = p
        if let soon = waitingNet, networkOK {
            waitingNet = nil
            start(soon: soon, attempt: 0)
        }
    }

    /// Dopo aver chiuso una nota (soon) o cambiato le opzioni: pianifica il backup.
    func reschedule(soon: Bool) {
        guard DriveBackup.connected, DriveBackup.auto, DriveConfig.isConfigured else { cancel(); return }
        if soon && DriveBackup.mode == DriveBackup.modeOnChange {
            soonTask?.cancel()
            soonTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: Self.soonDelay * 1_000_000_000)
                guard !Task.isCancelled else { return }
                self?.fireSoon()
            }
        }
    }

    /// La libreria ha chiuso l'editor: se qualcosa è cambiato, backup tra 20 secondi.
    func noteClosed() {
        guard DriveBackup.connected, DriveBackup.mode == DriveBackup.modeOnChange else { return }
        Task.detached(priority: .utility) {
            let changed = DriveBackup.hasChanges()
            await MainActor.run { if changed { DriveScheduler.shared.reschedule(soon: true) } }
        }
    }

    func cancel() {
        soonTask?.cancel(); soonTask = nil
        autoTask?.cancel(); autoTask = nil
        waitingNet = nil
    }

    private func fireSoon() {
        soonTask = nil
        start(soon: true, attempt: 0)
    }

    /// Il controllo giornaliero di sicurezza (anche in modalità «Dopo ogni modifica», come su Android).
    func checkDaily() {
        guard DriveBackup.connected, DriveBackup.auto, DriveConfig.isConfigured, autoTask == nil, !running else { return }
        let now = Date().timeIntervalSince1970 * 1000
        let last = max(Double(DriveBackup.lastRun), UserDefaults.standard.double(forKey: "drive_try"))
        if now - last >= Self.day { start(soon: false, attempt: 0) }
    }

    /// L'app va in background: il backup in attesa parte subito, per finire prima che iOS la sospenda.
    private func enteredBackground() {
        if soonTask != nil {
            soonTask?.cancel()
            fireSoon()
        }
    }

    private func start(soon: Bool, attempt: Int) {
        guard DriveBackup.connected, DriveBackup.auto, autoTask == nil else { return }
        guard networkOK else { waitingNet = (waitingNet ?? false) || soon; return }
        beginBackground()
        autoTask = Task { [weak self] in
            var retry = false
            do {
                _ = try await DriveBackup.run()
            } catch {
                // senza permesso non si riprova: l'errore resta nelle impostazioni
                retry = !(error is CancellationError) && !Self.isConsent(error)
            }
            guard let self else { return }
            self.autoTask = nil
            self.endBackground()
            if retry && soon && attempt < Self.maxRetries {
                let wait = Self.retryBase << UInt64(attempt)
                self.soonTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: wait * 1_000_000_000)
                    guard !Task.isCancelled, let self else { return }
                    self.soonTask = nil
                    self.start(soon: true, attempt: attempt + 1)
                }
            }
        }
    }

    private static func isConsent(_ e: Error) -> Bool {
        guard let d = e as? DriveError else { return false }
        switch d {
        case .needsConsent, .notConfigured: return true
        default: return false
        }
    }

    private func beginBackground() {
        guard bgTask == .invalid else { return }
        bgTask = UIApplication.shared.beginBackgroundTask(withName: "Backup su Drive") { [weak self] in
            Task { @MainActor in
                self?.autoTask?.cancel()
                self?.endBackground()
            }
        }
    }

    private func endBackground() {
        guard bgTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(bgTask)
        bgTask = .invalid
    }

    /// Backup o ripristino a mano: segnala che è in corso (e lo lascia finire se l'app va in background).
    func manual<T>(_ work: () async throws -> T) async throws -> T {
        running = true
        beginBackground()
        defer { running = false; if autoTask == nil { endBackground() } }
        return try await work()
    }
}
