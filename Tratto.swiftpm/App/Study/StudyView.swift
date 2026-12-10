import SwiftUI
import UIKit

/// Assistente di studio con Apple Intelligence o Gemini (StudyActivity): chat sulla nota con lo storico di tutte le chat, riassunti,
/// spiegazioni, schemi, mappe concettuali, flashcard con ripasso, quiz e interrogazioni.
/// Layout adattivo: dal largo (iPad) il pannello Chat/Flashcard sta a sinistra, altrimenti si apre dal pulsante «list».
struct StudyView: View {
    @StateObject private var m: StudyModel
    @Environment(\.dismiss) private var dismiss
    @State private var input = ""
    @State private var askFlash = false
    @State private var askQuiz = false

    /// noteId/page: apri sulla pagina di una nota (dall'editor); decks: apri sulla scheda Flashcard; chatId: riapri una chat.
    init(noteId: String? = nil, page: Int = 0, decks: Bool = false, chatId: String? = nil) {
        _m = StateObject(wrappedValue: StudyModel(noteId: noteId, page: page, decks: decks, chatId: chatId))
    }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 840
            let narrow = geo.size.width < 560
            VStack(spacing: 0) {
                header(wide: wide, narrow: narrow)
                Hairline()
                HStack(spacing: 0) {
                    if wide {
                        StudySidePanel(m: m, onPick: nil)
                            .frame(width: 300)
                            .background(LC.bar)
                        Hairline(vertical: true)
                    }
                    VStack(spacing: 0) {
                        messages
                        tools
                        inputRow
                    }
                }
            }
        }
        .background(LC.bg.ignoresSafeArea())
        .overlay(alignment: .bottom) {
            if let t = m.toastText { ToastView(text: t).padding(.bottom, 72) }
        }
        .animation(.easeOut(duration: 0.2), value: m.toastText)
        .sheet(item: $m.sheet) { s in sheetView(s).tint(LC.accent) }
        .fullScreenCover(item: $m.cover, onDismiss: { m.refreshSide() }) { c in coverView(c).tint(LC.accent) }
        .alert("Cosa viene inviato a Google", isPresented: $m.privacyAsk) {
            Button("Annulla", role: .cancel) { m.cancelPrivacy() }
            Button("Ho capito") { m.acceptPrivacy() }
        } message: {
            Text("Per rispondere, Tratto invia all'API Gemini di Google le pagine scelte della nota (come immagini, con il testo riconosciuto dalla scrittura) e i tuoi messaggi.\n\nCon il livello gratuito Google può usare questi dati per migliorare i suoi servizi: evita di inviare informazioni personali o riservate.")
        }
        .alert(m.offer?.message ?? "", isPresented: Binding(get: { m.offer != nil }, set: { if !$0 { m.offer = nil } }),
               presenting: m.offer) { o in
            if let open = StudyHooks.openNote {
                Button("Apri") { dismiss(); open(o.noteId) }
            }
            Button("Chiudi", role: .cancel) {}
        } message: { o in
            Text("«\(o.title)» è nella libreria")
        }
        // durante una risposta non si chiude trascinando: prima si ferma con «Indietro»
        .interactiveDismissDisabled(m.busy)
    }

    // MARK: - Barra superiore

    private func header(wide: Bool, narrow: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                IconButtonView(icon: "back", size: 44, label: "Indietro") {
                    if m.busy { m.stop() } else { dismiss() }
                }
                Text(m.title)
                    .font(.tMedium(16)).foregroundColor(LC.ink)
                    .lineLimit(1).truncationMode(.tail)
                    .padding(.leading, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !narrow { contextChip(maxWidth: wide ? 360 : 180).padding(.leading, 8) }
                if !wide {
                    IconButtonView(icon: "list", size: 44, label: "Storico e flashcard") { m.sheet = .side }
                        .padding(.leading, 4)
                }
                IconButtonView(icon: "plus", size: 44, label: "Nuova chat") { m.newChat() }
                IconButtonView(icon: "settings", color: LC.muted, size: 44, label: "Impostazioni dell'assistente") { m.sheet = .settings }
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
            .frame(minHeight: 56)
            if narrow {
                HStack { contextChip(maxWidth: .infinity); Spacer(minLength: 0) }
                    .padding(.horizontal, 16).padding(.bottom, 8)
            }
        }
        .background(LC.bar)
    }

    private func contextChip(maxWidth: CGFloat) -> some View {
        Button { if !m.busy { m.showContext = true } } label: {
            HStack(spacing: 8) {
                IconView(m.chat.hasNote ? "pages" : "text", size: 16, color: LC.muted)
                Text(m.contextLabel).font(.t(14)).foregroundColor(LC.ink).lineLimit(1).truncationMode(.tail)
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
            .frame(maxWidth: maxWidth, alignment: .leading)
            .fixedSize(horizontal: maxWidth != .infinity, vertical: false)
            .background(RoundedRectangle(cornerRadius: 18).fill(LC.surface))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(LC.line, lineWidth: 1))
        }
        .buttonStyle(PressStyle(radius: 18))
        .accessibilityLabel("Su cosa lavorare: " + m.contextLabel)
        .popover(isPresented: $m.showContext) {
            StudyContextMenu(m: m).frame(minWidth: 320).tint(LC.accent)
        }
    }

    // MARK: - Messaggi

    private var messages: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if m.chat.messages.isEmpty {
                        emptyState
                    } else {
                        ForEach(Array(m.chat.messages.enumerated()), id: \.element.id) { i, msg in
                            StudyMessageView(m: m, index: i, message: msg)
                        }
                    }
                    Color.clear.frame(height: 1).id("bottom")
                }
                .padding(.horizontal, 20).padding(.vertical, 16)
                // colonna di lettura comoda anche sui tablet grandi
                .frame(maxWidth: 800)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: m.rev) { _ in withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) } }
            .onChange(of: m.streamText) { _ in proxy.scrollTo("bottom", anchor: .bottom) }
            .onAppear { proxy.scrollTo("bottom", anchor: .bottom) }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 0) {
            IconView("pages", size: 40, color: LC.muted)
            Text("Cosa vuoi studiare?").font(.tMedium(20)).foregroundColor(LC.ink)
                .padding(.top, 16).padding(.bottom, 8)
            Text(m.chat.hasNote
                 ? (StudyEngines.isApple
                    ? "Usa gli strumenti qui sotto o fai una domanda: Apple Intelligence legge le pagine scelte, anche la scrittura a mano, senza che nulla esca dal dispositivo"
                    : "Usa gli strumenti qui sotto o fai una domanda: Gemini legge le pagine scelte, anche la scrittura a mano")
                 : "Fai una domanda, oppure scegli una nota in alto per lavorare sui tuoi appunti")
                .font(.t(14)).foregroundColor(LC.muted).multilineTextAlignment(.center)
                .frame(maxWidth: 440)
            if StudyEngines.needsKey {
                if StudyEngines.appleAvailable {
                    Text("Oppure usa Apple Intelligence sul dispositivo, senza chiave: impostazioni dell'assistente › Motore.")
                        .font(.t(14)).foregroundColor(LC.muted)
                        .multilineTextAlignment(.center).frame(maxWidth: 440).padding(.top, 16)
                }
                Button { m.afterKey = nil; m.sheet = .key } label: {
                    Text("Imposta la chiave API di Gemini").font(.tMedium(14)).foregroundColor(LC.accent)
                        .padding(.horizontal, 16).padding(.top, 20).padding(.bottom, 8)
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 48).padding(.bottom, 24)
    }

    // MARK: - Strumenti

    private var tools: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(StudyTools.textTools.filter { $0.id != "exam" && $0.id != "check" }) { t in
                    chip(t.icon, t.label) { m.runTextTool(t) }
                    if t.id == "outline" {
                        chip("grid", "Mappa concettuale") { m.runMap() }
                        chip("copy", "Flashcard") { if m.needNoteForTool() { askFlash = true } }
                            .confirmationDialog("Quante flashcard?", isPresented: $askFlash, titleVisibility: .visible) {
                                ForEach([10, 20, 30], id: \.self) { n in Button("\(n) flashcard") { m.askFlashcards(n) } }
                                Button("Annulla", role: .cancel) {}
                            }
                        chip("checklist", "Quiz") { if m.needNoteForTool() { askQuiz = true } }
                            .confirmationDialog("Quante domande?", isPresented: $askQuiz, titleVisibility: .visible) {
                                ForEach([5, 10, 15], id: \.self) { n in Button("\(n) domande") { m.askQuiz(n) } }
                                Button("Annulla", role: .cancel) {}
                            }
                    }
                }
                ForEach(StudyTools.textTools.filter { $0.id == "exam" || $0.id == "check" }) { t in
                    chip(t.icon, t.label) { m.runTextTool(t) }
                }
            }
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 4)
        }
        .opacity(m.busy ? 0.5 : 1)
    }

    private func chip(_ icon: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button { if !m.busy { action() } } label: {
            HStack(spacing: 8) {
                IconView(icon, size: 16, color: LC.muted)
                Text(label).font(.t(14)).foregroundColor(LC.ink).lineLimit(1).fixedSize()
            }
            .padding(.leading, 12).padding(.trailing, 16)
            .frame(height: 36)
            .background(RoundedRectangle(cornerRadius: 18).fill(LC.surface))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(LC.line, lineWidth: 1))
        }
        .buttonStyle(PressStyle(radius: 18))
    }

    // MARK: - Campo di scrittura

    private var inputRow: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Chiedi qualcosa sui tuoi appunti…", text: $input, axis: .vertical)
                .lineLimit(1...6)
                .font(.t(16))
                .foregroundColor(LC.ink)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 22).fill(LC.surface))
                .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(LC.line, lineWidth: 1))
            IconButtonView(icon: m.busy ? "stop" : "arrow_right", size: 44, label: m.busy ? "Ferma" : "Invia") {
                if m.sendOrStop(input) { input = "" }
            }
        }
        .padding(.leading, 16).padding(.trailing, 12).padding(.top, 4).padding(.bottom, 12)
    }

    // MARK: - Finestre

    @ViewBuilder
    private func sheetView(_ s: StudySheet) -> some View {
        switch s {
        case .key:
            GeminiKeySheet { m.objectWillChange.send(); let r = m.afterKey; m.afterKey = nil; r?() }
        case .settings:
            StudySettingsView(m: m)
        case .range:
            PageRangeSheet(m: m)
        case .pickNote(let notes):
            NotePickSheet(notes: notes) { m.pickNote($0) }
        case .side:
            NavigationStack {
                StudySidePanel(m: m) { m.sheet = nil }
                    .background(LC.bar)
                    .navigationTitle("Assistente di studio")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Chiudi") { m.sheet = nil }.foregroundColor(LC.ink) }
                    }
            }
            .presentationDetents([.medium, .large])
        }
    }

    @ViewBuilder
    private func coverView(_ c: StudyCover) -> some View {
        switch c {
        case .deck(let id):
            if let d = m.study.loadDeck(id) { FlashcardView(deck: d, study: m.study) } else { Color.clear.onAppear { m.cover = nil } }
        case .quiz(let i):
            if i < m.chat.messages.count { QuizView(m: m, message: m.chat.messages[i]) } else { Color.clear.onAppear { m.cover = nil } }
        }
    }
}

// MARK: - Un messaggio

struct StudyMessageView: View {
    @ObservedObject var m: StudyModel
    let index: Int
    let message: StudyStore.Message

    var body: some View {
        if message.isUser {
            HStack {
                Spacer(minLength: 48)
                Text(message.text)
                    .font(.t(16)).foregroundColor(LC.ink)
                    .textSelection(.enabled)
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 16).fill(LC.accentSoft))
                    .frame(maxWidth: 560, alignment: .trailing)
            }
        } else if message.error {
            VStack(alignment: .leading, spacing: 0) {
                Text(message.text).font(.t(14)).foregroundColor(LC.danger).textSelection(.enabled)
                if index == m.chat.messages.count - 1 && !m.busy {
                    HStack(spacing: 4) { action("redo", "Riprova") { m.retryLast() } }.padding(.top, 8)
                }
            }
        } else if message.kind == StudyStore.kindFlashcards && !message.text.isEmpty {
            deckCard
        } else if message.kind == StudyStore.kindQuiz && !message.text.isEmpty {
            quizCard
        } else {
            answer
        }
    }

    private var isStreaming: Bool { m.busy && index == m.chat.messages.count - 1 }

    @ViewBuilder
    private var answer: some View {
        let text = isStreaming ? m.streamText : message.text
        VStack(alignment: .leading, spacing: 0) {
            if text.isEmpty {
                Text("Sto pensando…").font(.t(16)).foregroundColor(LC.muted)
            } else {
                StudyMarkdownView(text, size: 16)
            }
            if !message.text.isEmpty && !isStreaming {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        action("copy", "Copia") { m.copy(message.text) }
                        action("pages", "Salva come nota") { m.saveAsNote(message.text) }
                        action("pdf", "PDF") { m.sharePdf(message.text) }
                        if message.kind == StudyStore.kindMap, let d = message.data {
                            action("grid", "Crea lavagna con la mappa") { m.mapToBoard(d) }
                        }
                    }
                }
                .padding(.top, 8)
            }
        }
    }

    private func action(_ icon: String, _ label: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 4) {
                IconView(icon, size: 16, color: LC.muted)
                Text(label).font(.t(12)).foregroundColor(LC.muted).lineLimit(1).fixedSize()
            }
            .padding(.leading, 8).padding(.trailing, 12)
            .frame(height: 32)
        }
        .buttonStyle(PressStyle(radius: 8))
    }

    /// Scheda di un mazzo di flashcard nella chat.
    @ViewBuilder
    private var deckCard: some View {
        card {
            if let d = m.deck(message.data) {
                cardTitle("copy", d.title)
                Text("\(d.cards.count) flashcard · \(d.dueCount) da ripassare · \(d.learned) imparate")
                    .font(.t(14)).foregroundColor(LC.muted)
                HStack(spacing: 0) {
                    primary("Ripassa") { m.cover = .deck(d.id) }
                    action("pages", "Crea nota") { m.deckToNote(d.id) }
                }
                .padding(.top, 8)
            } else {
                Text("Mazzo eliminato").font(.t(14)).foregroundColor(LC.muted)
            }
        }
    }

    /// Scheda di un quiz nella chat, con il risultato se già fatto.
    @ViewBuilder
    private var quizCard: some View {
        card {
            if let q = parse(message.data) {
                let n = (q["questions"] as? [Any])?.count ?? 0
                cardTitle("checklist", q["title"] as? String ?? "Quiz")
                let score = q["score"] != nil ? Store.optInt(q, "score", 0) : nil
                Text("\(n) domande" + (score.map { " · ultimo risultato \($0)/\(n)" } ?? ""))
                    .font(.t(14)).foregroundColor(LC.muted)
                HStack(spacing: 0) {
                    primary(score != nil ? "Rifai il quiz" : "Inizia il quiz") { m.cover = .quiz(index) }
                }
                .padding(.top, 8)
            } else {
                Text("Quiz non leggibile").font(.t(14)).foregroundColor(LC.muted)
            }
        }
    }

    private func parse(_ s: String?) -> [String: Any]? {
        guard let s else { return nil }
        return (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any]
    }

    private func card<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 0) { c() }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(LC.surface))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(LC.line, lineWidth: 1))
    }

    private func cardTitle(_ icon: String, _ s: String) -> some View {
        HStack(spacing: 8) {
            IconView(icon, size: 20, color: LC.muted)
            Text(s).font(.tMedium(16)).foregroundColor(LC.ink)
        }
        .padding(.bottom, 4)
    }

    private func primary(_ label: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) {
            Text(label).font(.tMedium(14)).foregroundColor(LC.onAccent)
                .padding(.horizontal, 16).frame(height: 36)
                .background(RoundedRectangle(cornerRadius: 10).fill(LC.accent))
        }
        .buttonStyle(PressStyle(radius: 10))
        .padding(.trailing, 8)
    }
}

// MARK: - Su cosa lavorare

struct StudyContextMenu: View {
    @ObservedObject var m: StudyModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Su cosa lavorare").font(.tMedium(12)).foregroundColor(LC.muted)
                .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 8)
            if m.note != nil && !m.chat.noteId.isEmpty {
                let pc = m.pageCount
                let pageOn = m.chat.hasNote && m.chat.scope != "note"
                row("pages", "Pagine scelte",
                    pageOn ? "Ora: \(m.chat.pageFrom + 1)" + (m.chat.pageTo != m.chat.pageFrom ? "–\(m.chat.pageTo + 1)" : "") : nil,
                    on: pageOn) { go { m.sheet = .range } }
                row("list", "Tutta la nota", pc == 1 ? "1 pagina" : "\(pc) pagine", on: m.chat.scope == "note") {
                    go { m.setScope("note", 0, max(0, pc - 1)) }
                }
            }
            row("search", "Scegli un'altra nota…", nil, on: false) { go { m.openNotePicker() } }
            row("text", "Nessuna nota (domande libere)", nil, on: !m.chat.hasNote) { go { m.setScope("none", 0, 0) } }
        }
        .padding(.bottom, 8)
        .background(LC.surface)
    }

    /// Chiude il menu e poi esegue (le finestre si aprono dopo la chiusura del menu).
    private func go(_ r: @escaping () -> Void) {
        m.showContext = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { r() }
    }

    private func row(_ icon: String, _ title: String, _ sub: String?, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                IconView(icon, size: 20, color: on ? LC.accent : LC.muted)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.t(16)).foregroundColor(on ? LC.accent : LC.ink)
                    if let sub { Text(sub).font(.t(12)).foregroundColor(LC.muted) }
                }
                Spacer(minLength: 8)
                if on { IconView("check", size: 18, color: LC.accent) }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(radius: 0))
    }
}

// MARK: - Pagine da usare

struct PageRangeSheet: View {
    @ObservedObject var m: StudyModel
    @State private var from = ""
    @State private var to = ""

    var body: some View {
        let pc = max(1, m.pageCount)
        DialogFrame(title: "Pagine da usare", okLabel: "Usa", onOK: {
            var f = (Int(from.trimmingCharacters(in: .whitespaces)) ?? 1) - 1
            var t = (Int(to.trimmingCharacters(in: .whitespaces)) ?? (f + 1)) - 1
            f = max(0, min(pc - 1, f))
            t = max(f, min(pc - 1, t))
            m.setScope("page", f, t)
        }) {
            HStack(spacing: 12) {
                Text("Da").font(.t(16)).foregroundColor(LC.ink)
                field($from)
                Text("a").font(.t(16)).foregroundColor(LC.ink)
                field($to)
                Text("di \(pc)").font(.t(16)).foregroundColor(LC.muted)
            }
            .padding(.top, 16)
        }
        .presentationDetents([.height(220)])
        .onAppear {
            from = String(m.chat.pageFrom + 1)
            to = String(m.chat.pageTo + 1)
        }
    }

    private func field(_ b: Binding<String>) -> some View {
        TextField("", text: b)
            .keyboardType(.numberPad)
            .multilineTextAlignment(.center)
            .font(.t(16))
            .frame(width: 72, height: 40)
            .background(RoundedRectangle(cornerRadius: 10).fill(LC.bg))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(LC.line, lineWidth: 1))
    }
}

// MARK: - Scegli la nota

struct NotePickSheet: View {
    let notes: [Note]
    let onPick: (Note) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private static let fmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "it_IT")
        f.dateFormat = "d MMM yyyy, HH:mm"
        return f
    }()

    var body: some View {
        NavigationStack {
            List {
                ForEach(shown, id: \.id) { n in
                    Button {
                        dismiss()
                        onPick(n)
                    } label: {
                        HStack(spacing: 12) {
                            IconView(n.whiteboard ? "board" : n.hasPdf ? "pdf" : "pages", size: 20, color: LC.muted)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(n.title).font(.t(16)).foregroundColor(LC.ink).lineLimit(1)
                                Text(Self.fmt.string(from: Date(timeIntervalSince1970: Double(n.modified) / 1000)))
                                    .font(.t(12)).foregroundColor(LC.muted)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .listRowBackground(LC.surface)
                }
            }
            .listStyle(.plain)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Cerca")
            .navigationTitle("Scegli la nota")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() }.foregroundColor(LC.ink) }
            }
        }
    }

    private var shown: [Note] {
        let q = LibraryModel.fold(query)
        return q.isEmpty ? notes : notes.filter { LibraryModel.fold($0.title).contains(q) }
    }
}
