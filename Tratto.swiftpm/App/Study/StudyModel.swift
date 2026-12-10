import SwiftUI
import UIKit

/// Finestre dell'assistente.
enum StudySheet: Identifiable {
    case key, settings, range, pickNote([Note]), side
    var id: String {
        switch self {
        case .key: return "key"
        case .settings: return "settings"
        case .range: return "range"
        case .pickNote: return "pickNote"
        case .side: return "side"
        }
    }
}

/// Schermate a tutto schermo aperte dalla chat (FlashcardActivity, QuizActivity).
enum StudyCover: Identifiable {
    case deck(String), quiz(Int)
    var id: String {
        switch self {
        case .deck(let d): return "deck" + d
        case .quiz(let i): return "quiz\(i)"
        }
    }
}

/// Nota appena creata da un risultato: si offre di aprirla.
struct StudyOffer: Identifiable {
    let id = UUID()
    let noteId: String, title: String, message: String
}

/// Punti d'aggancio dell'assistente verso il resto dell'app (li collega chi presenta la schermata).
@MainActor
enum StudyHooks {
    /// Apre una nota nell'editor (dopo «Salva come nota», «Crea nota», «Crea lavagna»). nil = solo «Chiudi».
    static var openNote: ((_ id: String) -> Void)?
    /// L'assistente ha creato una nota: la libreria può ricaricarsi.
    static var notesChanged: (() -> Void)?
}

/// Stato e logica dell'assistente di studio (porting di StudyActivity.java, senza la parte grafica).
@MainActor
final class StudyModel: ObservableObject {
    let store = Store.shared
    let study = StudyStore.shared

    @Published private(set) var chat: StudyStore.Chat
    /// Nota del contesto (con le pagine), nil se nessuna.
    @Published private(set) var note: Note?
    @Published private(set) var busy = false
    /// Testo ricevuto finora dalla risposta in corso.
    @Published private(set) var streamText = ""
    @Published var showDecks: Bool
    @Published private(set) var chats: [StudyStore.Chat] = []
    @Published private(set) var decks: [StudyStore.Deck] = []
    @Published private(set) var toastText: String?

    // finestre
    @Published var sheet: StudySheet?
    @Published var cover: StudyCover?
    @Published var showContext = false
    @Published var privacyAsk = false
    @Published var offer: StudyOffer?
    @Published var renaming: StudyStore.Chat?
    @Published var renameText = ""
    @Published var confirmClearAll = false
    /// Contatore che cambia a ogni modifica della chat (per scorrere in fondo).
    @Published private(set) var rev = 0

    var afterKey: (() -> Void)?
    private var privacyThen: (() -> Void)?
    private var ctxPages: NoteContext.Pages?
    private var ctxKey = ""
    private var work: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?

    init(noteId: String? = nil, page: Int = 0, decks: Bool = false, chatId: String? = nil) {
        showDecks = decks
        var c = chatId.flatMap { StudyStore.shared.loadChat($0) }
        if c == nil {
            let n = StudyStore.shared.newChat()
            if let noteId {
                n.noteId = noteId
                n.scope = "page"
                n.pageFrom = max(0, page)
                n.pageTo = n.pageFrom
            }
            c = n
        }
        chat = c!
        loadNoteFor(chat, nil)
        refreshSide()
    }

    deinit { work?.cancel() }

    private func changed() { rev &+= 1 }

    // MARK: - Intestazione

    var title: String { chat.messages.isEmpty ? "Assistente di studio" : chat.title }

    var contextLabel: String {
        if !chat.hasNote { return "Nessuna nota" }
        let nt = note?.title ?? (chat.noteTitle.isEmpty ? "Nota" : chat.noteTitle)
        if chat.scope == "note" { return "Tutta la nota · " + nt }
        if chat.pageFrom == chat.pageTo { return "Pagina \(chat.pageFrom + 1) · " + nt }
        return "Pagine \(chat.pageFrom + 1)–\(chat.pageTo + 1) · " + nt
    }

    var noteTitle: String { note?.title ?? chat.noteTitle }

    func toast(_ s: String) {
        toastText = s
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            if !Task.isCancelled { self?.toastText = nil }
        }
    }

    // MARK: - Invio

    /// Controlla chiave e avviso privacy, poi esegue.
    func ready(_ r: @escaping () -> Void) {
        if StudyEngines.needsKey { afterKey = { [weak self] in self?.ready(r) }; sheet = .key; return }
        // con Apple Intelligence nulla esce dal dispositivo: l'avviso serve solo per Gemini
        if chat.hasNote && !StudyEngines.isApple && !Gemini.privacyAccepted { privacyThen = r; privacyAsk = true; return }
        r()
    }

    func acceptPrivacy() {
        Gemini.privacyAccepted = true
        let r = privacyThen
        privacyThen = nil
        r?()
    }

    func cancelPrivacy() { privacyThen = nil }

    /// Pulsante di invio: invia il testo, oppure ferma la risposta in corso.
    func sendOrStop(_ text: String) -> Bool {
        if busy { stop(); return false }
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return false }
        sendChat(s, prompt: nil, toolTitle: nil)
        return true
    }

    func stop() { work?.cancel() }

    /// Messaggio di chat (o strumento a testo). prompt = testo davvero inviato, nil = uguale a visible.
    func sendChat(_ visible: String, prompt: String?, toolTitle: String?) {
        ready { [weak self] in
            guard let self else { return }
            let chat = self.chat
            let u = StudyStore.Message()
            u.role = "user"
            u.text = visible
            u.prompt = prompt
            if chat.messages.isEmpty { chat.title = toolTitle ?? StudyTools.shorten(visible, 48) }
            chat.messages.append(u)
            let a = StudyStore.Message()
            a.role = "model"
            chat.messages.append(a)
            self.study.save(chat)
            self.setBusy(true)
            self.work = Task { [weak self] in
                guard let self else { return }
                do {
                    let engine = try StudyEngines.current()
                    let pages = try await self.contextPages(images: engine.acceptsImages)
                    let req = StudyRequest()
                    req.system = StudyTools.system
                    if !engine.acceptsImages, let pages {
                        req.material = NoteContext.materialText(note: self.note, title: self.noteTitle, pages: pages)
                    }
                    var first = true
                    for m in chat.messages {
                        if m === a || m.error { continue }
                        if m.role == "model" && m.text.isEmpty { continue }
                        if req.turns.isEmpty && !m.isUser { continue }
                        let t = Gemini.Turn(m.role)
                        if first && m.isUser && engine.acceptsImages, let pages { NoteContext.addTo(t, note: self.note, title: self.noteTitle, pages: pages) }
                        if m.isUser { first = false }
                        t.text(m.isUser ? m.sent : m.text)
                        req.turns.append(t)
                    }
                    let asked = chat.messages.filter { $0.isUser && !$0.error }.map { $0.sent }
                    req.effort = StudyTools.effortFor(asked, pages: pages?.jpegBase64.count ?? 0)
                    let full = try await engine.stream(req) { soFar in
                        Task { @MainActor [weak self] in self?.showStreaming(soFar) }
                    }
                    a.text = full.isEmpty ? (Task.isCancelled ? "(interrotto)" : "Nessuna risposta") : full
                    self.finish()
                } catch {
                    if Task.isCancelled && (error is CancellationError || (error as? URLError)?.code == .cancelled) {
                        a.text = self.streamText.isEmpty ? "(interrotto)" : self.streamText
                        self.finish()
                    } else {
                        self.fail(a, error)
                    }
                }
            }
        }
    }

    private func showStreaming(_ text: String) {
        // SwiftUI raccoglie gli aggiornamenti ravvicinati in un solo disegno per fotogramma
        if busy { streamText = text }
    }

    private func finish() {
        study.save(chat)
        setBusy(false)
        streamText = ""
        refreshSide()
        changed()
    }

    private func fail(_ a: StudyStore.Message, _ e: Error) {
        a.error = true
        a.text = "Errore: " + Gemini.explain(e)
        finish()
    }

    func retryLast() {
        guard !busy, chat.messages.count >= 2 else { return }
        let err = chat.messages.removeLast()
        let u = chat.messages.removeLast()
        if !u.isUser { chat.messages.append(u); chat.messages.append(err); return }
        changed()
        switch u.kind {
        case StudyStore.kindFlashcards: askFlashcards(Int(u.text.filter(\.isNumber)) ?? 20)
        case StudyStore.kindQuiz: askQuiz(Int(u.text.filter(\.isNumber)) ?? 10)
        case StudyStore.kindMap: runMap()
        default: sendChat(u.text, prompt: u.prompt, toolTitle: nil)
        }
    }

    private func setBusy(_ b: Bool) {
        busy = b
        if !b { work = nil }
        changed()
    }

    /// Pagine della nota pronte per l'invio (rifatte solo se cambia l'intervallo o la nota).
    private func contextPages(images: Bool) async throws -> NoteContext.Pages? {
        guard chat.hasNote else { return nil }
        if note == nil || note!.id != chat.noteId { note = try await Self.loadNote(chat.noteId) }
        guard let note, let pages = note.pages else { return nil }
        let from = chat.scope == "note" ? 0 : chat.pageFrom
        let to = chat.scope == "note" ? pages.count - 1 : chat.pageTo
        let key = "\(note.id):\(from):\(to):\(note.modified):\(images)"
        if ctxPages == nil || key != ctxKey {
            let p = await NoteContext.render(note, from: from, to: to, images: images)
            ctxPages = p
            ctxKey = key
            if p.truncated { toast("Nota lunga: invio le prime \(NoteContext.maxPages) pagine") }
        }
        return ctxPages
    }

    private func needNote() -> Bool {
        if chat.hasNote { return true }
        toast("Scegli prima la nota su cui lavorare")
        showContext = true
        return false
    }

    func runTextTool(_ t: StudyTools.Tool) {
        guard !busy, needNote() else { return }
        sendChat(t.label, prompt: t.prompt, toolTitle: t.label + " · " + noteTitle)
    }

    // MARK: - Strumenti con risposta strutturata

    private func runStructured(_ visible: String, kind: String, req: Gemini.Request, prompt: String,
                               done: @escaping ([String: Any], StudyStore.Message) throws -> Void) {
        guard needNote() else { return }
        ready { [weak self] in
            guard let self else { return }
            let chat = self.chat
            let u = StudyStore.Message()
            u.role = "user"
            u.text = visible
            u.kind = kind
            u.prompt = prompt
            if chat.messages.isEmpty { chat.title = visible + " · " + self.noteTitle }
            chat.messages.append(u)
            let a = StudyStore.Message()
            a.role = "model"
            a.kind = kind
            chat.messages.append(a)
            self.study.save(chat)
            self.setBusy(true)
            self.work = Task { [weak self] in
                guard let self else { return }
                do {
                    let engine = try StudyEngines.current()
                    let pages = try await self.contextPages(images: engine.acceptsImages)
                    let t = Gemini.Turn("user")
                    if let pages {
                        if engine.acceptsImages { NoteContext.addTo(t, note: self.note, title: self.noteTitle, pages: pages) }
                        else { req.material = NoteContext.materialText(note: self.note, title: self.noteTitle, pages: pages) }
                    }
                    t.text(prompt)
                    req.turns.append(t)
                    let o = try await engine.generateJSON(req)
                    try done(o, a)
                    self.finish()
                } catch {
                    if Task.isCancelled {
                        a.error = true
                        a.text = "Errore: interrotto"
                        self.finish()
                    } else {
                        self.fail(a, error)
                    }
                }
            }
        }
    }

    func askFlashcards(_ n: Int) {
        guard !busy else { return }
        runStructured("Flashcard (\(n))", kind: StudyStore.kindFlashcards, req: StudyTools.flashcardRequest(n),
                      prompt: StudyTools.flashcardPrompt(n)) { [weak self] o, a in
            guard let self else { return }
            let deck = StudyTools.parseDeck(self.study, o)
            if deck.cards.isEmpty { throw StudyError("Nessuna flashcard ricevuta, riprova") }
            deck.noteId = self.chat.noteId
            deck.chatId = self.chat.id
            self.study.save(deck)
            a.data = deck.id
            a.text = "Mazzo «\(deck.title)»: \(deck.cards.count) flashcard"
        }
    }

    func askQuiz(_ n: Int) {
        guard !busy else { return }
        runStructured("Quiz (\(n) domande)", kind: StudyStore.kindQuiz, req: StudyTools.quizRequest(),
                      prompt: StudyTools.quizPrompt(n)) { o, a in
            let qs = o["questions"] as? [Any] ?? []
            if qs.isEmpty { throw StudyError("Nessuna domanda ricevuta, riprova") }
            let d = try JSONSerialization.data(withJSONObject: o)
            a.data = String(decoding: d, as: UTF8.self)
            a.text = "Quiz «\(o["title"] as? String ?? "Quiz")»: \(qs.count) domande"
        }
    }

    func runMap() {
        guard !busy else { return }
        runStructured("Mappa concettuale", kind: StudyStore.kindMap, req: StudyTools.mapRequest(), prompt: StudyTools.mapPrompt) { o, a in
            let d = try JSONSerialization.data(withJSONObject: o)
            a.data = String(decoding: d, as: UTF8.self)
            a.text = StudyTools.mapToMarkdown(o)
        }
    }

    func needNoteForTool() -> Bool { !busy && needNote() }

    // MARK: - Contesto

    nonisolated static func loadNote(_ id: String) async throws -> Note {
        try await Task.detached(priority: .userInitiated) { try Store.shared.load(id: id) }.value
    }

    private func loadNoteFor(_ c: StudyStore.Chat, _ then: (() -> Void)?) {
        if c.noteId.isEmpty { note = nil; changed(); then?(); return }
        Task { [weak self] in
            let n = try? await Self.loadNote(c.noteId)
            guard let self else { return }
            self.note = n
            if let n, let pages = n.pages {
                c.noteTitle = n.title
                c.pageFrom = max(0, min(c.pageFrom, pages.count - 1))
                c.pageTo = max(c.pageFrom, min(c.pageTo, pages.count - 1))
            } else {
                c.scope = "none"
            }
            self.changed()
            then?()
        }
    }

    var pageCount: Int { note?.pages?.count ?? 0 }

    func setScope(_ scope: String, _ from: Int, _ to: Int) {
        chat.scope = scope
        chat.pageFrom = from
        chat.pageTo = to
        ctxPages = nil
        if !chat.messages.isEmpty { study.save(chat) }
        changed()
    }

    func openNotePicker() {
        Task { [weak self] in
            let all = await Task.detached { Store.shared.listNotes() }.value
            guard let self else { return }
            if all.isEmpty { self.toast("Non ci sono note"); return }
            self.sheet = .pickNote(all)
        }
    }

    func pickNote(_ n: Note) {
        var target = chat
        if !chat.messages.isEmpty && n.id != chat.noteId {
            // un'altra nota: nuova chat, lo storico della precedente resta
            target = study.newChat()
            chat = target
        }
        target.noteId = n.id
        target.noteTitle = n.title
        target.scope = "note"
        target.pageFrom = 0
        target.pageTo = Int(Int32.max / 2)
        ctxPages = nil
        note = nil
        let t2 = target
        loadNoteFor(target) { [weak self] in
            if let pc = self?.note?.pages?.count { t2.pageTo = pc - 1 }
            self?.changed()
        }
    }

    // MARK: - Azioni sui risultati

    func copy(_ text: String) {
        UIPasteboard.general.string = Markdown.plain(text)
        toast("Copiato")
    }

    private var resultTitle: String {
        StudyTools.shorten(chat.title.isEmpty ? "Appunti" : chat.title, 60)
    }

    func saveAsNote(_ text: String) {
        do {
            let n = try StudyTools.textToNote(title: resultTitle, markdown: text)
            created(n, "Nota creata")
        } catch {
            toast("Impossibile creare la nota: " + Gemini.explain(error))
        }
    }

    func sharePdf(_ text: String, from rect: CGRect? = nil) {
        do {
            let url = try StudyTools.textToPdf(title: resultTitle, markdown: text)
            presentShareSheet([url], from: rect)
        } catch {
            toast("PDF non riuscito: " + Gemini.explain(error))
        }
    }

    func mapToBoard(_ json: String) {
        do {
            guard let o = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] else {
                throw StudyError("Mappa non leggibile")
            }
            let n = try StudyTools.mapToWhiteboard(o)
            created(n, "Lavagna creata")
        } catch {
            toast("Impossibile creare la lavagna: " + Gemini.explain(error))
        }
    }

    func deckToNote(_ id: String) {
        guard let d = study.loadDeck(id) else { return }
        do {
            let n = try StudyTools.deckToNote(d)
            created(n, "Nota di flashcard creata")
        } catch {
            toast("Impossibile creare la nota: " + Gemini.explain(error))
        }
    }

    private func created(_ n: Note, _ msg: String) {
        StudyHooks.notesChanged?()
        offer = StudyOffer(noteId: n.id, title: n.title, message: msg)
    }

    // MARK: - Storico e flashcard

    func refreshSide() {
        let s = study
        chats = s.listChats()
        decks = s.listDecks()
    }

    func deck(_ id: String?) -> StudyStore.Deck? {
        guard let id else { return nil }
        return decks.first { $0.id == id } ?? study.loadDeck(id)
    }

    func newChat() {
        guard !busy else { return }
        let c = study.newChat()
        c.noteId = chat.noteId
        c.noteTitle = chat.noteTitle
        c.scope = chat.scope
        c.pageFrom = chat.pageFrom
        c.pageTo = chat.pageTo
        chat = c
        refreshSide()
        changed()
    }

    func openChat(_ c: StudyStore.Chat) {
        guard !busy, let full = study.loadChat(c.id) else { return }
        chat = full
        ctxPages = nil
        if note == nil || note!.id != full.noteId { note = nil; loadNoteFor(full, nil) }
        refreshSide()
        changed()
    }

    func renameChat(_ c: StudyStore.Chat, _ s: String) {
        let s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, let f = study.loadChat(c.id) else { return }
        f.title = s
        study.save(f)
        if f.id == chat.id { chat.title = s }
        refreshSide()
        changed()
    }

    func deleteChat(_ c: StudyStore.Chat) {
        study.deleteChat(c.id)
        if c.id == chat.id { newChat() }
        refreshSide()
    }

    func deleteDeck(_ d: StudyStore.Deck) {
        study.deleteDeck(d.id)
        refreshSide()
        changed()
    }

    func clearAllChats() {
        for c in study.listChats() { study.deleteChat(c.id) }
        if !busy { newChat() }
        refreshSide()
        toast("Storico eliminato")
    }

    /// Il quiz è stato fatto: salva il risultato nella chat.
    func quizDone() {
        study.save(chat)
        refreshSide()
        changed()
    }

    static func kindIcon(_ c: StudyStore.Chat) -> String {
        for m in c.messages {
            if m.kind == StudyStore.kindFlashcards { return "copy" }
            if m.kind == StudyStore.kindQuiz { return "checklist" }
            if m.kind == StudyStore.kindMap { return "grid" }
        }
        return "text"
    }
}
