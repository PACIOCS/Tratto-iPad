import SwiftUI
import UniformTypeIdentifiers

/// Nota aperta nell'editor (per fullScreenCover).
struct OpenNote: Identifiable { let id: String }

/// Schermata iniziale: su iPad barra laterale con le cartelle e griglia (NavigationSplitView),
/// su iPhone navigazione a pila (sezioni e cartelle → griglia).
struct LibraryView: View {
    @StateObject private var model = LibraryModel()
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var scenePhase
    @State private var path: [String] = []
    @State private var whatsNewChecked = false

    var body: some View {
        Group {
            if sizeClass == .compact {
                NavigationStack(path: $path) {
                    Sidebar(model: model, onSelect: { path = [$0] }, compact: true)
                        .navigationTitle("Tratto")
                        .toolbar(.hidden, for: .navigationBar)
                        .navigationDestination(for: String.self) { _ in
                            NotesPane(model: model, narrow: true)
                                .navigationBarTitleDisplayMode(.inline)
                                .toolbarBackground(LC.bg, for: .navigationBar)
                        }
                }
            } else {
                NavigationSplitView(columnVisibility: .constant(.all)) {
                    Sidebar(model: model)
                        .navigationSplitViewColumnWidth(240)
                        .toolbar(.hidden, for: .navigationBar)
                } detail: {
                    NotesPane(model: model, narrow: false)
                        .toolbar(.hidden, for: .navigationBar)
                }
                .navigationSplitViewStyle(.balanced)
            }
        }
        .tint(LC.accent)
        .overlay(alignment: .bottom) { if let t = model.toast { ToastView(text: t) } }
        .modifier(LibraryPresenters(model: model))
        .onAppear {
            // l'assistente di studio apre le note che crea e avvisa quando cambiano
            StudyHooks.openNote = { [model] id in model.reload(); model.open(id) }
            StudyHooks.notesChanged = { [model] in model.reload() }
            model.reload()
            if !whatsNewChecked {
                whatsNewChecked = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    if let w = WhatsNew.pending() { model.sheet = .whatsNew(title: w.title, markdown: w.markdown) }
                }
            }
        }
        .onChange(of: scenePhase) { p in if p == .active { model.reload() } }
        .onOpenURL { url in model.openExternal(url) }
    }
}

/// Fogli, avvisi, selezione dei file, esportazione e apertura dell'editor.
private struct LibraryPresenters: ViewModifier {
    @ObservedObject var model: LibraryModel

    private var nonStudySheet: Binding<LibrarySheet?> {
        Binding(get: { if case .study? = model.sheet { return nil }; return model.sheet },
                set: { model.sheet = $0 })
    }

    private var studyShown: Binding<Bool> {
        Binding(get: { if case .study? = model.sheet { return true }; return false },
                set: { if !$0, case .study? = model.sheet { model.sheet = nil } })
    }

    func body(content: Content) -> some View {
        content
            .sheet(item: nonStudySheet) { s in sheet(s).tint(LC.accent) }
            // l'assistente di studio a schermo intero (spazio per il pannello laterale su iPad)
            .fullScreenCover(isPresented: studyShown) { sheet(.study).tint(LC.accent) }
            .alert(alertTitle, isPresented: alertShown, presenting: model.alert) { a in alertActions(a) } message: { a in alertMessage(a) }
            .confirmationDialog("Backup e ripristino", isPresented: $model.showBackupChoice, titleVisibility: .visible) {
                Button("Esporta backup") { model.exportBackup() }
                Button("Ripristina backup") { model.importKind = .backup }
                Button("Chiudi", role: .cancel) {}
            } message: {
                Text("Il backup contiene tutte le note e le cartelle. Si ripristina anche una nota singola (.tratto).")
            }
            .fileImporter(isPresented: importShown, allowedContentTypes: importTypes) { result in
                let kind = model.importKind ?? .pdf
                model.importKind = nil
                guard case .success(let url) = result else { return }
                if kind == .pdf { model.importPDF(url) } else { model.alert = .restore(url) }
            }
            .fileExporter(isPresented: exportShown, document: model.exportFile, contentType: .zip,
                          defaultFilename: model.exportFile?.url.deletingPathExtension().lastPathComponent) { result in
                if let u = model.exportFile?.url { try? FileManager.default.removeItem(at: u.deletingLastPathComponent()) }
                model.exportFile = nil
                switch result {
                case .success: model.show("Backup salvato")
                case .failure(let e as CocoaError) where e.code == .userCancelled: break
                case .failure: model.show("Impossibile salvare il backup")
                }
            }
            .fullScreenCover(item: openNote, onDismiss: { model.reload(); LibraryHooks.editorClosed?() }) { o in
                EditorScreen(noteID: o.id)
            }
    }

    // MARK: editor

    private var openNote: Binding<OpenNote?> {
        Binding(get: { model.openNoteID.map(OpenNote.init) }, set: { model.openNoteID = $0?.id })
    }

    // MARK: file

    private var importShown: Binding<Bool> {
        Binding(get: { model.importKind != nil }, set: { if !$0 { model.importKind = nil } })
    }

    private var importTypes: [UTType] {
        model.importKind == .backup ? [.zip, .trattoNote, .data] : [.pdf]
    }

    private var exportShown: Binding<Bool> {
        Binding(get: { model.exportFile != nil }, set: { if !$0 { model.exportFile = nil } })
    }

    // MARK: fogli

    @ViewBuilder
    private func sheet(_ s: LibrarySheet) -> some View {
        switch s {
        case .newFolder(let parent):
            NewFolderSheet(model: model, parent: parent)
        case .folderColor(let f):
            FolderColorSheet(model: model, folder: f)
        case .moveFolder(let f):
            FolderPickerSheet(model: model, title: "Sposta «\(f.name)» in", firstLabel: "Primo livello (nessuna cartella)",
                              skip: f.id, checked: model.parentOf(f)) { id in
                model.moveFolder(f, to: id, zone: id.isEmpty ? .root : .inside)
            }
        case .moveNotes(let list):
            let common: String? = list.allSatisfy { $0.subject == list.first?.subject } ? list.first?.subject : nil
            FolderPickerSheet(model: model,
                              title: list.count == 1 ? "Sposta nella cartella" : "Sposta \(list.count) note nella cartella",
                              firstLabel: "Nessuna cartella", checked: common) { id in
                model.moveNotes(list, to: id)
                model.exitSelection()
            }
        case .newNote:
            NewNoteSheet(model: model, whiteboard: false)
        case .newWhiteboard:
            NewNoteSheet(model: model, whiteboard: true)
        case .settings:
            SettingsView(model: model)
        case .whatsNew(let title, let md):
            PatchNotesView(title: title, markdown: md, single: true)
        case .scan:
            if let scan = LibraryHooks.scanView {
                scan(model.currentFolderId) { id in
                    model.sheet = nil
                    if let id { model.reload(); model.open(id) }
                }
            }
        case .study:
            if let study = LibraryHooks.studyView { study() }
        }
    }

    // MARK: avvisi

    private var alertShown: Binding<Bool> {
        Binding(get: { model.alert != nil }, set: { if !$0 { model.alert = nil } })
    }

    private var alertTitle: String {
        switch model.alert {
        case .renameFolder: return "Rinomina cartella"
        case .renameNote: return "Rinomina nota"
        case .deleteFolder: return "Eliminare la cartella?"
        case .deleteNotes(let l): return model.deleteTitle(l)
        case .restore: return "Ripristinare il backup?"
        case nil: return ""
        }
    }

    @ViewBuilder
    private func alertActions(_ a: LibraryAlert) -> some View {
        switch a {
        case .renameFolder(let f):
            TextField("Nome", text: $model.promptText)
            Button("Annulla", role: .cancel) {}
            Button("Rinomina") { model.renameFolder(f, model.promptText) }
        case .renameNote(let n):
            TextField("Nome", text: $model.promptText)
            Button("Annulla", role: .cancel) {}
            Button("Rinomina") { model.renameNote(n, model.promptText) }
        case .deleteFolder(let f):
            Button("Annulla", role: .cancel) {}
            Button("Elimina", role: .destructive) { model.deleteFolder(f) }
        case .deleteNotes(let l):
            Button("Annulla", role: .cancel) {}
            Button("Elimina", role: .destructive) { model.delete(l) }
        case .restore(let url):
            Button("Annulla", role: .cancel) {}
            Button("Ripristina") { model.restoreBackup(url) }
        }
    }

    @ViewBuilder
    private func alertMessage(_ a: LibraryAlert) -> some View {
        switch a {
        case .deleteFolder(let f): Text(model.deleteFolderMessage(f))
        case .deleteNotes(let l): Text(model.deleteMessage(l))
        case .restore:
            Text("Le note del backup verranno aggiunte alla libreria. Le note già presenti non verranno modificate: se una nota esiste già, ne verrà creata una copia.")
        default: EmptyView()
        }
    }
}
