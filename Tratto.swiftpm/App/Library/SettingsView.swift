import SwiftUI

/// Schermata delle impostazioni (SettingsActivity): sezioni con schede, righe con titolo, descrizione e controllo.
/// I valori stanno in UserDefaults con le chiavi di Settings (le stesse di Android).
struct SettingsView: View {
    @ObservedObject var model: LibraryModel
    @Environment(\.dismiss) private var dismiss

    @AppStorage("theme") private var theme = 0
    @AppStorage("darkPages") private var darkPages = true
    @AppStorage("lowLatency") private var lowLatency = true
    @AppStorage("palmRejection") private var palmRejection = true
    @AppStorage("fingerDraw") private var fingerDraw = UIDevice.current.userInterfaceIdiom == .phone
    @AppStorage("pencilDoubleTap") private var pencilDoubleTap = Settings.tapSystem
    @AppStorage("pencilSqueeze") private var pencilSqueeze = Settings.squeezePalette
    @AppStorage("hoverCursor") private var hoverCursor = true
    @AppStorage("pressure") private var pressure = true
    @AppStorage("pressureCurve") private var pressureCurve = Settings.curveNormal
    @AppStorage("smoothing") private var smoothing = 30
    @AppStorage("eraserReturns") private var eraserReturns = false
    @AppStorage("haptics") private var haptics = true
    @AppStorage("shapeAuto") private var shapeAuto = false
    @AppStorage("shapeHoldMs") private var shapeHoldMs = 600
    @AppStorage("gestureUndo") private var gestureUndo = true
    @AppStorage("showNoteTitle") private var showNoteTitle = true
    @AppStorage("noteName") private var noteName = Settings.noteNameDefault
    @AppStorage("defaultTemplate") private var defaultTemplate = Int(TemplateID.lines)
    @AppStorage("quickNew") private var quickNew = false
    @AppStorage("autoAddPages") private var autoAddPages = true
    @AppStorage("defaultHorizontal") private var defaultHorizontal = false
    @AppStorage("audioQuality") private var audioQuality = Settings.qualityMedium
    @AppStorage("keepScreenOn") private var keepScreenOn = true
    @AppStorage("playbackFollow") private var playbackFollow = true
    @AppStorage("inkLanguage") private var inkLanguage = "it"
    @AppStorage("indexing") private var indexing = true

    @State private var number: NumberSpec?
    @State private var editName = false
    @State private var pickModel = false

    static let themes = ["Automatico", "Chiaro", "Scuro"]
    static let curves = ["Morbida", "Normale", "Decisa"]
    static let quality = ["Bassa · 64 kbps", "Media · 128 kbps", "Alta · 192 kbps"]
    static let langNames = ["Italiano", "English", "Español", "Français", "Deutsch", "Português"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) { sections }
                    .frame(maxWidth: 720)
                    .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 32)
                    .frame(maxWidth: .infinity)
            }
            .background(LC.bg)
            .navigationTitle("Impostazioni")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(LC.bar, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    IconButtonView(icon: "back", label: "Indietro") { dismiss() }
                }
            }
            .sheet(item: $number) { n in NumberSheet(spec: n).presentationDetents([.medium]) }
            .sheet(isPresented: $editName) { NoteNameSheet(noteName: $noteName) }
            .sheet(isPresented: $pickModel) { DefaultPaperSheet(onSave: { defaultTemplate = Int(Settings.defaultTemplate) }) }
        }
        .onChange(of: theme) { v in applyThemePref(v) }
    }

    @ViewBuilder
    private var sections: some View {
        // per primo: rivedere le note di ogni versione (la finestra all'avvio compare una volta sola)
        SettingsSection("Novità", first: true) {
            NavigationLink { PatchNotesList() } label: {
                SettingsRow(title: "Note della patch", summary: "Cosa è cambiato in ogni versione di Tratto",
                            value: WhatsNew.versionName, chevron: true)
            }
            .buttonStyle(PressStyle(radius: 0))
        }

        SettingsSection("Aspetto") {
            ChoiceRow(title: "Tema", items: Self.themes, value: $theme)
            Divider2()
            ToggleRow(title: "Pagine scure in modalità scura", summary: "Inverte i colori di fogli e inchiostro, mantenendo le tinte", on: $darkPages)
        }

        SettingsSection("Penna e scrittura") {
            ToggleRow(title: "Inchiostro immediato", summary: "Il tratto compare subito sotto la punta. Spegnilo solo se sul tuo dispositivo vedi tratti strani mentre scrivi", on: $lowLatency)
            Divider2()
            ToggleRow(title: "Rifiuto del palmo", summary: "Ignora la mano appoggiata mentre usi la penna", on: $palmRejection)
            Divider2()
            ToggleRow(title: "Scrivi col dito", summary: "Il dito scrive anche quando usi la Apple Pencil. Spento, con la Pencil il dito scorre e zooma soltanto", on: $fingerDraw)
            Divider2()
            ChoiceRow(title: "Doppio tocco della Pencil", summary: "Apple Pencil 2ª generazione e Pencil Pro", items: Settings.tapNames, value: $pencilDoubleTap)
            Divider2()
            ChoiceRow(title: "Azione della squeeze (Pencil Pro)", summary: "Cosa succede stringendo la Pencil Pro", items: Settings.squeezeNames, value: $pencilSqueeze)
            Divider2()
            ToggleRow(title: "Anteprima della punta", summary: "Con la Pencil sopra lo schermo mostra dove e con che colore scriverai", on: $hoverCursor)
            Divider2()
            ToggleRow(title: "Sensibilità alla pressione", summary: "Lo spessore del tratto segue la forza sulla penna", on: $pressure)
            Divider2()
            ChoiceRow(title: "Risposta alla pressione", items: Self.curves, value: $pressureCurve).disabled(!pressure).opacity(pressure ? 1 : 0.4)
            Divider2()
            Button {
                number = NumberSpec(title: "Stabilizzazione del tratto", min: 0, max: 100, step: 1, value: $smoothing) { $0 == 0 ? "Nessuna" : "\($0)%" }
            } label: {
                SettingsRow(title: "Stabilizzazione del tratto", summary: "Rende più morbide le linee incerte",
                            value: smoothing == 0 ? "Nessuna" : "\(smoothing)%", chevron: true)
            }
            .buttonStyle(PressStyle(radius: 0))
            Divider2()
            ToggleRow(title: "Torna alla penna dopo aver cancellato", summary: "Dopo un tratto con la gomma riprende lo strumento precedente", on: $eraserReturns)
            Divider2()
            ToggleRow(title: "Vibrazione", summary: "Un leggero riscontro su gesti e azioni", on: $haptics)
        }

        SettingsSection("Forme") {
            ToggleRow(title: "Riconoscimento automatico", summary: "Tieni ferma la penna alla fine del tratto per ottenere una forma pulita", on: $shapeAuto)
            Divider2()
            Button {
                number = NumberSpec(title: "Tempo di attesa", min: Settings.shapeHoldMin, max: Settings.shapeHoldMax, step: 50, value: $shapeHoldMs) { "\($0) ms" }
            } label: {
                SettingsRow(title: "Tempo di attesa", summary: "Quanto tenere ferma la penna prima che la forma venga riconosciuta",
                            value: "\(shapeHoldMs) ms", chevron: true)
            }
            .buttonStyle(PressStyle(radius: 0))
        }

        SettingsSection("Gesti") {
            ToggleRow(title: "Due dita per annullare, tre per ripetere", summary: "Basta un tocco veloce sullo schermo", on: $gestureUndo)
        }

        SettingsSection("Pagine") {
            ToggleRow(title: "Nome della nota in cima", summary: "Mostra il nome sopra la prima pagina; toccandolo si rinomina la nota", on: $showNoteTitle)
            Divider2()
            Button { editName = true } label: {
                SettingsRow(title: "Nome delle nuove note", summary: Settings.formatNoteName(noteName, folder: "Matematica"), chevron: true)
            }
            .buttonStyle(PressStyle(radius: 0))
            Divider2()
            Button { pickModel = true } label: {
                SettingsRow(title: "Modello predefinito", summary: "Il foglio proposto per le nuove note",
                            value: LibraryHooks.name(of: Int32(truncatingIfNeeded: defaultTemplate)), chevron: true)
            }
            .buttonStyle(PressStyle(radius: 0))
            Divider2()
            ToggleRow(title: "Apertura rapida", summary: "Le nuove note si aprono subito con il modello predefinito, senza scegliere", on: $quickNew)
            Divider2()
            ToggleRow(title: "Aggiungi pagine automaticamente", summary: "Una nuova pagina quando scrivi in fondo all'ultima", on: $autoAddPages)
            Divider2()
            ToggleRow(title: "Scorrimento orizzontale per le nuove note", summary: "Pagine affiancate invece che una sotto l'altra", on: $defaultHorizontal)
        }

        SettingsSection("Registrazioni audio") {
            ChoiceRow(title: "Qualità", summary: "Una qualità più alta occupa più spazio", items: Self.quality, value: $audioQuality)
            Divider2()
            ToggleRow(title: "Schermo sempre acceso durante la registrazione", summary: nil, on: $keepScreenOn)
            Divider2()
            ToggleRow(title: "Segui l'inchiostro durante la riproduzione", summary: "Mostra la pagina che si sta riascoltando", on: $playbackFollow)
        }

        SettingsSection("Riconoscimento della scrittura") {
            ChoiceRow(title: "Lingua", items: Self.langNames, value: Binding(
                get: { Settings.inkLanguages.firstIndex(of: inkLanguage) ?? 0 },
                set: { inkLanguage = Settings.inkLanguages[$0] }))
            Divider2()
            ToggleRow(title: "Indicizza la scrittura per la ricerca", summary: "Trova le note anche da quello che hai scritto a mano", on: $indexing)
        }

        // Google Drive (cartella Cloud), dove lo mette Android: prima di «Informazioni»
        if let drive = LibraryHooks.driveSettings { drive { model.reload() } }

        SettingsSection("Informazioni") {
            SettingsRow(title: "Versione", value: WhatsNew.versionName)
        }

        SettingsSection("Crediti") {
            SettingsRow(title: "Ideata e sviluppata da", summary: "App gratuita e open source", value: "PACIOCS")
            Divider2()
            LinkRow(title: "Sito dell'autore", summary: "paciocs.dev", url: "https://paciocs.dev")
            Divider2()
            LinkRow(title: "Codice sorgente", summary: "github.com/PACIOCS/Tratto", url: "https://github.com/PACIOCS/Tratto")
            Divider2()
            LinkRow(title: "Segnala un problema o chiedi una funzione", summary: "Apri una segnalazione su GitHub", url: "https://github.com/PACIOCS/Tratto/issues")
            Divider2()
            SettingsRow(title: "Licenza", summary: "Puoi usarla, modificarla e condividerla liberamente", value: "MIT")
        }

        Text("Tratto · appunti a mano · fatto da PACIOCS")
            .font(.t(12)).foregroundColor(LC.faint)
            .frame(maxWidth: .infinity).padding(.top, 20)
    }
}

// MARK: - Mattoni

/// Titolo di sezione e scheda con bordo.
struct SettingsSection<Content: View>: View {
    let title: String
    var first = false
    @ViewBuilder var content: () -> Content

    init(_ title: String, first: Bool = false, @ViewBuilder content: @escaping () -> Content) {
        self.title = title; self.first = first; self.content = content
    }

    var body: some View {
        Text(title).font(.tMedium(14)).foregroundColor(LC.muted)
            .padding(.horizontal, 16).padding(.top, first ? 16 : 24).padding(.bottom, 8)
        VStack(spacing: 0) { content() }
            .background(RoundedRectangle(cornerRadius: 12).fill(LC.surface))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(LC.line, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

/// Separatore tra le righe (rientrato di 16).
struct Divider2: View {
    var body: some View { Hairline().padding(.leading, 16) }
}

/// Riga: titolo, descrizione facoltativa, valore e chevron a destra.
struct SettingsRow<Control: View>: View {
    let title: String
    var summary: String?
    var value: String?
    var chevron = false
    @ViewBuilder var control: () -> Control

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.t(16)).foregroundColor(LC.ink).multilineTextAlignment(.leading)
                if let summary {
                    Text(summary).font(.t(14)).foregroundColor(LC.muted).multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 16)
            HStack(spacing: 4) {
                if let value { Text(value).font(.t(14)).foregroundColor(LC.muted).lineLimit(1).frame(maxWidth: 200, alignment: .trailing) }
                control()
                if chevron { IconView("chevron_right", size: 20, color: LC.muted) }
            }
        }
        .padding(.leading, 16).padding(.trailing, 12).padding(.vertical, 12)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
    }
}

extension SettingsRow where Control == EmptyView {
    init(title: String, summary: String? = nil, value: String? = nil, chevron: Bool = false) {
        self.init(title: title, summary: summary, value: value, chevron: chevron) { EmptyView() }
    }
}

struct ToggleRow: View {
    let title: String
    var summary: String?
    @Binding var on: Bool

    var body: some View {
        Button { on.toggle() } label: {
            SettingsRow(title: title, summary: summary) {
                Toggle("", isOn: $on).labelsHidden().tint(LC.accent).allowsHitTesting(false)
            }
        }
        .buttonStyle(PressStyle(radius: 0))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(on ? "Attivo" : "Disattivo")
        .accessibilityAddTraits(.isButton)
    }
}

/// Scelta singola: il valore a destra, il menu con le opzioni al tocco.
struct ChoiceRow: View {
    let title: String
    var summary: String?
    let items: [String]
    @Binding var value: Int

    var body: some View {
        Menu {
            Picker(title, selection: $value) {
                ForEach(items.indices, id: \.self) { i in Text(items[i]).tag(i) }
            }
        } label: {
            SettingsRow(title: title, summary: summary, value: items[max(0, min(items.count - 1, value))], chevron: true)
        }
        .buttonStyle(PressStyle(radius: 0))
    }
}

struct LinkRow: View {
    let title: String
    let summary: String
    let url: String
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button { if let u = URL(string: url) { openURL(u) } } label: {
            SettingsRow(title: title, summary: summary, chevron: true)
        }
        .buttonStyle(PressStyle(radius: 0))
    }
}

/// Valore numerico con cursore (number() di SettingsActivity).
struct NumberSpec: Identifiable {
    let id = UUID()
    let title: String
    let min: Int, max: Int, step: Int
    let value: Binding<Int>
    let format: (Int) -> String
}

struct NumberSheet: View {
    let spec: NumberSpec
    @State private var v: Double = 0

    var body: some View {
        DialogFrame(title: spec.title, okLabel: "Fatto", onOK: { spec.value.wrappedValue = Int(v) }) {
            VStack(spacing: 12) {
                Text(spec.format(Int(v))).font(.tMedium(24)).foregroundColor(LC.ink).frame(maxWidth: .infinity)
                Slider(value: $v, in: Double(spec.min)...Double(spec.max), step: Double(spec.step)).tint(LC.accent)
                HStack {
                    Text(spec.format(spec.min)).font(.t(12)).foregroundColor(LC.muted)
                    Spacer()
                    Text(spec.format(spec.max)).font(.t(12)).foregroundColor(LC.muted)
                }
                .padding(.horizontal, 4)
            }
            .padding(.top, 12)
        }
        .onAppear { v = Double(spec.value.wrappedValue) }
    }
}

/// Modello del nome delle nuove note, con anteprima e segnaposti da toccare.
struct NoteNameSheet: View {
    @Binding var noteName: String
    @State private var text = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    TextField("Nota {data}", text: $text)
                        .font(.t(16)).autocorrectionDisabled().textInputAutocapitalization(.never)
                        .padding(.vertical, 10)
                        .overlay(alignment: .bottom) { Rectangle().fill(LC.accent).frame(height: 2) }
                    Text("Esempio: " + Settings.formatNoteName(text, folder: "Matematica"))
                        .font(.t(14)).foregroundColor(LC.muted).padding(.horizontal, 4).padding(.top, 8).padding(.bottom, 12)
                    Text("Tocca per inserire. Valgono anche i nomi inglesi, come {date} e {time}.")
                        .font(.t(12)).foregroundColor(LC.muted).padding(.horizontal, 4).padding(.bottom, 8)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .leading),
                                             count: sizeClass == .regular ? 2 : 1), alignment: .leading, spacing: 8) {
                        ForEach(Settings.nameTags, id: \.it) { t in
                            Button { text += t.it } label: {
                                HStack(spacing: 8) {
                                    Text(t.it).font(.t(14)).foregroundColor(LC.ink)
                                    Text(t.example).font(.t(14)).foregroundColor(LC.muted).lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .background(RoundedRectangle(cornerRadius: 8).fill(LC.surface))
                                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(LC.line, lineWidth: 1))
                            }
                            .buttonStyle(PressStyle(radius: 8))
                        }
                    }
                }
                .padding(.horizontal, 20).padding(.vertical, 8)
            }
            .background(LC.surface)
            .navigationTitle("Nome delle nuove note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() }.foregroundColor(LC.ink) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salva") { noteName = text.trimmingCharacters(in: .whitespaces); dismiss() }
                }
                ToolbarItem(placement: .bottomBar) {
                    Button("Predefinito") { noteName = Settings.noteNameDefault; dismiss() }.foregroundColor(LC.ink)
                }
            }
        }
        .onAppear { text = Settings.noteName }
    }
}

/// Modello, carta e formato con cui si aprono le nuove note.
struct DefaultPaperSheet: View {
    var onSave: () -> Void

    var body: some View {
        PaperDialog(title: "Modello predefinito", confirm: "Usa questo",
                    initial: LibraryPaper(template: Settings.defaultTemplate, paper: Settings.defaultPaper, sizeIndex: Settings.defaultSize),
                    whiteboard: false) { c in
            Settings.setDefaultPaper(template: c.template, paper: c.paper, size: c.sizeIndex)
            onSave()
        }
    }
}
