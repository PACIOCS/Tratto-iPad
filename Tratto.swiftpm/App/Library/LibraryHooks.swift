import SwiftUI
import UIKit

/// Scelta del foglio per una nuova nota (modello, carta, formato). Diversa da PaperChoice della cartella Paper.
struct LibraryPaper: Equatable {
    var template: Int32
    var paper: ARGB
    var sizeIndex: Int
}

/// Punti d'aggancio della libreria verso le altre parti dell'app (editor, fogli, ricerca, studio).
/// Chi implementa la funzione assegna la closure all'avvio (per esempio in un `static func install()`);
/// finché è nil la libreria usa un ripiego semplice o nasconde la voce.
@MainActor
enum LibraryHooks {
    /// Importa un PDF in una nuova nota nella cartella `folder` ("" = nessuna) e ne restituisce l'id.
    /// `title` nil = nome del file. La libreria poi apre la nota.
    static var importPDF: ((_ url: URL, _ folder: String, _ title: String?) async throws -> String)?

    /// Vista della scansione di documenti: chiama `done` con l'id della nota creata (nil se annullata).
    static var scanView: ((_ folder: String, _ done: @escaping (String?) -> Void) -> AnyView)?

    /// Esporta le note in PDF (un file per nota); la libreria condivide i file restituiti.
    static var exportPDF: ((_ notes: [Note]) async throws -> [URL])?

    /// Finestra completa di scelta del foglio (PaperPicker della cartella Paper, con titolo, Annulla e conferma).
    /// `whiteboard` = solo motivi ripetibili, senza formati. `done` riceve la scelta confermata.
    static var paperPicker: ((_ initial: LibraryPaper, _ whiteboard: Bool, _ title: String, _ confirm: String,
                              _ done: @escaping (LibraryPaper) -> Void) -> AnyView)?

    /// Disegna il motivo del foglio (Templates.draw) in un rettangolo di `size` unità pagina, origine in alto a sinistra.
    static var drawTemplate: ((_ ctx: CGContext, _ template: Int32, _ size: CGSize, _ paper: ARGB) -> Void)?

    /// Nome di un modello di foglio (Templates.name).
    static var templateName: ((Int32) -> String)?

    /// Colori della carta (Templates.PAPERS) e loro nomi.
    static var papers: [(ARGB, String)] = [
        (0xFFFFFFFF, "Bianca"), (0xFFFBF7EC, "Avorio"), (0xFFFFF6C7, "Gialla"), (0xFFEAF3FB, "Azzurra"),
        (0xFFFCEEF0, "Rosa"), (0xFFEAF6EE, "Menta"), (0xFFEFEFEF, "Grigia"), (0xFFE3D3B5, "Kraft"),
        (0xFF2E4A3B, "Lavagna verde"), (0xFF25282C, "Lavagna nera"), (0xFF1C2333, "Notte"),
        (0xFF3B2B2B, "Lavagna bordeaux"), (0xFF1F3A55, "Lavagna blu"), (0xFF3B4146, "Ardesia"),
    ]

    /// Ricerca nella scrittura a mano e nel testo digitato: riceve la nota e la ricerca già normalizzata
    /// (minuscole, senza accenti, spazi compattati) e restituisce l'estratto da mostrare, oppure nil.
    /// Per ora la libreria cerca solo nei titoli.
    static var contentMatch: ((_ note: Note, _ foldedQuery: String) -> String?)?

    /// Schermata dell'assistente di studio (nascosta finché è nil).
    static var studyView: (() -> AnyView)?

    /// Sezione «Google Drive» delle impostazioni (nascosta finché è nil); `notesChanged` ricarica la libreria
    /// dopo un ripristino.
    static var driveSettings: ((_ notesChanged: @escaping () -> Void) -> AnyView)?

    /// L'editor è stato chiuso (per il backup automatico su Drive dopo una modifica).
    static var editorClosed: (() -> Void)?

    /// Nome di un modello: dal Paper se c'è, altrimenti dalla tabella di Templates.name.
    static func name(of t: Int32) -> String {
        if let f = templateName { return f(t) }
        return fallbackTemplateNames[t] ?? "?"
    }

    static let fallbackTemplateNames: [Int32: String] = {
        typealias T = TemplateID
        return [
            T.blank: "Bianca", T.lines: "Righe", T.narrow: "Righe strette", T.wide: "Righe larghe",
            T.margin: "Righe con margine", T.grid4: "Quadretti 4 mm", T.grid5: "Quadretti 5 mm", T.grid10: "Quadretti 1 cm",
            T.dots: "Puntini", T.dotsBig: "Puntini larghi", T.milli: "Millimetrata", T.iso: "Isometrica",
            T.cornell: "Cornell", T.school1: "Quaderno di 1ª", T.school2: "Quaderno di 2ª", T.school3: "Quaderno di 3ª-5ª",
            T.music: "Pentagramma", T.calligraphy: "Calligrafia", T.todo: "Lista cose da fare", T.planner: "Planner settimanale",
            T.lines7: "Righe 7 mm", T.college: "Righe universitarie", T.grid2: "Quadretti 2 mm", T.grid7: "Quadretti 7 mm",
            T.math: "Quadretti con margine", T.dots3: "Puntini 3 mm", T.engineer: "Carta ingegneristica", T.hex: "Esagonale",
            T.polar: "Polare", T.axes: "Assi cartesiani", T.twoCol: "Doppia colonna", T.musicClef: "Pentagramma con chiave",
            T.tab: "Tablatura chitarra", T.letter: "Carta da lettera", T.diary: "Diario", T.meeting: "Verbale riunione",
            T.day: "Planner giornaliero", T.weekV: "Settimana in colonne", T.month: "Calendario mensile",
            T.habit: "Habit tracker", T.budget: "Tabella spese", T.shopping: "Lista della spesa", T.checklist: "Checklist",
            T.storyboard: "Storyboard", T.comic: "Fumetto", T.flashcard: "Flashcard", T.bullet: "Bullet journal",
            T.timetable: "Orario scolastico", T.mindmap: "Mappa concettuale", T.schoolColor: "Righe colorate (1ª)",
            T.fairCopy: "Bella copia", T.boardGrid: "Griglia leggera", T.isoDots: "Puntini isometrici",
            T.staffTab: "Pentagramma e tablatura", T.comicStrip: "Strisce a fumetti", T.sketch: "Schizzo con didascalia",
        ]
    }()
}

/// Scelta del foglio di ripiego, usata finché la cartella Paper non collega il suo PaperPicker.
struct FallbackPaperPicker: View {
    @Binding var choice: LibraryPaper
    var whiteboard: Bool

    private var templates: [Int32] {
        let base: [Int32] = [TemplateID.blank, TemplateID.lines, TemplateID.narrow, TemplateID.wide, TemplateID.margin,
                             TemplateID.grid5, TemplateID.grid10, TemplateID.dots, TemplateID.dotsBig, TemplateID.milli]
        return base
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Modello").font(.tMedium(12)).foregroundColor(LC.muted)
            Picker("Modello", selection: $choice.template) {
                ForEach(templates, id: \.self) { t in Text(LibraryHooks.name(of: t)).tag(t) }
            }
            .pickerStyle(.menu)
            Text("Carta").font(.tMedium(12)).foregroundColor(LC.muted)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 7), spacing: 8) {
                ForEach(LibraryHooks.papers, id: \.0) { p in
                    Circle().fill(Color(argb: p.0))
                        .overlay(Circle().strokeBorder(choice.paper == p.0 ? LC.accent : LC.line, lineWidth: choice.paper == p.0 ? 3 : 1))
                        .frame(width: 32, height: 32)
                        .onTapGesture { choice.paper = p.0 }
                        .accessibilityLabel(p.1)
                }
            }
            if !whiteboard {
                Text("Formato").font(.tMedium(12)).foregroundColor(LC.muted)
                Picker("Formato", selection: $choice.sizeIndex) {
                    ForEach(0..<Page.sizeNames.count, id: \.self) { i in Text(Page.sizeNames[i]).tag(i) }
                }
                .pickerStyle(.menu)
            }
        }
    }
}
