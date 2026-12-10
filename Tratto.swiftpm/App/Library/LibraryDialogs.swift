import SwiftUI

/// Contenitore comune delle finestre della libreria: titolo, Annulla e il pulsante principale.
struct DialogFrame<Content: View>: View {
    let title: String
    var okLabel: String?
    var okDisabled = false
    var onOK: () -> Void = {}
    @ViewBuilder var content: () -> Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                content()
                    .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 20)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(LC.surface)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(okLabel == nil ? "Chiudi" : "Annulla") { dismiss() }.foregroundColor(LC.ink)
                }
                if let okLabel {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(okLabel) { onOK(); dismiss() }.disabled(okDisabled).foregroundColor(okDisabled ? LC.faint : LC.accent)
                    }
                }
            }
        }
    }
}

struct SectionLabel: View {
    let text: String
    var body: some View {
        Text(text).font(.tMedium(12)).foregroundColor(LC.muted).padding(.top, 16).padding(.bottom, 8)
    }
}

/// Nuova cartella (eventualmente dentro un'altra): nome e colore.
struct NewFolderSheet: View {
    @ObservedObject var model: LibraryModel
    let parent: String
    @State private var name = ""
    @State private var color: ARGB = 0
    @FocusState private var focused: Bool

    var body: some View {
        let p = model.folder(parent)
        DialogFrame(title: p != nil ? "Nuova cartella in «\(p!.name)»" : "Nuova cartella", okLabel: "Crea",
                    okDisabled: name.trimmingCharacters(in: .whitespaces).isEmpty,
                    onOK: { model.createFolder(name: name, color: color, parent: parent) }) {
            VStack(alignment: .leading, spacing: 0) {
                TextField("Nome della cartella", text: $name)
                    .font(.t(16)).textInputAutocapitalization(.sentences)
                    .focused($focused)
                    .padding(.vertical, 10)
                    .overlay(alignment: .bottom) { Rectangle().fill(focused ? LC.accent : LC.line).frame(height: focused ? 2 : 1) }
                SectionLabel(text: "Colore")
                ColorChooser(color: $color)
            }
        }
        .onAppear {
            if color == 0 { color = model.nextFolderColor }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { focused = true }
        }
    }
}

/// Colore di una cartella.
struct FolderColorSheet: View {
    @ObservedObject var model: LibraryModel
    let folder: Folder
    @State private var color: ARGB = 0

    var body: some View {
        DialogFrame(title: "Colore di «\(folder.name)»", okLabel: "Fatto", onOK: { model.setColor(folder, color) }) {
            ColorChooser(color: $color)
        }
        .onAppear { color = folder.color }
    }
}

/// Elenco a scelta singola delle cartelle (spostare una cartella o delle note).
struct FolderPickerSheet: View {
    @ObservedObject var model: LibraryModel
    let title: String
    let firstLabel: String
    /// Cartella da escludere con tutto il suo contenuto (non si sposta dentro sé stessa).
    var skip: String?
    /// Id spuntato ("" = prima voce, nil = nessuno).
    let checked: String?
    let onPick: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        DialogFrame(title: title) {
            VStack(spacing: 2) {
                row(id: "", name: firstLabel, depth: 0, color: nil)
                ForEach(model.tree(skip: skip), id: \.0.id) { f, depth in
                    row(id: f.id, name: f.name, depth: depth, color: f.color)
                }
            }
        }
    }

    private func row(id: String, name: String, depth: Int, color: ARGB?) -> some View {
        let on = checked == id
        return Button {
            dismiss()
            DispatchQueue.main.async { onPick(id) }
        } label: {
            HStack(spacing: 12) {
                IconView("folder", size: 18, color: color.map { Color(argb: $0) } ?? (on ? LC.accent : LC.muted))
                Text(name).font(.t(14)).foregroundColor(on ? LC.accent : LC.ink).lineLimit(1)
                Spacer(minLength: 0)
                if on { IconView("check", size: 18, color: LC.accent) }
            }
            .padding(.leading, 12 + 20 * CGFloat(depth)).padding(.trailing, 12)
            .frame(minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 8).fill(on ? LC.accentSoft : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(radius: 8))
    }
}

/// Nuova nota o nuova lavagna: scelta del foglio (PaperPicker della cartella Paper, o il ripiego).
struct NewNoteSheet: View {
    @ObservedObject var model: LibraryModel
    let whiteboard: Bool

    var body: some View {
        let initial = whiteboard ? model.whiteboardDefaults
            : LibraryPaper(template: Settings.defaultTemplate, paper: Settings.defaultPaper, sizeIndex: Settings.defaultSize)
        PaperDialog(title: whiteboard ? "Nuova lavagna infinita" : "Nuova nota", confirm: "Crea",
                    initial: initial, whiteboard: whiteboard) { c in
            DispatchQueue.main.async { whiteboard ? model.createWhiteboard(c) : model.createNote(c) }
        }
    }
}

/// Finestra di scelta del foglio: quella della cartella Paper se collegata, altrimenti il ripiego.
struct PaperDialog: View {
    let title: String
    let confirm: String
    let initial: LibraryPaper
    let whiteboard: Bool
    let done: (LibraryPaper) -> Void
    @State private var choice: LibraryPaper?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let picker = LibraryHooks.paperPicker {
            picker(initial, whiteboard, title, confirm) { c in dismiss(); done(c) }
        } else {
            DialogFrame(title: title, okLabel: confirm, onOK: { done(choice ?? initial) }) {
                FallbackPaperPicker(choice: Binding(get: { choice ?? initial }, set: { choice = $0 }), whiteboard: whiteboard)
            }
        }
    }
}
