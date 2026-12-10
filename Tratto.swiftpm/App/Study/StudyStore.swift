import Foundation

/// Archivio dell'assistente di studio, in Documents/study (porting di StudyStore.java, stesso formato JSON):
/// chats/<id>.json (storico di tutte le conversazioni) e decks/<id>.json (mazzi di flashcard con il ripasso).
final class StudyStore {
    static let shared = StudyStore()

    let chatsDir: URL, decksDir: URL

    init(base: URL = Store.shared.base) {
        let root = base.appendingPathComponent("study", isDirectory: true)
        chatsDir = root.appendingPathComponent("chats", isDirectory: true)
        decksDir = root.appendingPathComponent("decks", isDirectory: true)
        try? FileManager.default.createDirectory(at: chatsDir, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: decksDir, withIntermediateDirectories: true)
    }

    static func nowMs() -> Int64 { Store.nowMs() }

    // MARK: - Chat

    static let kindText = "text", kindFlashcards = "flashcards", kindQuiz = "quiz", kindMap = "map"

    final class Message: Identifiable {
        let uid = UUID()
        var id: UUID { uid }
        /// "user" o "model".
        var role = "user"
        /// Testo mostrato.
        var text = ""
        /// Testo davvero inviato (per gli strumenti), nil = text.
        var prompt: String?
        var kind = StudyStore.kindText
        /// JSON dello strumento (id del mazzo, quiz, mappa).
        var data: String?
        var time = StudyStore.nowMs()
        var error = false

        var sent: String { prompt ?? text }
        var isUser: Bool { role == "user" }
    }

    final class Chat {
        var id = ""
        var title = "Nuova chat"
        var noteId = "", noteTitle = ""
        /// "page" = pagine scelte della nota, "note" = tutta la nota, "none" = nessuna nota.
        var scope = "none"
        var pageFrom = 0, pageTo = 0
        var created: Int64 = 0, updated: Int64 = 0
        var messages: [Message] = []

        var hasNote: Bool { !noteId.isEmpty && scope != "none" }
    }

    func newChat() -> Chat {
        let c = Chat()
        c.id = UUID().uuidString.lowercased()
        c.created = StudyStore.nowMs()
        c.updated = c.created
        return c
    }

    func save(_ c: Chat) {
        c.updated = StudyStore.nowMs()
        var o: [String: Any] = ["id": c.id, "title": c.title, "noteId": c.noteId, "noteTitle": c.noteTitle,
                                "scope": c.scope, "pageFrom": c.pageFrom, "pageTo": c.pageTo,
                                "created": c.created, "updated": c.updated]
        o["messages"] = c.messages.map { m -> [String: Any] in
            var j: [String: Any] = ["role": m.role, "text": m.text, "kind": m.kind, "time": m.time]
            if let p = m.prompt { j["prompt"] = p }
            if let d = m.data { j["data"] = d }
            if m.error { j["error"] = true }
            return j
        }
        write(o, chatsDir.appendingPathComponent(c.id + ".json"))
    }

    func loadChat(_ id: String) -> Chat? {
        guard let o = Store.readJSON(chatsDir.appendingPathComponent(id + ".json")) as? [String: Any],
              let cid = o["id"] as? String else { return nil }
        let c = Chat()
        c.id = cid
        c.title = o["title"] as? String ?? "Chat"
        c.noteId = o["noteId"] as? String ?? ""
        c.noteTitle = o["noteTitle"] as? String ?? ""
        c.scope = o["scope"] as? String ?? "none"
        c.pageFrom = Store.optInt(o, "pageFrom", 0)
        c.pageTo = Store.optInt(o, "pageTo", 0)
        c.created = Store.optLong(o, "created", 0)
        c.updated = Store.optLong(o, "updated", 0)
        for j in o["messages"] as? [[String: Any]] ?? [] {
            let m = Message()
            m.role = j["role"] as? String ?? "user"
            m.text = j["text"] as? String ?? ""
            m.prompt = j["prompt"] as? String
            m.kind = j["kind"] as? String ?? StudyStore.kindText
            m.data = j["data"] as? String
            m.time = Store.optLong(j, "time", 0)
            m.error = Store.optBool(j, "error", false)
            c.messages.append(m)
        }
        return c
    }

    /// Tutte le chat, dalla più recente.
    func listChats() -> [Chat] {
        ids(in: chatsDir).compactMap(loadChat).sorted { $0.updated > $1.updated }
    }

    func deleteChat(_ id: String) { try? FileManager.default.removeItem(at: chatsDir.appendingPathComponent(id + ".json")) }

    // MARK: - Flashcard

    /// Intervalli del ripasso (giorni) per scatola 0…5, sistema di Leitner.
    static let boxDays: [Int64] = [0, 1, 3, 7, 14, 30]

    final class Card {
        var front = "", back = ""
        var box = 0
        var due: Int64 = 0
    }

    final class Deck: Identifiable {
        var id = "", title = "Flashcard", noteId = "", chatId = ""
        var created: Int64 = 0
        var cards: [Card] = []

        var dueCount: Int { let now = StudyStore.nowMs(); return cards.filter { $0.due <= now }.count }
        var learned: Int { cards.filter { $0.box >= 3 }.count }
    }

    func newDeck() -> Deck {
        let d = Deck()
        d.id = UUID().uuidString.lowercased()
        d.created = StudyStore.nowMs()
        return d
    }

    func save(_ d: Deck) {
        let o: [String: Any] = ["id": d.id, "title": d.title, "noteId": d.noteId, "chatId": d.chatId, "created": d.created,
                                "cards": d.cards.map { ["front": $0.front, "back": $0.back, "box": $0.box, "due": $0.due] as [String: Any] }]
        write(o, decksDir.appendingPathComponent(d.id + ".json"))
    }

    func loadDeck(_ id: String) -> Deck? {
        guard let o = Store.readJSON(decksDir.appendingPathComponent(id + ".json")) as? [String: Any],
              let did = o["id"] as? String else { return nil }
        let d = Deck()
        d.id = did
        d.title = o["title"] as? String ?? "Flashcard"
        d.noteId = o["noteId"] as? String ?? ""
        d.chatId = o["chatId"] as? String ?? ""
        d.created = Store.optLong(o, "created", 0)
        for j in o["cards"] as? [[String: Any]] ?? [] {
            let c = Card()
            c.front = j["front"] as? String ?? ""
            c.back = j["back"] as? String ?? ""
            c.box = Store.optInt(j, "box", 0)
            c.due = Store.optLong(j, "due", 0)
            d.cards.append(c)
        }
        return d
    }

    func listDecks() -> [Deck] {
        ids(in: decksDir).compactMap(loadDeck).sorted { $0.created > $1.created }
    }

    func deleteDeck(_ id: String) { try? FileManager.default.removeItem(at: decksDir.appendingPathComponent(id + ".json")) }

    /// Esito del ripasso di una carta: 0 non la sapevo, 1 incerto, 2 la sapevo.
    static func grade(_ c: Card, _ result: Int) {
        if result == 0 { c.box = 0 }
        else if result == 2 { c.box = min(boxDays.count - 1, c.box + 1) }
        // incerto: resta nella stessa scatola
        let day: Int64 = 24 * 3600 * 1000
        var wait = result == 0 ? 10 * 60 * 1000 : boxDays[c.box] * day
        if result == 1 && wait == 0 { wait = 60 * 60 * 1000 }
        c.due = nowMs() + wait
    }

    // MARK: - File

    private func ids(in dir: URL) -> [String] {
        let fs = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        return fs.filter { $0.hasSuffix(".json") }.map { String($0.dropLast(5)) }
    }

    private func write(_ o: [String: Any], _ url: URL) {
        do {
            let d = try JSONSerialization.data(withJSONObject: o)
            try d.write(to: url, options: .atomic)
        } catch {
            print("Tratto: studio non salvato", error)
        }
    }
}
