import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Richiesta per un motore dell'assistente: è la stessa di Gemini (istruzioni, turni, schema JSON, impegno),
/// più il materiale della nota in solo testo per i motori che non leggono le immagini.
typealias StudyRequest = Gemini.Request

/// Motore dell'assistente di studio: Gemini con la chiave (predefinito) oppure Apple Intelligence sul dispositivo.
protocol StudyEngine {
    /// "apple" o "gemini".
    var id: String { get }
    /// Il motore legge le immagini delle pagine (altrimenti si manda il testo riconosciuto dalla scrittura).
    var acceptsImages: Bool { get }
    /// Risposta in streaming: onText riceve il testo accumulato (da un thread qualsiasi). Con il Task annullato
    /// restituisce il testo ricevuto fin lì.
    func stream(_ req: StudyRequest, onText: @escaping (String) -> Void) async throws -> String
    /// Risposta JSON conforme a req.schema, già interpretata.
    func generateJSON(_ req: StudyRequest) async throws -> [String: Any]
}

/// Gemini (API REST con la chiave dell'utente): il motore di Android.
struct GeminiEngine: StudyEngine {
    var id: String { "gemini" }
    var acceptsImages: Bool { true }
    func stream(_ req: StudyRequest, onText: @escaping (String) -> Void) async throws -> String {
        try await Gemini.stream(req, onText: onText)
    }
    func generateJSON(_ req: StudyRequest) async throws -> [String: Any] { try await Gemini.generateJSON(req) }
}

/// Scelta del motore (chiave "study_engine": "" = predefinito, "apple", "gemini").
/// Predefinito: Apple Intelligence se il dispositivo la supporta, altrimenti Gemini.
enum StudyEngines {
    static let apple = "apple", gemini = "gemini"

    static var choice: String {
        get { UserDefaults.standard.string(forKey: "study_engine") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "study_engine") }
    }

    /// Apple Intelligence è pronta su questo dispositivo.
    static var appleAvailable: Bool { appleUnavailableReason == nil }

    /// Perché Apple Intelligence non si può usare (nil = disponibile), in italiano.
    static var appleUnavailableReason: String? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return nil
            case .unavailable(.deviceNotEligible):
                return "Questo dispositivo non supporta Apple Intelligence"
            case .unavailable(.appleIntelligenceNotEnabled):
                return "Apple Intelligence è disattivata: attivala in Impostazioni › Apple Intelligence e Siri"
            case .unavailable(.modelNotReady):
                return "Il modello di Apple Intelligence si sta ancora scaricando: riprova tra un po'"
            case .unavailable:
                return "Apple Intelligence non è disponibile in questo momento"
            }
        }
        return "Apple Intelligence richiede iPadOS o iOS 26 o successivo su un dispositivo compatibile"
        #else
        return "Apple Intelligence non è disponibile in questa versione dell'app"
        #endif
    }

    /// Motore effettivo: quello scelto; senza scelta Apple Intelligence (gratis, sul dispositivo) se c'è,
    /// altrimenti Gemini con la chiave.
    static var effectiveId: String {
        switch choice {
        case apple: return apple
        case gemini: return gemini
        default: return appleAvailable ? apple : gemini
        }
    }

    static var isApple: Bool { effectiveId == apple }

    /// Serve la chiave di Gemini prima di poter usare l'assistente.
    static var needsKey: Bool { effectiveId == gemini && !Gemini.configured }

    static var label: String {
        isApple ? "Apple Intelligence (sul dispositivo)" : "Gemini (chiave API)"
    }

    /// Il motore da usare ora; errore chiaro se Apple Intelligence è stata scelta ma non è disponibile.
    static func current() throws -> StudyEngine {
        if effectiveId == gemini { return GeminiEngine() }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), appleAvailable { return AppleEngine() }
        #endif
        throw StudyError((appleUnavailableReason ?? "Apple Intelligence non è disponibile")
            + ". Puoi usare Gemini: impostazioni dell'assistente › Motore.")
    }
}

#if canImport(FoundationModels)

/// Apple Intelligence (FoundationModels): gratis, senza rete, nulla esce dal dispositivo.
/// Il modello ha un contesto piccolo (circa 4096 token): il materiale della nota viene condensato a pezzi se è
/// lungo, e se il contesto viene superato si riprova con meno materiale e meno conversazione.
@available(iOS 26.0, *)
struct AppleEngine: StudyEngine {
    var id: String { StudyEngines.apple }
    var acceptsImages: Bool { false }

    /// Caratteri di materiale al massimo in una richiesta (circa 3,5 caratteri per token in italiano).
    static let materialBudget = 5200, structuredBudget = 4200, historyBudget = 2200, chunkSize = 4800

    private static let condensedCache = NSCache<NSString, NSString>()

    // MARK: - Chat

    func stream(_ req: StudyRequest, onText: @escaping (String) -> Void) async throws -> String {
        var budget = Self.materialBudget, history = Self.historyBudget
        for attempt in 0..<4 {
            let material = try await prepare(req.material, budget: budget, status: onText)
            let session = LanguageModelSession(instructions: instructions(req))
            let prompt = chatPrompt(req, material: material, historyBudget: history)
            var all = ""
            do {
                let stream = session.streamResponse(to: prompt, options: options(req))
                for try await snap in stream {
                    if Task.isCancelled { break }
                    all = snap.content
                    onText(all)
                }
                return all
            } catch {
                if Task.isCancelled { return all }
                if Self.kind(error) == .context && attempt < 3 {
                    budget /= 2; history /= 2
                    continue
                }
                throw Self.explain(error)
            }
        }
        throw StudyError("La richiesta è troppo lunga per Apple Intelligence: scegli meno pagine")
    }

    // MARK: - Risposte strutturate

    func generateJSON(_ req: StudyRequest) async throws -> [String: Any] {
        var budget = Self.structuredBudget
        for attempt in 0..<4 {
            let material = try await prepare(req.material, budget: budget, status: nil)
            let prompt = chatPrompt(req, material: material, historyBudget: 0)
            do {
                if let s = req.schema, let schema = try? GenerationSchema(root: Self.dynamic(s, "Risposta"), dependencies: []) {
                    do {
                        let session = LanguageModelSession(instructions: instructions(req))
                        let r = try await session.respond(to: prompt, schema: schema, includeSchemaInPrompt: true, options: options(req))
                        if let o = Self.parseJSON(r.content.jsonString) { return o }
                    } catch {
                        // schema non accettato o risposta non decodificabile: si riprova con il JSON nel testo
                        let k = Self.kind(error)
                        if k != .decoding && k != .unsupportedGuide { throw error }
                    }
                }
                let session = LanguageModelSession(instructions: instructions(req))
                let text = try await session.respond(to: prompt + "\n\nRispondi SOLO con un oggetto JSON valido, senza altro testo"
                    + (req.schema.map { ", con questa struttura (schema): " + Self.schemaText($0) } ?? "."), options: options(req)).content
                guard let o = Self.parseJSON(text) else { throw StudyError("Apple Intelligence ha risposto in un formato inatteso, riprova") }
                return o
            } catch {
                if Self.kind(error) == .context && attempt < 3 { budget /= 2; continue }
                if error is StudyError { throw error }
                throw Self.explain(error)
            }
        }
        throw StudyError("La richiesta è troppo lunga per Apple Intelligence: scegli meno pagine")
    }

    // MARK: - Prompt

    private func instructions(_ req: StudyRequest) -> String {
        (req.system ?? StudyTools.system) + "\n\nSei il modello di Apple Intelligence e lavori sul dispositivo: del materiale "
            + "ricevi solo il testo (riconosciuto automaticamente dalla scrittura a mano, può contenere errori di lettura), "
            + "non le immagini. Rispondi sempre in italiano, salvo richiesta diversa."
    }

    private func options(_ req: StudyRequest) -> GenerationOptions {
        GenerationOptions(temperature: req.temperature >= 0 ? req.temperature : nil)
    }

    /// Materiale, conversazione recente (accorciata) e ultima richiesta in un solo prompt.
    private func chatPrompt(_ req: StudyRequest, material: String, historyBudget: Int) -> String {
        var turns: [(role: String, text: String)] = req.turns.map { t in
            (t.role, t.parts.compactMap { $0["text"] as? String }.joined(separator: "\n"))
        }
        let last = turns.popLast()?.text ?? ""
        var hist: [String] = []
        var used = 0
        for t in turns.reversed() {
            let line = (t.role == "user" ? "Studente: " : "Assistente: ") + t.text
            let piece = line.count > 1200 ? String(line.prefix(1200)) + "…" : line
            if used + piece.count > historyBudget { break }
            hist.insert(piece, at: 0)
            used += piece.count
        }
        var p = ""
        if !material.isEmpty { p += material + "\n\n" }
        if !hist.isEmpty { p += "Conversazione finora:\n" + hist.joined(separator: "\n\n") + "\n\n" }
        p += (hist.isEmpty ? "" : "Nuovo messaggio dello studente:\n") + (last.count > 3000 ? String(last.prefix(3000)) + "…" : last)
        return p
    }

    /// Il materiale entra nel budget: se è più lungo viene condensato a pezzi (e il risultato tenuto in memoria).
    private func prepare(_ material: String?, budget: Int, status: ((String) -> Void)?) async throws -> String {
        guard let m = material?.trimmingCharacters(in: .whitespacesAndNewlines), !m.isEmpty else { return "" }
        if m.count <= budget { return m }
        var h = FNV(); h.mix(m); h.mix(Int64(budget))
        let key = h.hex as NSString
        if let c = Self.condensedCache.object(forKey: key) { return c as String }
        var text = m
        var round = 0
        while text.count > budget && round < 3 {
            round += 1
            let chunks = Self.split(text, Self.chunkSize)
            var out: [String] = []
            for (i, c) in chunks.enumerated() {
                try Task.checkCancellation()
                status?("_Leggo gli appunti: parte \(i + 1) di \(chunks.count)…_")
                let per = max(400, budget / chunks.count)
                out.append(try await condense(c, maxChars: per))
            }
            text = out.joined(separator: "\n\n")
        }
        if text.count > budget { text = String(text.prefix(budget)) + "…" }
        Self.condensedCache.setObject(text as NSString, forKey: key)
        status?("")
        return text
    }

    private func condense(_ chunk: String, maxChars: Int) async throws -> String {
        var piece = chunk
        for _ in 0..<3 {
            do {
                let s = LanguageModelSession(instructions: "Condensi appunti di studio in italiano in modo fedele: non aggiungi nulla che non c'è.")
                let r = try await s.respond(to: "Riassumi in modo fedele e compatto (al massimo \(maxChars) caratteri) questa parte degli appunti, "
                    + "mantenendo definizioni, formule, date, nomi ed esempi importanti e i riferimenti [Pagina N].\n\n" + piece)
                return r.content
            } catch {
                if Self.kind(error) == .context { piece = String(piece.prefix(piece.count * 2 / 3)); continue }
                if Self.kind(error) == .guardrail { return String(piece.prefix(maxChars)) }
                throw Self.explain(error)
            }
        }
        return String(piece.prefix(maxChars))
    }

    /// Divide il testo in pezzi di circa size caratteri, preferendo i confini di pagina e di riga.
    static func split(_ s: String, _ size: Int) -> [String] {
        var out: [String] = []
        var cur = ""
        for line in s.components(separatedBy: "\n") {
            if cur.count + line.count + 1 > size && !cur.isEmpty { out.append(cur); cur = "" }
            if line.count > size {
                var rest = Substring(line)
                while rest.count > size { out.append(String(rest.prefix(size))); rest = rest.dropFirst(size) }
                cur = String(rest)
            } else {
                cur += (cur.isEmpty ? "" : "\n") + line
            }
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }

    // MARK: - Schema JSON → schema di FoundationModels

    /// Converte lo schema in stile Gemini (OBJECT, ARRAY, STRING con enum, INTEGER, BOOLEAN) in uno schema dinamico.
    static func dynamic(_ s: [String: Any], _ name: String) -> DynamicGenerationSchema {
        let type = (s["type"] as? String ?? "STRING").uppercased()
        switch type {
        case "OBJECT":
            let props = s["properties"] as? [String: Any] ?? [:]
            let req = Set(s["required"] as? [String] ?? [])
            // ordine stabile: prima i campi obbligatori come sono elencati, poi gli altri
            let keys = (s["required"] as? [String] ?? []).filter { props[$0] != nil } + props.keys.filter { !req.contains($0) }.sorted()
            return DynamicGenerationSchema(name: name, properties: keys.map { k in
                DynamicGenerationSchema.Property(name: k, schema: dynamic(props[k] as? [String: Any] ?? [:], name + "_" + k),
                                                 isOptional: !req.contains(k))
            })
        case "ARRAY":
            return DynamicGenerationSchema(arrayOf: dynamic(s["items"] as? [String: Any] ?? [:], name + "_voce"))
        case "INTEGER":
            return DynamicGenerationSchema(type: Int.self)
        case "NUMBER":
            return DynamicGenerationSchema(type: Double.self)
        case "BOOLEAN":
            return DynamicGenerationSchema(type: Bool.self)
        default:
            if let e = s["enum"] as? [String], !e.isEmpty { return DynamicGenerationSchema(name: name, anyOf: e) }
            return DynamicGenerationSchema(type: String.self)
        }
    }

    static func schemaText(_ s: [String: Any]) -> String {
        guard let d = try? JSONSerialization.data(withJSONObject: s, options: [.sortedKeys]) else { return "" }
        return String(decoding: d, as: UTF8.self)
    }

    /// JSON anche se circondato da testo o da ```json.
    static func parseJSON(_ text: String) -> [String: Any]? {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let a = s.firstIndex(of: "{"), let b = s.lastIndex(of: "}"), a < b { s = String(s[a...b]) }
        return (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any]
    }

    // MARK: - Errori

    enum Kind { case context, guardrail, language, rateLimited, refusal, assets, decoding, unsupportedGuide, busy, other }

    /// Tipo di errore, riconosciuto dal nome (gli errori cambiano nome tra iOS 26 e 27).
    static func kind(_ e: Error) -> Kind {
        let d = (String(describing: e) + " " + String(reflecting: e)).lowercased()
        if d.contains("exceededcontextwindowsize") || d.contains("contextsizeexceeded") { return .context }
        if d.contains("guardrail") { return .guardrail }
        if d.contains("unsupportedlanguage") { return .language }
        if d.contains("ratelimited") { return .rateLimited }
        if d.contains("refusal") { return .refusal }
        if d.contains("assetsunavailable") { return .assets }
        if d.contains("decodingfailure") || d.contains("parsingerror") { return .decoding }
        if d.contains("unsupportedguide") || d.contains("unsupportedgenerationguide") { return .unsupportedGuide }
        if d.contains("concurrentrequests") { return .busy }
        return .other
    }

    static func explain(_ e: Error) -> Error {
        if e is StudyError || e is CancellationError { return e }
        switch kind(e) {
        case .context: return StudyError("La richiesta è troppo lunga per Apple Intelligence: scegli meno pagine o inizia una nuova chat")
        case .guardrail: return StudyError("Apple Intelligence non può rispondere a questa richiesta per i suoi filtri di sicurezza: prova a riformularla")
        case .language: return StudyError("Apple Intelligence non supporta questa lingua: controlla la lingua del dispositivo e di Apple Intelligence, oppure usa Gemini")
        case .rateLimited, .busy: return StudyError("Apple Intelligence è occupata: riprova tra qualche secondo")
        case .refusal: return StudyError("Apple Intelligence ha rifiutato la richiesta: prova a riformularla")
        case .assets: return StudyError("Il modello di Apple Intelligence non è pronto (download in corso): riprova tra un po'")
        case .decoding, .unsupportedGuide: return StudyError("Apple Intelligence ha risposto in un formato inatteso, riprova")
        case .other:
            let m = (e as? LocalizedError)?.errorDescription ?? e.localizedDescription
            return StudyError("Apple Intelligence: " + m)
        }
    }
}

#endif
