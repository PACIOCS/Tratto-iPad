import SwiftUI
import UIKit

// Menu a comparsa dell'editor (showMoreMenu, showShareMenu, showInsertMenu, showPalette, showWidthSlider,
// showStylePicker, showRestyleMenu, showArrangeMenu, showRecordingList di EditorActivity).

// MARK: - Colori

/// Tavolozza completa (80 colori) più il colore personalizzato con tonalità, saturazione e luminosità.
struct PaletteMenu: View {
    @ObservedObject var model: EditorModel
    let current: ARGB
    let pick: (ARGB) -> Void
    @State private var hue: Double = 0
    @State private var sat: Double = 0
    @State private var bri: Double = 0
    @State private var ready = false

    var body: some View {
        MenuBox(width: 352) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Colori").font(.tMedium(12)).foregroundColor(LC.muted).padding(.vertical, 8)
                ColorGrid(selected: Binding(get: { current }, set: { c in close(c) }), maxWidth: 320)
                Text("Personalizzato").font(.tMedium(12)).foregroundColor(LC.muted).padding(.top, 16).padding(.bottom, 8)
                slider("Tonalità", $hue, 0...360)
                slider("Saturazione", $sat, 0...1)
                slider("Luminosità", $bri, 0...1)
                RoundedRectangle(cornerRadius: 8).fill(Color(argb: custom)).frame(height: 24).padding(.vertical, 8)
                OptChip(label: "Usa questo colore", on: true) { close(custom) }
            }
            .padding(12)
        }
        .onAppear {
            guard !ready else { return }
            ready = true
            var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            UIColor(argb: current).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
            hue = Double(h) * 360; sat = Double(s); bri = Double(b)
        }
    }

    private var custom: ARGB {
        0xFF000000 | (UIColor(hue: CGFloat(hue / 360), saturation: CGFloat(sat), brightness: CGFloat(bri), alpha: 1).argb & 0xFFFFFF)
    }

    private func slider(_ t: String, _ v: Binding<Double>, _ r: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(t).font(.t(12)).foregroundColor(LC.muted)
            Slider(value: v, in: r).tint(LC.accent)
        }
    }

    private func close(_ c: ARGB) {
        model.pop = nil
        pick(c)
    }
}

/// Spessore di uno dei tre pallini (showWidthSlider).
struct WidthMenu: View {
    @ObservedObject var model: EditorModel
    let index: Int

    var body: some View {
        let pen = model.canvas.tool != .highlighter
        let ws = pen ? model.penWidths : model.hlWidths
        let w = index < ws.count ? ws[index] : 3
        VStack(alignment: .leading, spacing: 8) {
            Text(pen ? "Spessore penna" : "Spessore evidenziatore").font(.tMedium(12)).foregroundColor(LC.muted)
            Text(String(format: "%.1f", locale: Locale(identifier: "it_IT"), Double(w))).font(.t(16)).foregroundColor(LC.ink)
            Slider(value: Binding(get: { Double(w) }, set: { v in
                let nw = max(0.5, (CGFloat(v) * 10).rounded() / 10)
                if pen { model.penWidths[index] = nw } else { model.hlWidths[index] = nw }
                model.setWidth(nw)
            }), in: 0.5...(pen ? 30 : 60)).tint(LC.accent).frame(width: 280)
        }
        .padding(16)
        .trattoSheetBackground(LC.surface)
    }
}

/// Tipo di tratto: le 10 penne con anteprima (showStylePicker).
struct StylePickerMenu: View {
    @ObservedObject var model: EditorModel

    var body: some View {
        MenuBox(width: 288) {
            MenuHeading("Tipo di tratto")
            LazyVGrid(columns: [GridItem(.fixed(124), spacing: 8), GridItem(.fixed(124), spacing: 8)], spacing: 8) {
                ForEach(0..<Stroke.Style.names.count, id: \.self) { st in
                    cell(UInt8(st))
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
        }
    }

    private func cell(_ st: UInt8) -> some View {
        let sel = model.canvas.penStyle == st
        return Button {
            model.pop = nil
            model.setPenStyle(st)
        } label: {
            ZStack(alignment: .bottomLeading) {
                StrokeSample(style: st, color: st == Stroke.Style.neon ? 0xFF00B8D4 : model.uiInk(model.canvas.penColor))
                    .padding(.horizontal, 6).padding(.top, 2).padding(.bottom, 14)
                Text(Stroke.Style.names[Int(st)]).font(.t(12)).foregroundColor(sel ? LC.accent : LC.muted)
                    .padding(.leading, 12).padding(.bottom, 6)
            }
            .frame(width: 124, height: 52)
            .background(RoundedRectangle(cornerRadius: 10).fill(sel ? LC.accentSoft : LC.surface))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(sel ? Color.clear : LC.line, lineWidth: 1))
        }
        .buttonStyle(PressStyle(radius: 10))
        .accessibilityLabel(Stroke.Style.names[Int(st)])
        .accessibilityAddTraits(sel ? .isSelected : [])
    }
}

// MARK: - Inserisci

struct InsertMenu: View {
    @ObservedObject var model: EditorModel

    var body: some View {
        MenuBox(width: 300) {
            MenuRow(icon: "image", title: "Immagine dalla galleria") { model.pop = nil; model.photoPicker = true }
            if CameraPicker.isAvailable {
                MenuRow(icon: "image", title: "Scatta una foto") { model.pop = nil; model.sheet = .camera }
            }
            if DocumentScanner.isAvailable {
                MenuRow(icon: "scan", title: "Scansiona documento", sub: "Con la fotocamera, raddrizzato in automatico") {
                    model.pop = nil; model.sheet = .scan
                }
            }
        }
    }
}

// MARK: - Condividi

struct ShareMenu: View {
    @ObservedObject var model: EditorModel

    var body: some View {
        MenuBox(width: 300) {
            MenuHeading("Condividi")
            MenuRow(icon: "share", title: "Condividi come PDF") { model.pop = nil; later { model.sharePDF() } }
            MenuRow(icon: "pdf", title: "Salva PDF in…") { model.pop = nil; later { model.savePDFAs() } }
            MenuRow(icon: "image", title: model.isWhiteboard ? "Condividi come immagine" : "Condividi pagina come immagine") {
                model.pop = nil; later { model.sharePageImage() }
            }
            if !(model.note?.recordings.isEmpty ?? true) {
                MenuRow(icon: "mic", title: "Condividi registrazione audio") { model.pop = nil; later { model.shareAudio() } }
            }
        }
    }
}

/// Dopo la chiusura del menu (non si può presentare un altro controller mentre il popover si chiude).
@MainActor
func later(_ f: @escaping () -> Void) {
    Task { @MainActor in
        try? await Task.sleep(nanoseconds: 350_000_000)
        f()
    }
}

// MARK: - Altre funzioni (tre pallini)

struct MoreMenu: View {
    @ObservedObject var model: EditorModel
    let compact: Bool
    let canOpenSide: Bool

    var body: some View {
        let c = model.canvas
        let wb = model.isWhiteboard
        let note = model.note
        MenuBox(width: 340) {
            MenuRow(icon: "text", title: "Rinomina", sub: note?.title) { model.pop = nil; model.startRename() }
            if EditorHooks.studyView != nil {
                MenuDivider()
                MenuHeading("Studio")
                MenuRow(icon: "checklist", title: "Assistente di studio", sub: "Riassunti, flashcard, quiz e domande sulla nota") {
                    model.pop = nil
                    model.text.commit()
                    model.saveNow()
                    later { model.sheet = .study }
                }
            }
            MenuDivider()
            MenuHeading("Registrazione")
            let rec = model.audio.isRecording
            MenuRow(icon: rec ? "stop" : "mic", title: rec ? "Ferma la registrazione" : "Registra audio",
                    sub: rec ? nil : "L'audio resta legato a quello che scrivi", color: rec ? LC.danger : LC.ink) {
                model.pop = nil; model.toggleRecording()
            }
            if !(note?.recordings.isEmpty ?? true) || model.playerOpen {
                let n = note?.recordings.count ?? 0
                MenuRow(icon: "play", title: model.playerOpen ? "Chiudi il riascolto" : "Riascolta",
                        sub: n == 1 ? "1 registrazione" : "\(n) registrazioni", on: model.playerOpen) {
                    model.pop = nil; model.togglePlayer()
                }
            }
            MenuDivider()
            MenuHeading(wb ? "Lavagna" : "Pagina")
            if !wb {
                MenuRow(icon: "pages", title: "Pagine", sub: "Vai, aggiungi, sposta o elimina") {
                    model.pop = nil; model.text.commit(); later { model.sheet = .pages }
                }
            }
            MenuRow(icon: "paper", title: "Carta e modello") { model.pop = nil; model.text.commit(); later { model.sheet = .paper } }
            MenuRow(icon: "zoom", title: "Finestra di zoom", sub: "Scrivi in grande in un riquadro in basso", on: model.zoomOpen) {
                model.pop = nil; model.toggleZoom()
            }
            if !wb {
                MenuSwitch(title: "Scorrimento orizzontale", on: note?.horizontal == true) { model.setHorizontal($0) }
            }
            MenuDivider()
            MenuHeading("Dito e penna")
            let fm = EditorModel.fingerModeValue
            let titles = ["Automatico", "Il dito disegna", "Solo penna"]
            let subs = ["Il dito disegna finché non usi la penna", "Dito e penna scrivono allo stesso modo", "Il dito scorre e fa lo zoom"]
            let icons = ["hand", "pen", "pen"]
            ForEach(0..<3, id: \.self) { i in
                MenuRow(icon: icons[i], title: titles[i], sub: subs[i], on: fm == i) { model.pop = nil; model.setFingerMode(i) }
            }
            MenuSwitch(title: "Sensibilità alla pressione", on: c.pressureOn) { on in
                c.pressureOn = on; Settings.pressure = on; model.bump()
            }
            MenuDivider()
            MenuHeading("Modifica")
            MenuRow(icon: "paste", title: "Incolla") {
                model.pop = nil
                if CanvasView.hasClipboard { model.selectTool(.lasso); c.paste() } else { model.showToast("Appunti vuoti") }
            }
            MenuRow(icon: "lasso", title: wb ? "Seleziona tutto" : "Seleziona tutta la pagina") {
                model.pop = nil; model.selectTool(.lasso); c.selectAllOnPage()
            }
            MenuRow(icon: "search", title: "Mostra tutti gli appunti") { model.pop = nil; c.showAllContent() }
            MenuRow(icon: "zoom", title: wb ? "Riporta lo zoom al 100%" : "Adatta alla larghezza") { model.pop = nil; c.zoomReset() }
            MenuDivider()
            if canOpenSide {
                MenuRow(icon: "duplicate", title: "Apri un'altra nota affiancata") { model.pop = nil; later { model.sheet = .sidePicker } }
            }
            MenuRow(icon: "settings", title: "Impostazioni") { model.pop = nil; model.text.commit(); later { model.sheet = .settings } }
            Text("Due dita: annulla · Tre dita: ripeti · Pizzica: zoom · Doppio tocco o squeeze della Pencil: gomma o tavolozza")
                .font(.t(12)).foregroundColor(LC.faint)
                .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 4)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Selezione

/// Azioni della selezione del lazo: vanno a capo sugli schermi stretti, così si vedono tutte.
struct LassoBar: View {
    @ObservedObject var model: EditorModel
    let maxWidth: CGFloat

    var body: some View {
        let c = model.canvas
        FlowLayout(maxLength: maxWidth) {
            action("In testo") { model.convertSelectionToText() }
            action("Taglia") { c.cutSelection() }
            action("Copia") { c.copySelection(); model.showToast("Copiato") }
            action("Duplica") { c.duplicateSelection() }
            action("Colore") { model.pop = .selColor }
                .popover(isPresented: model.popBinding(.selColor)) {
                    PaletteMenu(model: model, current: c.selectedStrokes.first?.color ?? c.penColor) { col in
                        c.recolorSelection(col)
                    }.compactPopover()
                }
            action("Stile") { model.pop = .restyle }
                .popover(isPresented: model.popBinding(.restyle)) { RestyleMenu(model: model).compactPopover() }
            action("Ordina") { model.pop = .arrange }
                .popover(isPresented: model.popBinding(.arrange)) { ArrangeMenu(model: model).compactPopover() }
            action("Elimina", danger: true) { c.deleteSelection() }
        }
        .padding(.horizontal, 4).padding(.vertical, 2)
        .trattoGlass(.rounded(20), interactive: true, lift: .high)
        .fixedSize()
    }

    private func action(_ label: String, danger: Bool = false, _ f: @escaping () -> Void) -> some View {
        Button(action: f) {
            Text(label).font(.t(14)).foregroundColor(danger ? LC.danger : LC.ink)
                .padding(.horizontal, 12).frame(height: 36).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(radius: 10))
    }
}

struct RestyleMenu: View {
    @ObservedObject var model: EditorModel
    var body: some View {
        MenuBox(width: 260) {
            MenuHeading("Cambia il tipo di penna")
            ForEach(0..<Stroke.Style.names.count, id: \.self) { i in
                MenuRow(icon: "pen", title: Stroke.Style.names[i]) { model.pop = nil; model.canvas.restyleSelection(UInt8(i)) }
            }
        }
    }
}

struct ArrangeMenu: View {
    @ObservedObject var model: EditorModel
    var body: some View {
        MenuBox(width: 260) {
            MenuRow(icon: "bring_front", title: "Porta in primo piano") { model.pop = nil; model.canvas.arrangeSelection(front: true) }
            MenuRow(icon: "send_back", title: "Porta sullo sfondo") { model.pop = nil; model.canvas.arrangeSelection(front: false) }
        }
    }
}

// MARK: - Registrazioni

struct RecordingsMenu: View {
    @ObservedObject var model: EditorModel
    @ObservedObject var audio: AudioController

    var body: some View {
        let f: DateFormatter = {
            let f = DateFormatter()
            f.locale = Locale(identifier: "it_IT")
            f.dateFormat = "d MMM, HH:mm"
            return f
        }()
        MenuBox(width: 320) {
            MenuHeading("Registrazioni")
            ForEach(Array((model.note?.recordings ?? []).enumerated()), id: \.offset) { i, r in
                MenuRow(icon: "mic", title: "Registrazione \(i + 1)",
                        sub: timeString(r.durationMs) + " · " + f.string(from: Date(timeIntervalSince1970: Double(r.created) / 1000)),
                        on: audio.playing?.id == r.id) {
                    model.pop = nil; model.loadRecording(r)
                }
            }
            MenuDivider()
            MenuRow(icon: "trash", title: "Elimina la registrazione corrente", color: LC.danger) {
                model.pop = nil
                model.confirm("Eliminare la registrazione?", "L'audio verrà eliminato; l'inchiostro resta.", "Elimina") {
                    model.deleteCurrentRecording()
                }
            }
        }
    }
}
