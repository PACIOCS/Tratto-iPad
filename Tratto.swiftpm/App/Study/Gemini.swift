import Foundation
import Security

// Client minimo dell'API Gemini (REST v1beta, chiave API personale di Google AI Studio): porting di Gemini.java,
// con la stessa scelta automatica del modello (ultima generazione, Pro/Flash/Flash-Lite in base all'impegno) e lo
// stesso ripiego quando un modello non è nel piano della chiave. La chiave sta nel Portachiavi (Secrets).

/// Segreti (la chiave API di Gemini) nel Portachiavi: non escono dal dispositivo e non finiscono nei backup
/// (come la chiave dell'Android Keystore di Secrets.java: dopo un ripristino va reinserita).
enum Secrets {
    private static let service = "dev.paciocs.tratto.secrets"

    private static func query(_ name: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: name]
    }

    static func put(_ name: String, _ value: String) {
        SecItemDelete(query(name) as CFDictionary)
        guard !value.isEmpty else { return }
        var q = query(name)
        q[kSecValueData as String] = Data(value.utf8)
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let st = SecItemAdd(q as CFDictionary, nil)
        if st != errSecSuccess { print("Tratto: segreto non salvato", st) }
    }

    /// Il segreto in chiaro, oppure "" se manca.
    static func get(_ name: String) -> String {
        var q = query(name)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return "" }
        return String(decoding: d, as: UTF8.self)
    }
}

/// Errore HTTP con il codice e il corpo della risposta (Net.HttpError).
struct HTTPError: LocalizedError {
    let code: Int
    let body: String

    var message: String {
        var msg: String?
        if let d = body.data(using: .utf8), let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
           let e = o["error"] as? [String: Any], let m = e["message"] as? String, !m.isEmpty { msg = m }
        return "HTTP \(code)" + (msg.map { ": " + $0 } ?? "")
    }
    var errorDescription: String? { message }
}

/// Errore con un messaggio già pronto da mostrare.
struct StudyError: LocalizedError {
    let message: String
    init(_ m: String) { message = m }
    var errorDescription: String? { message }
}

enum Gemini {
    static let base = "https://generativelanguage.googleapis.com/v1beta/"
    static let keyURL = URL(string: "https://aistudio.google.com/apikey")!

    // MARK: - Preferenze

    private static var d: UserDefaults { .standard }

    static var apiKey: String { Secrets.get("gemini_key") }
    static func setApiKey(_ k: String) { Secrets.put("gemini_key", k.trimmingCharacters(in: .whitespacesAndNewlines)) }
    static var configured: Bool { !apiKey.isEmpty }

    /// Nome completo del modello ("models/…"), "" = automatico.
    static var model: String {
        get {
            // si parte in automatico (come dalla 0.9.3 su Android)
            if !d.bool(forKey: "gemini_auto_v2") { d.set(true, forKey: "gemini_auto_v2"); d.removeObject(forKey: "gemini_model") }
            return d.string(forKey: "gemini_model") ?? ""
        }
        set { d.set(newValue, forKey: "gemini_model") }
    }

    /// L'utente ha già letto l'avviso su cosa viene inviato a Google.
    static var privacyAccepted: Bool {
        get { d.bool(forKey: "gemini_privacy") }
        set { d.set(newValue, forKey: "gemini_privacy") }
    }

    /// Modalità automatica: l'app sceglie modello e ragionamento a ogni richiesta.
    static var auto: Bool { let m = model; return m.isEmpty || m == "auto" }

    static var modelLabel: String {
        auto ? "Automatico: l'ultimo Gemini, Flash o Pro in base alla richiesta" : model.replacingOccurrences(of: "models/", with: "")
    }

    // MARK: - Modelli

    struct ModelInfo: Hashable {
        let name: String, label: String
    }

    /// Modelli di testo che la chiave può usare (con generateContent), già ordinati: i consigliati prima.
    static func listModels(key: String) async throws -> [ModelInfo] {
        var out: [ModelInfo] = []
        var token = ""
        repeat {
            var url = base + "models?pageSize=200"
            if !token.isEmpty { url += "&pageToken=" + (token.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? token) }
            let r = try await json(url, method: "GET", key: key, body: nil)
            for m in r["models"] as? [[String: Any]] ?? [] {
                let name = m["name"] as? String ?? ""
                let methods = m["supportedGenerationMethods"] as? [String] ?? []
                guard methods.contains("generateContent") else { continue }
                let low = name.lowercased()
                guard low.contains("gemini") else { continue }
                if ["embed", "image", "tts", "audio", "live", "robotics", "computer-use"].contains(where: { low.contains($0) }) { continue }
                out.append(ModelInfo(name: name, label: m["displayName"] as? String ?? name.replacingOccurrences(of: "models/", with: "")))
            }
            token = r["nextPageToken"] as? String ?? ""
        } while !token.isEmpty
        // ordinamento stabile come List.sort di Java
        return out.enumerated().sorted { a, b in
            let sa = score(a.element.name), sb = score(b.element.name)
            return sa != sb ? sa > sb : a.offset < b.offset
        }.map { $0.element }
    }

    /// Prima i "flash" stabili (veloci e nel piano gratuito), poi i più recenti; "pro" e anteprime in fondo.
    private static func score(_ name: String) -> Double {
        let n = name.lowercased()
        var s = version(n) * 10
        if n.contains("flash") { s += 100 }
        if n.contains("lite") { s -= 15 }
        if n.contains("pro") { s -= 40 }
        if n.contains("preview") || n.contains("exp") { s -= 25 }
        if n.contains("latest") { s -= 5 }
        if n.contains("gemma") || n.contains("thinking") || n.contains("learnlm") { s -= 60 }
        return s
    }

    /// Numero di versione dal nome ("gemini-2.5-flash" → 2.5), 0 se manca.
    static func version(_ name: String) -> Double {
        let n = name.lowercased()
        guard let r = n.range(of: "gemini-(\\d+(?:\\.\\d+)?)", options: .regularExpression) else { return 0 }
        return Double(n[r].dropFirst("gemini-".count)) ?? 0
    }

    private static func kind(_ name: String) -> String {
        let n = name.lowercased()
        if n.contains("flash-lite") || n.contains("flash_lite") { return "lite" }
        if n.contains("flash") { return "flash" }
        if n.contains("pro") { return "pro" }
        return ""
    }

    /// Il modello non è incluso nel piano della chiave (quota zero), oppure non esiste più.
    static func unavailable(_ e: HTTPError) -> Bool {
        let b = e.body.lowercased()
        if e.code == 404 { return true }
        if e.code == 429 && (b.contains("limit: 0") || b.contains("\"limit\": 0") || b.contains("quota_value\": \"0")) { return true }
        return e.code == 400 && (b.contains("not supported") || b.contains("not found") || b.contains("is not available"))
    }

    /// Vale la pena riprovare la stessa richiesta con un altro modello.
    private static func tryAnother(_ e: HTTPError) -> Bool {
        unavailable(e) || e.code == 429 || e.code == 503 || e.code == 500
    }

    private static let lock = NSLock()
    private static var cachedModels: [ModelInfo]?
    private static var cachedFor = ""
    /// Modelli che con questa chiave non sono disponibili (quota zero): saltati per un giorno.
    private static var bad = Set<String>()
    private static var badSince = Date.distantPast

    private static func markBad(_ m: String) { locked { _ = bad.insert(m) } }

    /// Sezione critica sincrona (utilizzabile anche dalle funzioni async).
    private static func locked<T>(_ f: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return f() }

    private static func models(_ key: String) async throws -> [ModelInfo] {
        let cached = locked { cachedFor == key ? cachedModels : nil }
        let ms: [ModelInfo]
        if let cached { ms = cached } else { ms = try await listModels(key: key) }
        locked {
            cachedModels = ms; cachedFor = key
            if Date().timeIntervalSince(badSince) > 24 * 3600 { bad.removeAll(); badSince = Date() }
        }
        return ms
    }

    /// Il migliore di quel tipo nell'ultima generazione disponibile (versione più alta; stabile prima di anteprima).
    private static func best(_ ms: [ModelInfo], _ kind: String, _ minVersion: Double) -> String? {
        let bad = locked { self.bad }
        var pick: String?
        var pv = -1.0
        var pPreview = true
        for m in ms {
            guard self.kind(m.name) == kind, !bad.contains(m.name) else { continue }
            let n = m.name.lowercased()
            if n.contains("gemma") || n.contains("thinking") || n.contains("learnlm") || n.contains("tts") { continue }
            let v = version(m.name)
            if v < minVersion { continue }
            let preview = n.contains("preview") || n.contains("exp")
            let better = pick == nil || v > pv || (v == pv && pPreview && !preview)
                || (v == pv && preview == pPreview && n.count < pick!.count)
            if better { pick = m.name; pv = v; pPreview = preview }
        }
        return pick
    }

    /// Modelli da provare, in ordine. In automatico: solo l'ultima generazione, il "pro" per le richieste
    /// impegnative, il "flash" per le normali e il "flash-lite" per le semplici, poi gli altri della stessa generazione.
    private static func candidates(_ key: String, _ effort: Effort) async throws -> [String] {
        var out: [String] = []
        let ms: [ModelInfo]
        do { ms = try await models(key) } catch {
            if !auto { return [model] }
            throw error
        }
        if !auto { out.append(model) }
        var newest = 0.0
        for m in ms where !kind(m.name).isEmpty { newest = max(newest, version(m.name)) }
        // l'ultima generazione: la versione più alta e le sue sottoversioni (es. 3 e 3.1)
        let minV = newest.rounded(.down)
        let order = effort == .high ? ["pro", "flash", "lite"] : effort == .low ? ["lite", "flash", "pro"] : ["flash", "pro", "lite"]
        for k in order { if let b = best(ms, k, minV), !out.contains(b) { out.append(b) } }
        if out.isEmpty {
            // nessun modello dell'ultima generazione disponibile: il più recente che c'è
            for k in order { if let b = best(ms, k, 0), !out.contains(b) { out.append(b) } }
        }
        if out.isEmpty { throw StudyError("Nessun modello Gemini disponibile per questa chiave") }
        return out
    }

    /// Nome leggibile del modello che si userebbe ora (per le impostazioni).
    static var describeAuto: String {
        let ms = locked { cachedModels }
        guard let ms else { return "Automatico: sceglie l'ultimo Gemini adatto alla richiesta" }
        var newest = 0.0
        for m in ms where !kind(m.name).isEmpty { newest = max(newest, version(m.name)) }
        let v = newest == newest.rounded(.down) ? String(Int(newest)) : String(newest)
        return "Automatico: Gemini \(v) Flash o Pro in base alla richiesta"
    }

    // MARK: - Richieste

    /// Impegno richiesto: deciso dall'app in base alla complessità della richiesta.
    enum Effort: Int { case low = 0, medium = 1, high = 2 }

    /// Un turno della conversazione: ruolo "user" o "model" e le sue parti (testo, immagini).
    final class Turn {
        let role: String
        var parts: [[String: Any]] = []
        init(_ role: String) { self.role = role }

        @discardableResult func text(_ t: String) -> Turn { parts.append(["text": t]); return self }
        @discardableResult func inline(_ mime: String, _ base64: String) -> Turn {
            parts.append(["inline_data": ["mime_type": mime, "data": base64]]); return self
        }
        var json: [String: Any] { ["role": role, "parts": parts] }
    }

    final class Request {
        var system: String?
        var turns: [Turn] = []
        /// Se non nil la risposta è JSON conforme a questo schema (sottoinsieme OpenAPI).
        var schema: [String: Any]?
        var temperature: Double = -1
        /// Impegno: sceglie il modello in automatico e quanto ragionare.
        var effort: Effort = .medium

        /// Corpo per quel modello. Dalla generazione 3 si regola il ragionamento ("thinkingLevel") e si lascia la
        /// temperatura predefinita: abbassarla peggiora le risposte di questi modelli.
        func body(_ model: String, thinking: Bool) -> [String: Any] {
            var b: [String: Any] = [:]
            if let system { b["systemInstruction"] = ["parts": [["text": system]]] }
            b["contents"] = turns.map { $0.json }
            var gc: [String: Any] = [:]
            if let schema {
                gc["responseMimeType"] = "application/json"
                gc["responseSchema"] = schema
            }
            let v = Gemini.version(model)
            let g3 = v >= 3
            if temperature >= 0 && !g3 { gc["temperature"] = temperature }
            if thinking && g3 { gc["thinkingConfig"] = ["thinkingLevel": effort == .low ? "low" : "high"] }
            else if thinking && v >= 2.5 && effort == .high { gc["thinkingConfig"] = ["thinkingBudget": -1] }
            if !gc.isEmpty { b["generationConfig"] = gc }
            return b
        }
    }

    /// Testo della risposta (le parti di "ragionamento" vengono saltate).
    private static func textOf(_ r: [String: Any]) throws -> String {
        guard let cands = r["candidates"] as? [[String: Any]], let cand = cands.first else {
            if let fb = r["promptFeedback"] as? [String: Any], fb["blockReason"] != nil {
                throw StudyError("Richiesta bloccata dai filtri di sicurezza di Gemini")
            }
            return ""
        }
        var s = ""
        let parts = (cand["content"] as? [String: Any])?["parts"] as? [[String: Any]] ?? []
        for p in parts where (p["thought"] as? Bool) != true { s += p["text"] as? String ?? "" }
        return s
    }

    private static func missingKey() -> StudyError { StudyError("Manca la chiave API di Gemini (Assistente di studio › Impostazioni)") }

    private static func isThinkingError(_ e: HTTPError) -> Bool { e.code == 400 && e.body.lowercased().contains("thinking") }

    /// Risposta completa. Se il modello non è disponibile col piano della chiave ne prova un altro.
    static func generate(_ req: Request) async throws -> String {
        let key = apiKey
        if key.isEmpty { throw missingKey() }
        var first: HTTPError?
        for m in try await candidates(key, req.effort) {
            var thinking = true
            for _ in 0..<2 {
                do {
                    let r = try await json(base + m + ":generateContent", method: "POST", key: key, body: req.body(m, thinking: thinking))
                    adopt(m, first)
                    return try textOf(r)
                } catch let e as HTTPError {
                    // un modello che non accetta la regolazione del ragionamento: si riprova senza
                    if thinking && isThinkingError(e) { thinking = false; continue }
                    if !tryAnother(e) { throw e }
                    if unavailable(e) { markBad(m) }
                    if first == nil { first = e }
                    break
                }
            }
        }
        throw first ?? StudyError("Gemini non ha risposto")
    }

    /// Un modello di riserva ha funzionato: se quello scelto non è proprio disponibile, si passa a questo.
    private static func adopt(_ m: String, _ firstError: HTTPError?) {
        if auto || m == model { return }
        if model.isEmpty || (firstError.map(unavailable) ?? false) { model = m }
    }

    /// Risposta JSON (con schema) già interpretata.
    static func generateJSON(_ req: Request) async throws -> [String: Any] {
        var s = try await generate(req).trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("```") {
            s = s.replacingOccurrences(of: "^```(?:json)?\\s*", with: "", options: .regularExpression)
                .replacingOccurrences(of: "```\\s*$", with: "", options: .regularExpression)
        }
        guard let d = s.data(using: .utf8), let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else {
            throw StudyError("Gemini ha risposto in un formato inatteso, riprova")
        }
        return o
    }

    /// Risposta in streaming: onText riceve il testo accumulato man mano (da un thread qualsiasi).
    /// Se il Task viene annullato la connessione si chiude e si restituisce il testo ricevuto fin lì.
    static func stream(_ req: Request, onText: @escaping (String) -> Void) async throws -> String {
        let key = apiKey
        if key.isEmpty { throw missingKey() }
        var queue = try await candidates(key, req.effort)
        var noThinking = Set<String>()
        var first: HTTPError?
        var bytes: URLSession.AsyncBytes?
        while !queue.isEmpty {
            let m = queue.removeFirst()
            var r = request(base + m + ":streamGenerateContent?alt=sse", method: "POST", key: key)
            r.httpBody = try JSONSerialization.data(withJSONObject: req.body(m, thinking: !noThinking.contains(m)))
            let (b, resp) = try await URLSession.shared.bytes(for: r)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if (200..<300).contains(code) { bytes = b; adopt(m, first); break }
            var body = ""
            for try await line in b.lines { body += line + "\n" }
            let e = HTTPError(code: code, body: body)
            if isThinkingError(e) && noThinking.insert(m).inserted { queue.insert(m, at: 0); continue }
            if !tryAnother(e) { throw e }
            if unavailable(e) { markBad(m) }
            if first == nil { first = e }
        }
        guard let bytes else { throw first ?? StudyError("Gemini non ha risposto") }
        var all = ""
        do {
            for try await line in bytes.lines {
                if Task.isCancelled { break }
                guard line.hasPrefix("data:") else { continue }
                let js = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                guard !js.isEmpty, let d = js.data(using: .utf8),
                      let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { continue }
                let t = try textOf(o)
                if !t.isEmpty { all += t; onText(all) }
            }
        } catch {
            if !Task.isCancelled { throw error }
        }
        return all
    }

    // MARK: - Rete

    private static func request(_ url: String, method: String, key: String) -> URLRequest {
        var r = URLRequest(url: URL(string: url)!, timeoutInterval: 180)
        r.httpMethod = method
        r.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        r.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        return r
    }

    private static func json(_ url: String, method: String, key: String, body: [String: Any]?) async throws -> [String: Any] {
        var r = request(url, method: method, key: key)
        if let body { r.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let (data, resp) = try await URLSession.shared.data(for: r)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw HTTPError(code: code, body: String(decoding: data, as: UTF8.self)) }
        if data.isEmpty { return [:] }
        guard let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw StudyError("Risposta non valida dal server")
        }
        return o
    }

    /// Messaggio comprensibile per un errore (Net.explain).
    static func explain(_ e: Error) -> String {
        if let u = e as? URLError {
            switch u.code {
            case .notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .networkConnectionLost, .dnsLookupFailed:
                return "Nessuna connessione a internet"
            case .timedOut: return "Il server non ha risposto in tempo"
            case .cancelled: return "Interrotto"
            default: return u.localizedDescription
            }
        }
        if let h = e as? HTTPError {
            if h.code == 429 && unavailable(h) {
                return "Nessun modello Gemini disponibile col piano gratuito di questa chiave: nelle impostazioni dell'assistente › Modello scegline uno «Flash»"
            }
            if h.code == 429 {
                let b = h.body.lowercased()
                if b.contains("perday") || b.contains("per_day") || b.contains("per day") {
                    return "Hai finito le richieste gratuite di oggi per Gemini: si azzerano domani"
                }
                return "Troppe richieste in poco tempo (il piano gratuito di Gemini ha un limite al minuto): riprova tra un minuto"
            }
            if h.code == 400 && h.message.contains("API key") { return "Chiave API non valida" }
            if h.code == 403 { return "Accesso negato: " + h.message }
            return h.message
        }
        if let s = e as? StudyError { return s.message }
        let m = e.localizedDescription
        return m.isEmpty ? String(describing: type(of: e)) : m
    }

    // MARK: - Schemi JSON

    static func str() -> [String: Any] { ["type": "STRING"] }
    static func integer() -> [String: Any] { ["type": "INTEGER"] }
    static func list(_ items: [String: Any]) -> [String: Any] { ["type": "ARRAY", "items": items] }
    static func object(_ props: [String: Any], _ required: String...) -> [String: Any] {
        ["type": "OBJECT", "properties": props, "required": required]
    }
}
