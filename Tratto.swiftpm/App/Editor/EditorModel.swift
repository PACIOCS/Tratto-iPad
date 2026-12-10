import SwiftUI
import UIKit

/// Punti d'aggancio dell'editor verso le altre parti dell'app (come LibraryHooks).
@MainActor
enum EditorHooks {
    /// Assistente di studio sulla nota e sulla pagina correnti (voce nascosta finché è nil).
    static var studyView: ((_ noteID: String, _ page: Int) -> AnyView)?
}

/// Stato che cambia spesso (scorrimento, zoom, selezione): lo osservano solo i pezzi che lo mostrano.
@MainActor
final class EditorLive: ObservableObject {
    @Published var zoom = 100
    @Published var page = 0
    @Published var total = 1
    @Published var hasSelection = false
    @Published var selRect: CGRect = .null
}

/// Aggiornamenti della barra di formattazione del testo (selezione, stili).
@MainActor
final class TextBarState: ObservableObject {
    @Published var rev = 0
}

/// Menu a comparsa dell'editor (uno alla volta).
enum EditorPop: Hashable {
    case more, share, insert, style, palette, swatch(Int), width(Int), selColor, restyle, arrange, recordings,
         textColor, textFont, textSize
}

enum EditorSheet: Identifiable {
    case paper, pages, sidePicker, camera, scan, settings, study
    var id: Int {
        switch self {
        case .paper: return 0
        case .pages: return 1
        case .sidePicker: return 2
        case .camera: return 3
        case .scan: return 4
        case .settings: return 5
        case .study: return 6
        }
    }
}

struct EditorAlert: Identifiable {
    enum Kind { case rename, confirm, recognized }
    let id = UUID()
    let kind: Kind
    var title = ""
    var message = ""
    var button = ""
    var action: (() -> Void)?
}

/// Stato e logica dell'editor (EditorActivity.java): carica e salva la nota, collega la tela e i suoi callback,
/// strumenti, colori e spessori, testo, pagine, carta, media, audio, Pencil.
@MainActor
final class EditorModel: ObservableObject {
    let noteID: String
    let canvas = CanvasView()
    let host: EditorHostView
    let live = EditorLive()
    let textBar = TextBarState()
    let audio = AudioController()
    private(set) lazy var text = TextEditController(model: self)
    private(set) var note: Note?
    private(set) var background: NoteBackground?
    let loadError: String?

    // interfaccia
    @Published var quickOpen: Bool
    @Published var optionsOpen: Bool
    @Published var dock: Int
    @Published var pop: EditorPop?
    @Published var sheet: EditorSheet?
    @Published var alert: EditorAlert?
    @Published var toast: String?
    /// Tavolozza rapida (squeeze / doppio tocco della Pencil) aperta in questo punto della tela.
    @Published var palette: CGPoint?
    @Published var zoomOpen = false
    @Published var zoomH: CGFloat
    @Published var playerOpen = false
    @Published var editing = false
    @Published var photoPicker = false
    @Published var renameText = ""
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false

    // strumenti: colori rapidi e spessori per penna / evidenziatore
    var penSwatches: [ARGB] = [0xFF1B1B1F, 0xFF1F4E9C, 0xFFC62828, 0xFF2E7D32, 0xFF6A1B9A]
    var hlSwatches: [ARGB] = [0xFFFFD54F, 0xFF81D4FA, 0xFFA5D6A7, 0xFFF48FB1, 0xFFFFAB91]
    var penWidths: [CGFloat] = [1.8, 3.2, 6]
    var hlWidths: [CGFloat] = [14, 22, 34]
    var laserColorIdx = 0
    /// Colori usati di recente (tavolozza rapida della Pencil).
    private(set) var recentColors: [ARGB] = []
    private(set) var prevTool: CanvasView.Tool = .pen
    var optionsPage = -1

    static let laserColors: [ARGB] = [0xFFFF3B30, 0xFF34C759, 0xFF007AFF, 0xFFFFCC00]
    static let eraserSizes: [CGFloat] = [6, 12, 20, 32, 48]
    static let ptPerUnit: CGFloat = 0.595
    static let chalkWhite: ARGB = 0xFFF5F5F0

    private var dirty = false
    private var saveTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var closed = false
    weak var zoomPad: ZoomPadView?
    /// Penna di prima del gesso automatico sulla lavagna (per non salvarlo come preferenza).
    private var chalkRestore: (ARGB, UInt8)?
    private var lastInverted: Bool?
    private var lastFollowPage = -1

    var pages: [Page] { note?.pages ?? [] }
    var isWhiteboard: Bool { note?.whiteboard == true }
    var tool: CanvasView.Tool { canvas.tool }

    init(noteID: String) {
        self.noteID = noteID
        host = EditorHostView(canvas: canvas)
        quickOpen = ToolPrefs.bool("quickOpen", true)
        optionsOpen = ToolPrefs.bool("optionsOpen", false)
        let phone = UIDevice.current.userInterfaceIdiom == .phone
        dock = max(0, min(DockSpot.count - 1, ToolPrefs.int("dock", phone ? DockSpot.bottom : DockSpot.top)))
        zoomH = ToolPrefs.float("zoomH", 240)
        var n: Note?
        var err: String?
        do { n = try Store.shared.load(id: noteID) } catch { err = "Impossibile aprire la nota" }
        note = n
        loadError = err
        host.model = self
        guard let n else { return }
        background = NoteBackground(note: n)
        loadToolPrefs()
        setupCanvas(n)
        selectTool(.pen)
        autoChalk()
        refreshHistory()
    }

    func bump() { objectWillChange.send() }

    // MARK: - Tela

    private func setupCanvas(_ n: Note) {
        let c = canvas
        c.drawBackground = background?.closure
        c.textGrid = { [weak self] page in
            guard let self, page.pdfIndex < 0 else { return nil }
            return Templates.lineGrid(page.template, pageH: page.h, whiteboard: self.isWhiteboard)
        }
        c.textZones = { page in
            Templates.zones(page.template, w: page.w, h: page.h)
                .map { CanvasView.TextZone(rect: $0.rect, lineTop: $0.lineTop, step: $0.step) }
        }
        c.onContentChanged = { [weak self] in
            self?.markDirty()
            self?.updateSelectionRect()
            self?.zoomPad?.setNeedsDisplay()
        }
        c.onHistoryChanged = { [weak self] in self?.refreshHistory() }
        c.onSelectionChanged = { [weak self] has in
            guard let self else { return }
            if self.live.hasSelection != has { self.live.hasSelection = has }
            self.updateSelectionRect()
        }
        c.onTransformChanged = { [weak self] in
            guard let self else { return }
            self.updateSelectionRect()
            self.text.position()
            let z = self.canvas.zoomPercent
            if self.live.zoom != z { self.live.zoom = z }
        }
        c.onPageChanged = { [weak self] cur, total in self?.pageChanged(cur, total) }
        c.onEditText = { [weak self] pi, item, isNew in self?.text.begin(page: pi, item: item, isNew: isNew) }
        c.onTitleTap = { [weak self] in self?.startRename() }
        c.onEraserDone = { [weak self] in
            guard let self else { return }
            self.selectTool(self.prevTool)
        }
        c.onZoomBoxMoved = { [weak self] in self?.zoomPad?.boxMoved(); self?.zoomPad?.setNeedsDisplay() }
        c.onSeek = { [weak self] rec, ms in self?.seek(rec, ms) }
        c.onSqueeze = { [weak self] p in self?.pencilSqueeze(p) }
        c.onDoubleTap = { [weak self] a, p in self?.pencilDoubleTap(a, p) }
        c.recordingId = { [weak self] in self?.audio.recordingId ?? -1 }
        c.recordingTimeMs = { [weak self] in self?.audio.recordingTimeMs ?? 0 }
        audio.onTick = { [weak self] in
            guard let self, self.playerOpen else { return }
            self.canvas.playbackTick()
            if Settings.playbackFollow && self.audio.isPlaying { self.followPlayback() }
        }
        applySettings()
        c.setInitialView(ToolPrefs.loadView(n.id))
        c.setNote(n)
    }

    /// Impostazioni dell'app sulla tela (all'apertura e al ritorno dalle impostazioni).
    func applySettings() {
        let c = canvas
        c.palmRejection = Settings.palmRejection
        c.fingerMode = CanvasView.FingerMode(rawValue: EditorModel.fingerModeValue) ?? .auto
        c.pressureOn = Settings.pressure
        c.pressureCurve = Settings.pressureCurve
        c.smoothing = Settings.smoothing
        c.gestureUndo = Settings.gestureUndo
        c.haptics = Settings.haptics
        c.hoverPreview = Settings.hoverCursor
        c.autoAddPages = Settings.autoAddPages
        c.eraserReturns = Settings.eraserReturns
        c.shapeAuto = Settings.shapeAuto
        c.shapeHoldMs = Settings.shapeHoldMs
        c.showTitle = Settings.showNoteTitle
        updateInversion()
        bump()
    }

    /// «Pagine scure in modalità scura»: le pagine chiare si invertono quando l'interfaccia è scura.
    func updateInversion() {
        let dark = host.traitCollection.userInterfaceStyle == .dark
        let inv = Settings.darkPages && dark
        if canvas.invertPages != inv { canvas.invertPages = inv; bump() }
    }

    /// Uso del dito: 0 automatico, 1 il dito disegna, 2 solo penna (il dito scorre).
    static var fingerModeValue: Int {
        if Settings.fingerDraw { return Settings.fingerDrawMode }
        return UserDefaults.standard.integer(forKey: "fingerMode") == Settings.fingerNavigate ? Settings.fingerNavigate : Settings.fingerAuto
    }

    func setFingerMode(_ m: Int) {
        Settings.fingerDraw = m == Settings.fingerDrawMode
        UserDefaults.standard.set(m == Settings.fingerNavigate ? Settings.fingerNavigate : Settings.fingerAuto, forKey: "fingerMode")
        canvas.fingerMode = CanvasView.FingerMode(rawValue: m) ?? .auto
        bump()
    }

    private func pageChanged(_ cur: Int, _ total: Int) {
        if live.page != cur { live.page = cur }
        if live.total != total { live.total = total }
        if optionsOpen && canvas.tool == .text && cur != optionsPage { bump() }
        let inv = canvas.shownColor(0xFF000000) != 0xFF000000
        if lastInverted != inv { lastInverted = inv; bump() }
        let z = canvas.zoomPercent
        if live.zoom != z { live.zoom = z }
    }

    private func refreshHistory() {
        if canUndo != canvas.canUndo { canUndo = canvas.canUndo }
        if canRedo != canvas.canRedo { canRedo = canvas.canRedo }
    }

    func updateSelectionRect() {
        guard canvas.hasSelection else {
            if !live.selRect.isNull { live.selRect = .null }
            return
        }
        let r = canvas.selectionScreenRect()
        if r != live.selRect { live.selRect = r }
    }

    func undo() { text.commit(); canvas.undo() }
    func redo() { text.commit(); canvas.redo() }

    // MARK: - Salvataggio

    func markDirty() {
        dirty = true
        saveTask?.cancel()
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            if Task.isCancelled { return }
            self?.saveNow()
        }
    }

    /// Fotografia sul thread principale, scrittura sulla coda dei salvataggi.
    func saveNow() {
        saveTask?.cancel()
        saveTask = nil
        guard dirty, let note else { return }
        note.modified = Store.nowMs()
        Store.shared.saveAsync(note) { [weak self] err in
            if err != nil { self?.showToast("Errore di salvataggio") }
        }
        dirty = false
        StudyIndex.noteSaved(note)
    }

    /// L'app va in background: chiude il testo, ferma la registrazione e salva (onPause di Android).
    func suspend() {
        guard !closed, let note else { return }
        text.commit()
        if audio.isRecording { stopRecording() }
        if audio.isPlaying { audio.pause() }
        saveNow()
        saveToolPrefs()
        ToolPrefs.saveView(note.id, canvas.viewState())
        if let img = PdfTools.thumbnail(note, background: background?.closure) { PdfTools.saveThumbnail(note, img) }
    }

    /// Chiusura dell'editor: salva tutto, la miniatura per la libreria e il punto in cui si era.
    func close() {
        guard !closed else { return }
        suspend()
        closed = true
        audio.shutdown(note: note)
        canvas.playbackMode = false
    }

    // MARK: - Preferenze degli strumenti

    private func loadToolPrefs() {
        let c = canvas
        c.penColor = ToolPrefs.argb("penColor", c.penColor)
        c.penWidth = ToolPrefs.float("penWidth", c.penWidth)
        c.penStyle = UInt8(clamping: ToolPrefs.int("penStyle", Int(c.penStyle)))
        if Int(c.penStyle) >= Stroke.Style.names.count { c.penStyle = Stroke.Style.ballpoint }
        c.hlColor = ToolPrefs.argb("hlColor", c.hlColor)
        c.hlWidth = ToolPrefs.float("hlWidth", c.hlWidth)
        c.hlStraight = ToolPrefs.bool("hlStraight", false)
        c.eraserMode = CanvasView.EraserMode(rawValue: ToolPrefs.int("eraserMode", 0)) ?? .partial
        c.eraserSize = ToolPrefs.float("eraserSize", c.eraserSize)
        c.lassoRect = ToolPrefs.bool("lassoRect", false)
        c.textFree = ToolPrefs.bool("textFree", false)
        c.textSize = ToolPrefs.float("textSize", 28)
        c.textStyle = Int32(truncatingIfNeeded: ToolPrefs.int("textStyle", 0))
        c.stylusSeen = ToolPrefs.bool("stylusSeen", false)
        laserColorIdx = max(0, min(EditorModel.laserColors.count - 1, ToolPrefs.int("laserColor", 0)))
        c.laserColor = EditorModel.laserColors[laserColorIdx]
        penSwatches = ToolPrefs.argbs("penSw", penSwatches)
        hlSwatches = ToolPrefs.argbs("hlSw", hlSwatches)
        penWidths = ToolPrefs.floats("penWs", penWidths)
        hlWidths = ToolPrefs.floats("hlWs", hlWidths)
        recentColors = ToolPrefs.argbList("recent")
        if recentColors.isEmpty { recentColors = [c.penColor] + penSwatches.filter { $0 != c.penColor } }
        recentColors = Array(recentColors.prefix(6))
    }

    func saveToolPrefs() {
        let c = canvas
        var penColor = c.penColor, penStyle = c.penStyle
        if let (oc, os) = chalkRestore, penColor == EditorModel.chalkWhite { penColor = oc; penStyle = os }
        ToolPrefs.setARGB("penColor", penColor)
        ToolPrefs.set("penWidth", Double(c.penWidth))
        ToolPrefs.set("penStyle", Int(penStyle))
        ToolPrefs.setARGB("hlColor", c.hlColor)
        ToolPrefs.set("hlWidth", Double(c.hlWidth))
        ToolPrefs.set("hlStraight", c.hlStraight)
        ToolPrefs.set("eraserMode", c.eraserMode.rawValue)
        ToolPrefs.set("eraserSize", Double(c.eraserSize))
        ToolPrefs.set("lassoRect", c.lassoRect)
        ToolPrefs.set("textFree", c.textFree)
        ToolPrefs.set("textSize", Double(c.textSize))
        ToolPrefs.set("textStyle", Int(c.textStyle))
        ToolPrefs.set("stylusSeen", c.stylusSeen)
        ToolPrefs.set("laserColor", laserColorIdx)
        ToolPrefs.setARGBs("penSw", penSwatches)
        ToolPrefs.setARGBs("hlSw", hlSwatches)
        ToolPrefs.setFloats("penWs", penWidths)
        ToolPrefs.setFloats("hlWs", hlWidths)
        ToolPrefs.setARGBs("recent", recentColors)
        ToolPrefs.set("quickOpen", quickOpen)
        ToolPrefs.set("optionsOpen", optionsOpen)
        ToolPrefs.set("dock", dock)
        ToolPrefs.set("zoomH", Double(zoomH))
    }

    /// Gesso bianco automatico aprendo una lavagna con la penna scura (come nel dialogo Carta di Android).
    private func autoChalk() {
        guard let p = pages.first, Templates.isBoard(p.paper), Templates.isDark(p.paper), PaperColor.isDark(canvas.penColor) else { return }
        chalkRestore = (canvas.penColor, canvas.penStyle)
        canvas.penColor = EditorModel.chalkWhite
        canvas.penStyle = Stroke.Style.chalk
    }

    // MARK: - Strumenti

    func selectTool(_ t: CanvasView.Tool) {
        if canvas.tool != t && canvas.tool != .eraser { prevTool = canvas.tool }
        if t != .text { text.commit() }
        if t != .lasso { canvas.clearSelection() }
        canvas.tool = t
        bump()
    }

    /// Tocco sul pulsante di uno strumento: lo sceglie, oppure se è già attivo apre/chiude la riga sotto.
    func tapTool(_ t: CanvasView.Tool) {
        if canvas.tool == t { setQuickOpen(!quickOpen) } else { selectTool(t); if !quickOpen { setQuickOpen(true) } }
    }

    func longPressTool(_ t: CanvasView.Tool) {
        selectTool(t)
        if !quickOpen { setQuickOpen(true) }
        setOptionsOpen(true)
    }

    func setQuickOpen(_ open: Bool) {
        quickOpen = open
        ToolPrefs.set("quickOpen", open)
        if !open && optionsOpen { optionsOpen = false }
    }

    func setOptionsOpen(_ open: Bool) {
        optionsOpen = open
        ToolPrefs.set("optionsOpen", open)
        optionsPage = canvas.currentPage
    }

    func toggleEraser() {
        if canvas.tool == .eraser { selectTool(prevTool) } else { selectTool(.eraser) }
    }

    /// Torna allo strumento precedente (e quello attuale diventa il precedente).
    func swapPrevious() {
        let cur = canvas.tool, target = prevTool
        guard cur != target else { return }
        selectTool(target)
        prevTool = cur
    }

    func toggleShapes() {
        canvas.shapeAuto.toggle()
        Settings.shapeAuto = canvas.shapeAuto
        showToast(canvas.shapeAuto ? "Riconoscimento forme attivo" : "Riconoscimento forme disattivato")
        bump()
    }

    func toggleRuler() {
        canvas.setRuler(!canvas.rulerOn)
        bump()
    }

    // MARK: - Colori e spessori

    var currentSwatches: [ARGB] { canvas.tool == .highlighter ? hlSwatches : penSwatches }
    var currentColor: ARGB { canvas.tool == .highlighter ? canvas.hlColor : canvas.penColor }

    func setCurrentColor(_ c: ARGB) {
        if canvas.tool == .highlighter { canvas.hlColor = c } else { canvas.penColor = c }
        chalkRestore = nil
        if text.isEditing { text.applyColor(c) }
        pushRecent(c)
        bump()
    }

    func setSwatch(_ i: Int, _ c: ARGB) {
        if canvas.tool == .highlighter { if i < hlSwatches.count { hlSwatches[i] = c } }
        else if i < penSwatches.count { penSwatches[i] = c }
        setCurrentColor(c)
    }

    private func pushRecent(_ c: ARGB) {
        recentColors.removeAll { $0 == c }
        recentColors.insert(c, at: 0)
        if recentColors.count > 6 { recentColors.removeLast(recentColors.count - 6) }
    }

    func setWidth(_ w: CGFloat) {
        if canvas.tool == .highlighter { canvas.hlWidth = w } else { canvas.penWidth = w }
        bump()
    }

    func setPenStyle(_ s: UInt8) {
        canvas.penStyle = s
        chalkRestore = nil
        bump()
    }

    func setLaserColor(_ i: Int) {
        laserColorIdx = i
        canvas.laserColor = EditorModel.laserColors[i]
        bump()
    }

    var eraserSizeIndex: Int {
        var best = 0
        for i in 1..<EditorModel.eraserSizes.count
        where abs(EditorModel.eraserSizes[i] - canvas.eraserSize) < abs(EditorModel.eraserSizes[best] - canvas.eraserSize) { best = i }
        return best
    }

    /// Colore dell'inchiostro come si vede nei pannelli: se sul fondo non si vedrebbe, il suo opposto.
    func uiInk(_ c: ARGB) -> ARGB {
        let s = canvas.shownColor(c)
        let surface = Theme.surface.resolvedColor(with: host.traitCollection).argb
        let a = relLuminance(s), b = relLuminance(surface)
        let ratio = (max(a, b) + 0.05) / (min(a, b) + 0.05)
        return ratio < 1.6 ? (Renderer.invertColor(s) & 0x00FFFFFF) | (s & 0xFF000000) : s
    }

    // MARK: - Testo

    func textBegan() {
        editing = true
        bump()
    }

    func textEnded() {
        editing = false
        bump()
    }

    /// Carattere, grandezza o stile della barra/opzioni del testo.
    func applyTextStyle() {
        if text.isEditing { text.applyStyle() } else { bump() }
    }

    func stepTextSize(_ dir: Int) {
        if text.isEditing { text.stepSize(dir); return }
        var p = Int((canvas.textSize * EditorModel.ptPerUnit).rounded()) + dir
        p = max(6, min(96, p))
        canvas.textSize = max(10, (CGFloat(p) / EditorModel.ptPerUnit).rounded())
        bump()
    }

    // MARK: - Selezione

    func convertSelectionToText() {
        let strokes = canvas.selectedStrokes
        if strokes.isEmpty { showToast("Seleziona della scrittura a mano"); return }
        showToast("Riconosco la scrittura…")
        let lang: [String: String] = ["it": "it-IT", "en": "en-US", "es": "es-ES", "fr": "fr-FR", "de": "de-DE", "pt": "pt-BR"]
        let first = lang[Settings.inkLanguage] ?? "it-IT"
        let langs = first == "en-US" ? [first] : [first, "en-US"]
        InkRecognizer.recognize(strokes, languages: langs) { [weak self] text, err in
            guard let self else { return }
            guard err == nil, let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                self.showToast(err != nil ? "Riconoscimento non riuscito" : "Nessun testo riconosciuto")
                return
            }
            self.toast = nil
            self.alert = EditorAlert(kind: .recognized, title: text.count > 140 ? String(text.prefix(140)) + "…" : text,
                                     message: text)
        }
    }

    func replaceSelection(with s: String) { canvas.replaceSelectionWithText(s) }

    // MARK: - Pagine e carta

    func addPageAtEnd() {
        guard let note else { return }
        text.commit()
        canvas.addPageAfter(pages.count - 1, note.newPage())
    }

    func insertPage(after i: Int) {
        guard let note, i >= 0, i < pages.count else { return }
        let base = pages[i]
        canvas.addPageAfter(i, base.pdfIndex >= 0 ? note.newPage() : base.blankLike())
    }

    func sizeIndex(of p: Page) -> Int {
        Page.sizes.firstIndex { abs($0.height - p.h) < 1 } ?? 0
    }

    /// Carta e modello (showPaperDialog): questa pagina o tutte.
    func applyPaper(_ ch: PaperChoice) {
        guard let note, !pages.isEmpty else { return }
        text.commit()
        let cur = min(canvas.currentPage, pages.count - 1)
        let page = pages[cur]
        let wb = note.whiteboard
        let size = wb ? CGSize(width: page.w, height: page.h) : Page.sizes[max(0, min(Page.sizes.count - 1, ch.sizeIndex))]
        func apply(_ p: Page, _ s: CGSize) {
            p.template = ch.template
            p.paper = ch.paper
            if p.pdfIndex < 0 { p.w = s.width; p.h = s.height }
            p.touch()
        }
        if ch.allPages || wb {
            for p in pages { apply(p, wb ? CGSize(width: p.w, height: p.h) : size) }
            note.template = ch.template; note.paper = ch.paper
            if !wb { note.sizeIndex = ch.sizeIndex }
        } else {
            apply(page, size)
            if cur == pages.count - 1 { note.template = ch.template; note.paper = ch.paper; note.sizeIndex = ch.sizeIndex }
        }
        if Templates.isDark(ch.paper) && PaperColor.isDark(canvas.penColor) {
            canvas.penColor = EditorModel.chalkWhite
            canvas.penStyle = Templates.isBoard(ch.paper) ? Stroke.Style.chalk : Stroke.Style.ballpoint
            showToast(Templates.isBoard(ch.paper) ? "Lavagna: penna impostata su gesso bianco" : "Penna impostata su bianco")
        }
        canvas.layoutPages()
        canvas.touchAllPages()
        canvas.refresh()
        markDirty()
        bump()
    }

    func setHorizontal(_ on: Bool) {
        guard let note else { return }
        note.horizontal = on
        canvas.resetView()
        markDirty()
        bump()
    }

    // MARK: - Nome

    func startRename() {
        guard let note else { return }
        text.commit()
        renameText = note.title
        alert = EditorAlert(kind: .rename, title: "Rinomina nota")
    }

    func rename(_ s: String) {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let note, !t.isEmpty else { return }
        note.title = t
        markDirty()
        canvas.updateOverlay()
        bump()
    }

    func confirm(_ title: String, _ message: String, _ button: String, _ action: @escaping () -> Void) {
        alert = EditorAlert(kind: .confirm, title: title, message: message, button: button, action: action)
    }

    // MARK: - Finestra di zoom

    func toggleZoom() {
        let on = !zoomOpen
        text.commit()
        zoomOpen = on
        canvas.zoomBoxOn = on
        if on, !pages.isEmpty {
            canvas.zoomPage = min(canvas.currentPage, pages.count - 1)
            let p = pages[canvas.zoomPage]
            let top = max(20, min(p.h - 120, (canvas.bounds.height * 0.3 - canvas.pageToScreen(canvas.zoomPage, 0, 0).y) / canvas.scale))
            let w = canvas.zoomBox.width
            canvas.zoomBox = CGRect(x: 30, y: top, width: w, height: 100)
            zoomPad?.fitAspect()
            zoomPad?.setNeedsDisplay()
            if canvas.tool != .pen && canvas.tool != .highlighter && canvas.tool != .eraser { selectTool(.pen) }
            showToast("Scrivi nel riquadro in basso, tocca la pagina col dito per spostarlo")
        }
        canvas.updateOverlay()
    }

    // MARK: - Pencil

    func pencilSqueeze(_ p: CGPoint?) {
        switch Settings.pencilSqueeze {
        case Settings.squeezePalette: showPalette(at: p)
        case Settings.squeezeEraser: toggleEraser()
        case Settings.squeezeLasso: if canvas.tool == .lasso { selectTool(prevTool) } else { selectTool(.lasso) }
        case Settings.squeezePrevious: swapPrevious()
        case Settings.squeezeSystem:
            if #available(iOS 17.5, *) { systemAction(CanvasView.preferredSqueezeAction, p) } else { showPalette(at: p) }
        default: break
        }
    }

    func pencilDoubleTap(_ a: UIPencilPreferredAction, _ p: CGPoint?) {
        switch Settings.pencilDoubleTap {
        case Settings.tapSystem: systemAction(a, p)
        case Settings.tapEraser: toggleEraser()
        case Settings.tapPrevious: swapPrevious()
        case Settings.tapPalette: showPalette(at: p)
        default: break
        }
    }

    /// Azione preferita nelle impostazioni di sistema della Pencil.
    private func systemAction(_ a: UIPencilPreferredAction, _ p: CGPoint?) {
        switch a.rawValue {
        case 1: toggleEraser()            // cambia con la gomma
        case 2: swapPrevious()            // strumento precedente
        case 3, 4, 5: showPalette(at: p)  // tavolozza dei colori, attributi dell'inchiostro, tavolozza contestuale
        default: break                    // nessuna azione, comando rapido di sistema
        }
    }

    func showPalette(at p: CGPoint?) {
        guard !editing else { return }
        if palette != nil { palette = nil; return }
        let b = canvas.bounds
        palette = p ?? CGPoint(x: b.midX, y: b.midY)
        UISelectionFeedbackGenerator().selectionChanged()
    }

    // MARK: - Immagini, scansione

    func insertImage(_ img: UIImage) {
        guard let note else { return }
        let dir = note.dir
        Task { @MainActor in
            do {
                let (name, size) = try await Task.detached(priority: .userInitiated) {
                    try PdfTools.saveImage(img, dir: dir)
                }.value
                self.selectTool(.lasso)
                self.canvas.insertImage(file: name, pixelSize: size)
            } catch {
                self.showToast("Impossibile inserire l'immagine")
            }
        }
    }

    func insertImage(data: Data) {
        guard let img = UIImage(data: data) else { showToast("Impossibile inserire l'immagine"); return }
        insertImage(img)
    }

    /// Le pagine scansionate diventano nuove pagine dopo quella corrente (sulla lavagna: immagini).
    func insertScannedPages(_ images: [UIImage]) {
        guard let note, !images.isEmpty else { return }
        showToast("Inserisco \(images.count) " + (images.count == 1 ? "pagina" : "pagine"))
        let dir = note.dir
        let after = min(canvas.currentPage, max(0, pages.count - 1))
        let wb = note.whiteboard
        Task { @MainActor in
            var saved: [(String, CGSize)] = []
            for img in images {
                if let r = try? await Task.detached(priority: .userInitiated, operation: {
                    try PdfTools.saveImage(img, dir: dir, prefix: "scan_")
                }).value { saved.append(r) }
            }
            if wb {
                self.selectTool(.lasso)
                for (name, size) in saved { self.canvas.insertImage(file: name, pixelSize: size) }
                return
            }
            var at = after
            for (name, size) in saved {
                let p = Page()
                p.template = TemplateID.blank
                p.paper = 0xFFFFFFFF
                p.w = Page.width
                p.h = Page.width * max(1, size.height) / max(1, size.width)
                let im = ImageItem()
                im.file = name
                im.w = p.w; im.h = p.h
                p.items.append(im)
                self.canvas.addPageAfter(at, p)
                at += 1
            }
        }
    }

    // MARK: - Condivisione

    func sharePDF(from rect: CGRect? = nil) {
        guard let note else { return }
        text.commit()
        do { presentShareSheet([try PdfTools.exportPDF(note)], from: rect) }
        catch { showToast("Esportazione non riuscita") }
    }

    func savePDFAs() {
        guard let note else { return }
        text.commit()
        do {
            let url = try PdfTools.exportPDF(note)
            let vc = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
            topViewController()?.present(vc, animated: true)
        } catch { showToast("Esportazione non riuscita") }
    }

    func sharePageImage(from rect: CGRect? = nil) {
        guard let note else { return }
        text.commit()
        do { presentShareSheet([try PdfTools.pageImageFile(note, page: canvas.currentPage)], from: rect) }
        catch { showToast("Esportazione non riuscita") }
    }

    func shareAudio(from rect: CGRect? = nil) {
        guard let note, let r = audio.playing ?? note.recordings.last else { return }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("Condivisi", isDirectory: true)
        let out = dir.appendingPathComponent(PdfTools.safeName(note.title) + " - registrazione \(r.id).m4a")
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: out)
            try FileManager.default.copyItem(at: note.file(r.file), to: out)
            presentShareSheet([out], from: rect)
        } catch { showToast("Impossibile condividere l'audio") }
    }

    // MARK: - Audio

    func toggleRecording() {
        guard let note else { return }
        if audio.isRecording { stopRecording(); return }
        audio.startRecording(note: note) { [weak self] ok, msg in
            guard let self else { return }
            if !ok, let msg { self.showToast(msg) }
            self.bump()
        }
    }

    private func stopRecording() {
        guard let note, let r = audio.stopRecording(note: note) else { return }
        markDirty()
        showToast("Registrazione salvata (\(timeString(r.durationMs)))")
        bump()
    }

    func togglePlayer() {
        if playerOpen {
            playerOpen = false
            audio.pause()
            canvas.playbackMode = false
            canvas.playback = nil
            return
        }
        guard let note, let last = note.recordings.last else {
            showToast("Nessuna registrazione: usa il microfono mentre scrivi")
            return
        }
        text.commit()
        playerOpen = true
        if audio.playing == nil { loadRecording(last) }
        canvas.playback = { [weak self] s in
            guard let self, let p = self.audio.playing else { return false }
            return s.recId == Int32(p.id) && Int64(s.timeMs) > self.audio.positionMs
        }
        canvas.playbackMode = true
    }

    func loadRecording(_ r: Note.Recording) {
        guard let note else { return }
        if !audio.load(r, note: note) { showToast("Impossibile aprire la registrazione") }
        canvas.playbackTick()
        bump()
    }

    func recordingName(_ r: Note.Recording) -> String {
        "Registrazione \((note?.recordings.firstIndex { $0.id == r.id } ?? 0) + 1)"
    }

    private func seek(_ recId: Int32, _ ms: Int32) {
        guard let note, let r = note.recording(Int(recId)) else { return }
        if audio.playing?.id != r.id { loadRecording(r) }
        audio.seek(toMs: max(0, Int64(ms) - 1500), play: true)
    }

    /// Durante il riascolto porta in vista la pagina dove si stava scrivendo.
    private func followPlayback() {
        guard let p = audio.playing else { return }
        let pos = audio.positionMs
        var bestT: Int64 = -1, bestPage = -1
        for (i, pg) in pages.enumerated() {
            for case let s as Stroke in pg.items where s.recId == Int32(p.id) && Int64(s.timeMs) <= pos && Int64(s.timeMs) > bestT {
                bestT = Int64(s.timeMs); bestPage = i
            }
        }
        if bestPage >= 0 && bestPage != lastFollowPage {
            lastFollowPage = bestPage
            if bestPage != canvas.currentPage { canvas.scrollToPage(bestPage) }
        }
    }

    func deleteCurrentRecording() {
        guard let note, let r = audio.playing else { return }
        audio.closePlayer()
        try? FileManager.default.removeItem(at: note.file(r.file))
        for p in pages { for case let s as Stroke in p.items where s.recId == Int32(r.id) { s.recId = -1 } }
        note.recordings.removeAll { $0.id == r.id }
        markDirty()
        canvas.touchAllPages()
        playerOpen = true
        togglePlayer()
    }

    // MARK: - Avvisi

    func showToast(_ s: String) {
        toast = s
        toastTask?.cancel()
        toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            if !Task.isCancelled { self?.toast = nil }
        }
    }

    func popBinding(_ p: EditorPop) -> Binding<Bool> {
        Binding(get: { [weak self] in self?.pop == p },
                set: { [weak self] v in
                    guard let self else { return }
                    if v { self.pop = p } else if self.pop == p { self.pop = nil }
                })
    }
}

/// Vista UIKit che contiene la tela e, sopra, la casella di testo in modifica.
final class EditorHostView: UIView {
    let canvas: CanvasView
    weak var model: EditorModel?

    init(canvas: CanvasView) {
        self.canvas = canvas
        super.init(frame: .zero)
        backgroundColor = Theme.workspace
        canvas.frame = bounds
        canvas.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(canvas)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        canvas.frame = bounds
        model?.text.position()
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if previous?.userInterfaceStyle != traitCollection.userInterfaceStyle {
            model?.updateInversion()
        }
    }
}

/// La tela nell'interfaccia SwiftUI.
struct EditorCanvas: UIViewRepresentable {
    let model: EditorModel
    func makeUIView(context: Context) -> EditorHostView { model.host }
    func updateUIView(_ v: EditorHostView, context: Context) {}
}
