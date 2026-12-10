import Foundation

/// Errori di Google Drive, con i messaggi in italiano di Net.explain e CloudUi.describe di Android.
enum DriveError: Error {
    /// Il permesso per Drive va ridato aprendo le impostazioni (NeedsConsent di Android).
    case needsConsent
    /// Manca il client ID in DriveConfig.
    case notConfigured
    /// L'utente ha chiuso la pagina di accesso.
    case cancelled
    /// L'utente non ha concesso l'accesso a Drive.
    case denied
    /// Risposta HTTP non riuscita di Drive.
    case http(Int, String)
    /// Errore OAuth di Google (codice e descrizione).
    case oauth(String, String?)
    case badResponse

    var httpCode: Int? { if case .http(let c, _) = self { return c }; return nil }
}

extension Error {
    /// La risorsa non c'è più su Drive (HTTP 404).
    var isDriveNotFound: Bool { (self as? DriveError)?.httpCode == 404 }
}

enum DriveNet {
    static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 180
        c.timeoutIntervalForResource = 3600
        c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()

    /// Codifica per URL e moduli (come URLEncoder di Java, ma con %20 per lo spazio).
    static func enc(_ s: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }

    /// Spiega un errore in italiano (Net.explain di Android, parte di Drive).
    static func explain(_ e: Error) -> String {
        if let u = e as? URLError {
            switch u.code {
            case .notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .networkConnectionLost,
                 .dataNotAllowed, .internationalRoamingOff, .dnsLookupFailed:
                return "Nessuna connessione a internet"
            case .timedOut: return "Il server non ha risposto in tempo"
            default: return u.localizedDescription
            }
        }
        if let d = e as? DriveError {
            switch d {
            case .needsConsent: return "Serve di nuovo il permesso per Google Drive: aprilo da Impostazioni › Google Drive"
            case .notConfigured: return "Google Drive non è ancora configurato in questa versione"
            case .cancelled: return "Collegamento a Drive annullato"
            case .denied: return "Google non ha concesso l'accesso a Drive"
            case .badResponse: return "Risposta non valida da Drive"
            case .oauth(let code, let desc):
                // client OAuth mancante o di un altro tipo/bundle (come il codice 10 DEVELOPER_ERROR di Android)
                if code == "invalid_client" || code == "unauthorized_client" || code == "redirect_uri_mismatch" {
                    return "l'app non è ancora registrata nel progetto Google Cloud (client OAuth iOS con il bundle id dev.paciocs.tratto)"
                }
                return desc.map { "\(code): \($0)" } ?? code
            case .http(let code, let body):
                let msg = message(body)
                if code == 403 { return "Accesso negato: HTTP 403" + (msg.isEmpty ? "" : ": " + msg) }
                return "HTTP \(code)" + (msg.isEmpty ? "" : ": " + msg)
            }
        }
        let m = (e as NSError).localizedDescription
        return m.isEmpty ? String(describing: type(of: e)) : m
    }

    private static func message(_ body: String) -> String {
        guard let o = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any],
              let err = o["error"] as? [String: Any], let m = err["message"] as? String else { return "" }
        return m
    }
}

/// Google Drive (REST v3) con il solo permesso drive.file: Tratto vede e modifica soltanto i file che ha creato lui
/// (la cartella «Tratto» e i backup dentro), non il resto del Drive. Porting di Drive.java.
enum Drive {
    static let folderName = "Tratto"
    private static let api = "https://www.googleapis.com/drive/v3/"
    private static let uploadAPI = "https://www.googleapis.com/upload/drive/v3/"
    private static let folderMime = "application/vnd.google-apps.folder"

    // MARK: - Richieste

    /// Richiesta autenticata; con un 401 rinnova il token una volta e riprova.
    @discardableResult
    private static func call(_ url: String, _ method: String = "GET", json: [String: Any]? = nil,
                             build: ((inout URLRequest) throws -> Void)? = nil,
                             send: ((URLRequest) async throws -> (Data, URLResponse))? = nil) async throws -> Data {
        for attempt in 0..<2 {
            let token = try await DriveAuth.shared.token()
            var req = URLRequest(url: URL(string: url)!)
            req.httpMethod = method
            req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
            if let json {
                req.setValue("application/json; charset=UTF-8", forHTTPHeaderField: "Content-Type")
                req.httpBody = try JSONSerialization.data(withJSONObject: json)
            }
            try build?(&req)
            let (data, resp) = try await (send ?? { try await DriveNet.session.data(for: $0) })(req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if (200..<300).contains(code) { return data }
            if code == 401 && attempt == 0 { await DriveAuth.shared.invalidate(); continue }
            throw DriveError.http(code, String(data: data, encoding: .utf8) ?? "")
        }
        throw DriveError.badResponse
    }

    private static func object(_ data: Data) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    static func email() async throws -> String {
        let r = object(try await call(api + "about?fields=" + DriveNet.enc("user(emailAddress)")))
        return (r["user"] as? [String: Any])?["emailAddress"] as? String ?? ""
    }

    // MARK: - Cartelle

    private static func q(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
    }

    /// Cartella con quel nome dentro parent ("root" = il Drive), creata se manca.
    static func folder(_ name: String, parent: String) async throws -> String {
        let query = "name='\(q(name))' and mimeType='\(folderMime)' and trashed=false and '\(q(parent))' in parents"
        let r = object(try await call(api + "files?spaces=drive&fields=" + DriveNet.enc("files(id)") + "&q=" + DriveNet.enc(query)))
        if let fs = r["files"] as? [[String: Any]], let id = fs.first?["id"] as? String { return id }
        let meta: [String: Any] = ["name": name, "mimeType": folderMime, "parents": [parent]]
        guard let id = object(try await call(api + "files?fields=id", "POST", json: meta))["id"] as? String else {
            throw DriveError.badResponse
        }
        return id
    }

    // MARK: - File

    struct RemoteFile {
        var id = "", name = ""
        var size: Int64 = 0
        var modifiedTime = ""
        var props: [String: String] = [:]
    }

    /// File (non cartelle) dentro la cartella, con le loro appProperties.
    static func list(_ folderId: String) async throws -> [RemoteFile] {
        try await query("'\(q(folderId))' in parents and trashed=false and mimeType!='\(folderMime)'")
    }

    /// Tutti i file creati da Tratto con quell'appProperty "kind", in qualsiasi cartella.
    static func listByKind(_ kind: String) async throws -> [RemoteFile] {
        try await query("appProperties has { key='kind' and value='\(q(kind))' } and trashed=false")
    }

    /// Cartella madre del file ("" se non si sa).
    static func parent(_ id: String) async throws -> String {
        let r = object(try await call(api + "files/" + DriveNet.enc(id) + "?fields=parents"))
        return (r["parents"] as? [String])?.first ?? ""
    }

    /// La cartella contiene qualcosa (file o sottocartelle non cestinati)?
    static func hasChildren(_ folderId: String) async throws -> Bool {
        let query = "'\(q(folderId))' in parents and trashed=false"
        let r = object(try await call(api + "files?spaces=drive&pageSize=1&fields=" + DriveNet.enc("files(id)") + "&q=" + DriveNet.enc(query)))
        return !((r["files"] as? [Any]) ?? []).isEmpty
    }

    private static func query(_ query: String) async throws -> [RemoteFile] {
        var out: [RemoteFile] = []
        var page = ""
        repeat {
            let url = api + "files?spaces=drive&pageSize=1000&fields="
                + DriveNet.enc("nextPageToken,files(id,name,size,modifiedTime,appProperties)") + "&q=" + DriveNet.enc(query)
                + (page.isEmpty ? "" : "&pageToken=" + DriveNet.enc(page))
            let r = object(try await call(url))
            for f in (r["files"] as? [[String: Any]]) ?? [] {
                var rf = RemoteFile()
                rf.id = f["id"] as? String ?? ""
                rf.name = f["name"] as? String ?? ""
                rf.size = Int64(f["size"] as? String ?? "") ?? 0
                rf.modifiedTime = f["modifiedTime"] as? String ?? ""
                if let p = f["appProperties"] as? [String: Any] {
                    for (k, v) in p { rf.props[k] = v as? String ?? "\(v)" }
                }
                out.append(rf)
            }
            page = r["nextPageToken"] as? String ?? ""
        } while !page.isEmpty
        return out
    }

    /// Carica un file nuovo (existingId nil) o ne sostituisce il contenuto. Restituisce l'id.
    /// Il corpo multipart si prepara in un file e si invia a flusso, senza caricare la nota in memoria.
    static func upload(parent: String, existingId: String?, name: String, mime: String,
                       appProps: [String: String]?, content: URL) async throws -> String {
        let boundary = "tratto" + UUID().uuidString.replacingOccurrences(of: "-", with: "")
        var meta: [String: Any] = ["name": name, "mimeType": mime]
        if let appProps { meta["appProperties"] = appProps }
        if existingId == nil { meta["parents"] = [parent] }
        let metaJSON = String(data: try JSONSerialization.data(withJSONObject: meta), encoding: .utf8) ?? "{}"
        let head = "--\(boundary)\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n\(metaJSON)"
            + "\r\n--\(boundary)\r\nContent-Type: \(mime)\r\n\r\n"
        let tail = "\r\n--\(boundary)--\r\n"

        let body = FileManager.default.temporaryDirectory.appendingPathComponent("drive-up-" + boundary)
        FileManager.default.createFile(atPath: body.path, contents: Data(head.utf8))
        defer { try? FileManager.default.removeItem(at: body) }
        let out = try FileHandle(forWritingTo: body)
        do {
            out.seekToEndOfFile()
            let input = try FileHandle(forReadingFrom: content)
            defer { try? input.close() }
            while true {
                let chunk = input.readData(ofLength: 1 << 16)
                if chunk.isEmpty { break }
                out.write(chunk)
            }
            out.write(Data(tail.utf8))
            try out.close()
        } catch {
            try? out.close()
            throw error
        }

        let url = existingId == nil ? uploadAPI + "files?uploadType=multipart&fields=id"
            : uploadAPI + "files/" + DriveNet.enc(existingId!) + "?uploadType=multipart&fields=id"
        let data = try await call(url, existingId == nil ? "POST" : "PATCH", build: { req in
            req.setValue("multipart/related; boundary=" + boundary, forHTTPHeaderField: "Content-Type")
        }, send: { req in try await DriveNet.session.upload(for: req, fromFile: body) })
        guard let id = object(data)["id"] as? String else { throw DriveError.badResponse }
        return id
    }

    static func download(_ id: String, to out: URL) async throws {
        let data = try await call(api + "files/" + DriveNet.enc(id) + "?alt=media", send: { req in
            let (tmp, resp) = try await DriveNet.session.download(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if (200..<300).contains(code) {
                try? FileManager.default.removeItem(at: out)
                try FileManager.default.moveItem(at: tmp, to: out)
                return (Data(), resp)
            }
            let body = (try? Data(contentsOf: tmp)) ?? Data()
            try? FileManager.default.removeItem(at: tmp)
            return (body, resp)
        })
        _ = data
    }

    /// Sposta un file da una cartella all'altra (senza ricaricarne il contenuto).
    static func move(_ id: String, to: String, from: String) async throws {
        try await call(api + "files/" + DriveNet.enc(id) + "?fields=id&addParents=" + DriveNet.enc(to)
                       + "&removeParents=" + DriveNet.enc(from), "PATCH", json: [:])
    }

    static func delete(_ id: String) async throws {
        try await call(api + "files/" + DriveNet.enc(id), "DELETE")
    }
}
