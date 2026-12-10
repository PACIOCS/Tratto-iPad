import PhotosUI
import SwiftUI
import UIKit

/// Editor a schermo intero, aperto dalla libreria (fullScreenCover) e chiuso con dismiss: la libreria si ricarica
/// alla chiusura. Su iPad si può aprire un'altra nota affiancata («Due note affiancate» di Android).
struct EditorScreen: View {
    let noteID: String
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var sideID: String?

    init(noteID: String) { self.noteID = noteID }

    var body: some View {
        HStack(spacing: 0) {
            EditorPane(noteID: noteID, canOpenSide: sizeClass != .compact && sideID == nil,
                       onBack: { dismiss() }, onOpenSide: { sideID = $0 })
            if let s = sideID, sizeClass != .compact {
                Rectangle().fill(LC.line).frame(width: 1).ignoresSafeArea()
                EditorPane(noteID: s, canOpenSide: false, onBack: { sideID = nil }, onOpenSide: { _ in })
                    .id(s)
                    .transition(.move(edge: .trailing))
            }
        }
        .animation(.easeOut(duration: 0.25), value: sideID)
        .background(LC.workspace.ignoresSafeArea())
    }
}

/// Un editor completo su una nota: tela, pulsanti galleggianti, dock, pannelli.
struct EditorPane: View {
    @StateObject private var model: EditorModel
    let canOpenSide: Bool
    let onBack: () -> Void
    let onOpenSide: (String) -> Void

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var dockSize: CGSize = .zero
    @State private var stripH: CGFloat = 52
    @State private var dragPoint: CGPoint?
    @State private var dragZone = 0
    @State private var photoItem: PhotosPickerItem?

    init(noteID: String, canOpenSide: Bool, onBack: @escaping () -> Void, onOpenSide: @escaping (String) -> Void) {
        _model = StateObject(wrappedValue: EditorModel(noteID: noteID))
        self.canOpenSide = canOpenSide
        self.onBack = onBack
        self.onOpenSide = onOpenSide
    }

    private var compact: Bool { sizeClass == .compact }

    var body: some View {
        if let err = model.loadError {
            VStack(spacing: 16) {
                IconView("pen", size: 40, color: LC.muted)
                Text(err).font(.t(16)).foregroundColor(LC.danger)
                Button("Indietro") { onBack() }.foregroundColor(LC.accent)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(LC.workspace.ignoresSafeArea())
        } else {
            main
        }
    }

    private var main: some View {
        GeometryReader { outer in
            VStack(spacing: 0) {
                if model.playerOpen { PlayerBar(model: model, audio: model.audio, compact: compact) }
                GeometryReader { g in stage(g.size) }
                    .coordinateSpace(name: "stage")
                if model.zoomOpen { ZoomPanel(model: model, maxHeight: max(160, outer.size.height * 0.6)) }
            }
        }
        .background(LC.workspace.ignoresSafeArea())
        .overlay(alignment: .bottom) {
            if let t = model.toast { ToastView(text: t).padding(.bottom, model.editing ? 52 : 0) }
        }
        .animation(.easeOut(duration: 0.2), value: model.toast)
        .sheet(item: sheetBinding, onDismiss: { model.applySettings() }) { s in sheetView(s).tint(LC.accent) }
        .fullScreenCover(isPresented: studyBinding) {
            if let study = EditorHooks.studyView, let id = model.note?.id {
                study(id, model.canvas.currentPage).tint(LC.accent)
            }
        }
        .alert(model.alert?.title ?? "", isPresented: alertShown, presenting: model.alert) { a in
            alertActions(a)
        } message: { a in
            if a.kind == .confirm { Text(a.message) }
        }
        .photosPicker(isPresented: $model.photoPicker, selection: $photoItem, matching: .images)
        .onChange(of: photoItem) { item in
            guard let item else { return }
            Task { @MainActor in
                if let data = try? await item.loadTransferable(type: Data.self) { model.insertImage(data: data) }
                else { model.showToast("Impossibile inserire l'immagine") }
                photoItem = nil
            }
        }
        // chiusura dell'editor senza il pulsante indietro (es. con la nota affiancata aperta)
        .onDisappear { model.close() }
        .onChange(of: scenePhase) { p in
            if p == .background { model.suspend() } else if p == .active { model.applySettings() }
        }
    }

    // MARK: - Palco: tela e pezzi galleggianti

    private func stage(_ size: CGSize) -> some View {
        let geo = DockGeometry(size: size)
        let spot = dragPoint != nil ? dragZone : model.dock
        let inset = model.dock == DockSpot.top ? geo.cardTop + stripH + 1 + 48 - 10 : DockGeometry.gap + 52 - 10
        let vertical = DockSpot.vertical(model.dock)
        return ZStack(alignment: .topLeading) {
            EditorCanvas(model: model)
                .frame(width: size.width, height: size.height)

            // a sinistra: indietro e, durante la registrazione, il tempo
            TrattoGlassGroup(spacing: 8) { HStack(spacing: 8) {
                EIcon(icon: "back", label: "Indietro") { model.close(); onBack() }
                    .floatingPill()
                if model.audio.isRecording { RecLabel(model: model, audio: model.audio) }
            } }
            .padding(.leading, DockGeometry.gap).padding(.top, DockGeometry.gap)

            // a destra: annulla, ripeti, condividi, altre funzioni, pagine
            rightPill
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.trailing, DockGeometry.gap).padding(.top, DockGeometry.gap)

            // numero di pagina e zoom (salgono sopra la dock quando è in basso)
            if !model.editing {
                PageColumn(model: model, live: model.live)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(.trailing, 16)
                    .padding(.bottom, DockSpot.atBottom(model.dock) && dragPoint == nil ? dockSize.height + 24 : 16)
            }

            if dragPoint != nil {
                DockShade(zones: geo.zones, selected: dragZone).transition(.opacity)
            }

            // con la dock ai lati le opzioni dello strumento stanno in un pannello in basso
            if vertical && model.optionsOpen && model.quickOpen && dragPoint == nil && !model.editing {
                OptionsPanel(model: model)
                    .frame(maxWidth: min(size.width - 2 * DockGeometry.gap, 640))
                    .trattoGlass(.rounded(20))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, DockGeometry.gap)
            }

            DockView(model: model, spot: spot, maxLength: geo.maxLength(spot), dragging: dragPoint != nil,
                     onDrag: { v in dockDrag(v, geo) }, onDragEnd: { _ in dockDragEnd() })
                .background(GeometryReader { g in Color.clear.preference(key: DockSizeKey.self, value: g.size) })
                .onPreferenceChange(DockSizeKey.self) { dockSize = $0 }
                .onPreferenceChange(StripHeightKey.self) { if $0 > 0 { stripH = $0 } }
                .modifier(DockPlacement(drag: dragPoint, anchor: geo.anchor(model.dock)))

            SelectionLayer(model: model, live: model.live, size: size)

            if model.editing {
                TextFormatBar(model: model, state: model.textBar)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }

            if let p = model.palette {
                QuickPalette(model: model, point: p, bounds: size)
            }
        }
        .frame(width: size.width, height: size.height)
        .onAppear { model.canvas.setTopInset(inset) }
        .onChange(of: inset) { model.canvas.setTopInset($0) }
    }

    private var rightPill: some View {
        HStack(spacing: 0) {
            EIcon(icon: "undo", label: "Annulla", enabled: model.canUndo) { model.undo() }
            EIcon(icon: "redo", label: "Ripeti", enabled: model.canRedo) { model.redo() }
            EIcon(icon: "share", label: "Condividi", active: model.pop == .share) { model.text.commit(); model.pop = .share }
                .popover(isPresented: model.popBinding(.share)) { ShareMenu(model: model).compactPopover() }
            EIcon(icon: "more", label: "Altre funzioni", active: model.pop == .more) { model.pop = .more }
                .popover(isPresented: model.popBinding(.more)) {
                    MoreMenu(model: model, compact: compact, canOpenSide: canOpenSide).compactPopover()
                }
            if !model.isWhiteboard {
                EIcon(icon: "pages", label: "Pagine") { model.text.commit(); model.sheet = .pages }
            }
        }
        .floatingPill()
    }

    // MARK: - Trascinamento della dock

    private func dockDrag(_ v: DragGesture.Value, _ geo: DockGeometry) {
        if dragPoint == nil {
            dragZone = model.dock
            model.pop = nil
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            withAnimation(.easeOut(duration: 0.16)) { dragPoint = v.location }
        } else {
            dragPoint = v.location
        }
        let z = geo.nearest(v.location)
        if z != dragZone {
            dragZone = z
            UISelectionFeedbackGenerator().selectionChanged()
        }
    }

    private func dockDragEnd() {
        guard dragPoint != nil else { return }
        withAnimation(.easeOut(duration: 0.25)) {
            model.dock = dragZone
            dragPoint = nil
        }
        ToolPrefs.set("dock", model.dock)
    }

    // MARK: - Fogli e avvisi

    private var sheetBinding: Binding<EditorSheet?> {
        Binding(get: { if case .study? = model.sheet { return nil }; return model.sheet },
                set: { model.sheet = $0 })
    }

    private var studyBinding: Binding<Bool> {
        Binding(get: { if case .study? = model.sheet { return true }; return false },
                set: { if !$0, case .study? = model.sheet { model.sheet = nil } })
    }

    @ViewBuilder private func sheetView(_ s: EditorSheet) -> some View {
        switch s {
        case .paper:
            if let page = model.pages.isEmpty ? nil : model.pages[min(model.canvas.currentPage, model.pages.count - 1)] {
                let wb = model.isWhiteboard
                PaperPicker(template: page.template, paper: page.paper, sizeIndex: model.sizeIndex(of: page),
                            showSizes: !wb && page.pdfIndex < 0, tileableOnly: wb, showScope: !wb) { ch in
                    model.applyPaper(ch)
                }
            }
        case .pages:
            PagesSheet(model: model)
        case .sidePicker:
            SideNotePicker(current: model.noteID) { id in
                model.saveNow()
                onOpenSide(id)
            }
        case .camera:
            CameraPicker { img in
                model.sheet = nil
                if let img { model.insertImage(img) }
            }
            .ignoresSafeArea()
        case .scan:
            DocumentScanner { imgs in
                model.sheet = nil
                model.insertScannedPages(imgs)
            }
            .ignoresSafeArea()
        case .settings:
            SettingsView(model: LibraryModel())
        case .study:
            EmptyView()
        }
    }

    private var alertShown: Binding<Bool> {
        Binding(get: { model.alert != nil }, set: { if !$0 { model.alert = nil } })
    }

    @ViewBuilder private func alertActions(_ a: EditorAlert) -> some View {
        switch a.kind {
        case .rename:
            TextField("Nome della nota", text: $model.renameText)
            Button("Annulla", role: .cancel) {}
            Button("Rinomina") { model.rename(model.renameText) }
        case .confirm:
            Button("Annulla", role: .cancel) {}
            Button(a.button, role: .destructive) { a.action?() }
        case .recognized:
            Button("Sostituisci con il testo") { model.replaceSelection(with: a.message) }
            Button("Copia il testo") {
                UIPasteboard.general.string = a.message
                model.showToast("Testo copiato")
            }
            Button("Annulla", role: .cancel) {}
        }
    }
}

// MARK: - Pezzi che osservano lo stato che cambia spesso

/// Tempo della registrazione in corso: toccandolo si ferma.
private struct RecLabel: View {
    @ObservedObject var model: EditorModel
    @ObservedObject var audio: AudioController

    var body: some View {
        Button { model.toggleRecording() } label: {
            HStack(spacing: 4) {
                IconView("record_dot", size: 12, color: LC.danger)
                Text(timeString(audio.elapsedMs)).font(.tMono(12)).foregroundColor(LC.danger)
            }
            .padding(.leading, 12).padding(.trailing, 16)
            .frame(height: 36)
            .trattoGlass(.capsule, interactive: true, tint: LC.danger.opacity(0.12))
        }
        .buttonStyle(PressStyle(radius: 18))
        .accessibilityLabel("Registrazione in corso, tocca per fermarla")
    }
}

/// Indicatore dello zoom (tocca: pagina intera) e numero di pagina (tocca: pagine).
private struct PageColumn: View {
    @ObservedObject var model: EditorModel
    @ObservedObject var live: EditorLive

    var body: some View {
        TrattoGlassGroup(spacing: 8) { VStack(alignment: .trailing, spacing: 8) {
            chip("\(live.zoom)%", color: live.zoom == 100 ? LC.muted : LC.ink) { model.canvas.zoomReset() }
                .accessibilityLabel("Zoom \(live.zoom)%, tocca per tornare a pagina intera")
            if !model.isWhiteboard {
                chip("\(live.page + 1) / \(live.total)", color: LC.muted) { model.text.commit(); model.sheet = .pages }
                    .accessibilityLabel("Pagina \(live.page + 1) di \(live.total)")
            }
        } }
    }

    private func chip(_ s: String, color: Color, _ f: @escaping () -> Void) -> some View {
        Button(action: f) {
            Text(s).font(.tMono(12)).foregroundColor(color)
                .padding(.horizontal, 12).padding(.vertical, 4)
                .trattoGlass(.capsule, interactive: true)
        }
        .buttonStyle(PressStyle(radius: 12))
    }
}

private struct SelBarSizeKey: PreferenceKey {
    static var defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) { value = nextValue() }
}

/// Barra delle azioni del lazo, sopra la selezione (o sotto, se sopra non c'è spazio).
private struct SelectionLayer: View {
    @ObservedObject var model: EditorModel
    @ObservedObject var live: EditorLive
    let size: CGSize
    @State private var barSize: CGSize = .zero

    var body: some View {
        if live.hasSelection && !live.selRect.isNull && !model.editing {
            let r = live.selRect
            let w = barSize.width, h = barSize.height
            let x = max(8, min(size.width - w - 8, r.midX - w / 2))
            let above = r.minY - h - 36
            let y = above < 8 ? min(size.height - h - 8, r.maxY + 16) : above
            LassoBar(model: model, maxWidth: max(120, size.width - 16))
                .background(GeometryReader { g in Color.clear.preference(key: SelBarSizeKey.self, value: g.size) })
                .onPreferenceChange(SelBarSizeKey.self) { barSize = $0 }
                .position(x: x + w / 2, y: y + h / 2)
                .opacity(barSize == .zero ? 0 : 1)
        }
    }
}


/// Dock trascinata: segue il dito. Dock ferma: agganciata ai bordi del palco con allineamento e margini.
private struct DockPlacement: ViewModifier {
    let drag: CGPoint?
    let anchor: (Alignment, EdgeInsets)
    func body(content: Content) -> some View {
        if let p = drag {
            content.position(p)
        } else {
            content
                .padding(anchor.1)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: anchor.0)
        }
    }
}
