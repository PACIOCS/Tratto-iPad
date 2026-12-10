import SwiftUI
import UniformTypeIdentifiers

/// Barra laterale della libreria (iPad) e schermata iniziale della pila (iPhone):
/// sezioni fisse, cartelle annidate con colori, nuova cartella, assistente, backup e impostazioni.
struct Sidebar: View {
    @ObservedObject var model: LibraryModel
    /// Su iPhone toccare una sezione la apre nella pila.
    var onSelect: (String) -> Void = { _ in }
    var compact = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Tratto")
                        .font(.tMedium(compact ? 28 : 20)).foregroundColor(LC.ink)
                        .padding(.horizontal, 24).padding(.bottom, 24)
                    nav(LibraryModel.secAll, icon: "pages")
                    nav(LibraryModel.secRecent, icon: "list")
                    nav(LibraryModel.secAudio, icon: "mic")
                    nav(LibraryModel.secPdf, icon: "pdf")

                    Text("Cartelle")
                        .font(.tMedium(12)).foregroundColor(LC.muted)
                        .padding(.horizontal, 24).padding(.top, 24).padding(.bottom, 8)
                    ForEach(visibleFolders, id: \.0.id) { f, depth in
                        FolderRow(model: model, folder: f, depth: depth, compact: compact, onSelect: onSelect)
                    }
                    Spacer().frame(height: 8)
                    Button { model.sheet = .newFolder(parent: "") } label: {
                        rowContent(icon: "plus", iconColor: LC.muted, title: "Nuova cartella", titleColor: LC.muted)
                    }
                    .buttonStyle(PressStyle(radius: 8))
                    .padding(.horizontal, 12).padding(.bottom, 4)
                }
                .padding(.vertical, 24)
            }
            if LibraryHooks.studyView != nil {
                Button { model.sheet = .study } label: {
                    rowContent(icon: "checklist", iconColor: LC.muted, title: "Assistente di studio", titleColor: LC.ink)
                }
                .buttonStyle(PressStyle(radius: 8))
                .padding(.horizontal, 12).padding(.vertical, 4)
            }
            Hairline()
            // piè di pagina: backup e impostazioni
            HStack(spacing: 4) {
                Button { model.showBackupChoice = true } label: {
                    rowContent(icon: "folder", iconColor: LC.muted, title: "Backup e ripristino", titleColor: LC.ink)
                }
                .buttonStyle(PressStyle(radius: 8))
                IconButtonView(icon: "settings", color: LC.muted, label: "Impostazioni") { model.sheet = .settings }
            }
            .padding(.leading, 12).padding(.trailing, 12)
            .padding(.top, 8).padding(.bottom, 12)
        }
        // su iPadOS 26 la barra laterale è già di vetro: niente sfondo opaco sopra
        .modifier(SidebarSurface(compact: compact))
    }

    /// Cartelle in ordine di albero, saltando quelle dentro una cartella chiusa.
    private var visibleFolders: [(Folder, Int)] {
        var out: [(Folder, Int)] = []
        func add(_ parent: String, _ depth: Int) {
            for s in model.children(parent) {
                out.append((s, depth))
                if !s.collapsed { add(s.id, depth + 1) }
            }
        }
        add("", 0)
        return out
    }

    private func rowContent(icon: String, iconColor: Color, title: String, titleColor: Color) -> some View {
        HStack(spacing: 12) {
            IconView(icon, size: 18, color: iconColor)
            Text(title).font(.t(14)).foregroundColor(titleColor).lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .contentShape(Rectangle())
    }

    private func nav(_ sec: String, icon: String) -> some View {
        let sel = !compact && model.section == sec
        let count = model.countIn(sec)
        let isAll = sec == LibraryModel.secAll
        let hover = isAll && model.dropHover?.id == "" && model.dragging != nil
        return Button {
            model.selectSection(sec)
            onSelect(sec)
        } label: {
            HStack(spacing: 12) {
                IconView(icon, size: 18, color: sel ? LC.ink : LC.muted)
                Text(model.sectionName(sec)).font(.t(14)).foregroundColor(LC.ink).lineLimit(1)
                Spacer(minLength: 0)
                if count > 0 { Text("\(count)").font(.tMono(12)).foregroundColor(LC.muted) }
                if compact { IconView("chevron_right", size: 16, color: LC.faint) }
            }
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(NavBackground(selected: sel, hover: hover))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(radius: 8))
        .padding(.horizontal, 12).padding(.bottom, 4)
        .accessibilityLabel(model.sectionName(sec))
        .modifier(DropTargetModifier(model: model, targetId: isAll ? "" : nil))
    }
}

/// Sfondo di una riga: selezionata = accento tenue; bersaglio di trascinamento = bordo d'accento.
struct NavBackground: View {
    var selected: Bool
    var hover: Bool
    var body: some View {
        RoundedRectangle(cornerRadius: 8)
            .fill(selected || hover ? LC.accentSoft : .clear)
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(hover ? LC.accent : .clear, lineWidth: 1))
    }
}

/// Riga di una cartella: freccia (se ha sottocartelle), icona colorata, nome e conteggio.
/// Si trascina (dentro un'altra cartella, prima o dopo, o su «Tutte le note» per il primo livello);
/// tenendola premuta senza spostarla compare il menu.
struct FolderRow: View {
    @ObservedObject var model: LibraryModel
    let folder: Folder
    let depth: Int
    var compact = false
    var onSelect: (String) -> Void

    private var sec: String { LibraryModel.subjPrefix + folder.id }

    var body: some View {
        let sel = model.section == sec && !compact
        let kids = !model.children(folder.id).isEmpty
        let count = model.countIn(sec)
        let hover = model.dropHover?.id == folder.id ? model.dropHover?.zone : nil
        let noteDrag: Bool = { if case .notes = model.dragging { return true }; return false }()
        let folderDrag: Bool = { if case .folder = model.dragging { return true }; return false }()
        let validFolder: Bool = {
            if case .folder(let f) = model.dragging, let z = hover { return model.canDrop(f, on: folder.id, zone: z) }
            return false
        }()
        let hoverInside = hover != nil && (noteDrag || (folderDrag && validFolder && hover == .inside))
        let showLine = folderDrag && validFolder && (hover == .before || hover == .after)
        HStack(spacing: 0) {
            ZStack {
                if kids {
                    IconView(folder.collapsed ? "chevron_right" : "chevron_down", size: 18, color: LC.muted)
                }
            }
            .frame(width: 28, height: 40)
            .contentShape(Rectangle())
            .onTapGesture { if kids { withAnimation(.easeOut(duration: 0.15)) { model.toggleCollapsed(folder) } } }
            .accessibilityLabel(kids ? (folder.collapsed ? "Apri «\(folder.name)»" : "Chiudi «\(folder.name)»") : "")
            IconView("folder", size: 18, color: Color(argb: folder.color))
            Text(folder.name).font(.t(14)).foregroundColor(LC.ink).lineLimit(1).padding(.leading, 12)
            Spacer(minLength: 0)
            if count > 0 { Text("\(count)").font(.tMono(12)).foregroundColor(LC.muted).padding(.leading, 8) }
            if compact { IconView("chevron_right", size: 16, color: LC.faint).padding(.leading, 4) }
        }
        .padding(.leading, 4 + 16 * CGFloat(min(depth, 6)))
        .padding(.trailing, 12)
        .frame(height: 40)
        .background(NavBackground(selected: sel, hover: hoverInside))
        .overlay(alignment: hover == .before ? .top : .bottom) {
            if showLine { DropLine() }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            model.selectSection(sec)
            onSelect(sec)
        }
        .onDrag {
            model.dragging = .folder(folder.id)
            return NSItemProvider(object: folder.name as NSString)
        }
        .contextMenu { FolderMenu(model: model, folder: folder) }
        .modifier(DropTargetModifier(model: model, targetId: folder.id))
        .padding(.horizontal, 12).padding(.bottom, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(folder.name), cartella")
        .accessibilityAddTraits(.isButton)
    }
}

/// Linea di inserimento (sopra o sotto la riga) mentre si trascina una cartella.
struct DropLine: View {
    var body: some View {
        HStack(spacing: 0) {
            Circle().fill(LC.accent).frame(width: 8, height: 8)
            Capsule().fill(LC.accent).frame(height: 3)
        }
        .padding(.horizontal, 4)
        .allowsHitTesting(false)
    }
}

/// Menu della cartella (stesso contenuto della finestra di Android).
struct FolderMenu: View {
    @ObservedObject var model: LibraryModel
    let folder: Folder

    var body: some View {
        Section(folder.name) {
            MenuItem("Nuova sottocartella", "plus") { model.sheet = .newFolder(parent: folder.id) }
            MenuItem("Rinomina", "text") { model.promptText = folder.name; model.alert = .renameFolder(folder) }
            MenuItem("Cambia colore", "palette") { model.sheet = .folderColor(folder) }
            MenuItem("Sposta in…", "folder") { model.sheet = .moveFolder(folder) }
        }
        Divider()
        MenuItem("Elimina", "trash", danger: true) { model.alert = .deleteFolder(folder) }
    }
}

/// Bersaglio del trascinamento: note (spostale nella cartella) e cartelle (prima, dentro, dopo, primo livello).
/// `targetId` nil = la riga non accetta nulla.
struct DropTargetModifier: ViewModifier {
    @ObservedObject var model: LibraryModel
    let targetId: String?

    func body(content: Content) -> some View {
        if let targetId {
            content.onDrop(of: [UTType.text, UTType.plainText], delegate: RowDropDelegate(model: model, targetId: targetId))
        } else {
            content
        }
    }
}

struct RowDropDelegate: DropDelegate {
    let model: LibraryModel
    let targetId: String
    var rowHeight: CGFloat = 40

    @MainActor
    private func zone(_ info: DropInfo) -> DropZone {
        if targetId.isEmpty { return .root }
        if case .notes = model.dragging { return .inside }
        let y = info.location.y
        if y < rowHeight * 0.28 { return .before }
        if y > rowHeight * 0.72 { return .after }
        return .inside
    }

    func validateDrop(info: DropInfo) -> Bool {
        MainActor.assumeIsolated { model.dragging != nil }
    }

    func dropEntered(info: DropInfo) { update(info) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        update(info)
        return MainActor.assumeIsolated {
            if case .folder(let f) = model.dragging, !model.canDrop(f, on: targetId, zone: zone(info)) {
                return DropProposal(operation: .forbidden)
            }
            return DropProposal(operation: .move)
        }
    }

    func dropExited(info: DropInfo) {
        MainActor.assumeIsolated {
            if model.dropHover?.id == targetId { model.dropHover = nil }
        }
    }

    func performDrop(info: DropInfo) -> Bool {
        MainActor.assumeIsolated {
            let z = zone(info)
            // si sposta dopo la fine del trascinamento: la barra laterale viene ricostruita
            DispatchQueue.main.async { _ = model.performDrop(on: targetId, zone: z) }
            return model.dragging != nil
        }
    }

    private func update(_ info: DropInfo) {
        MainActor.assumeIsolated {
            let z = zone(info)
            if model.dropHover?.id != targetId || model.dropHover?.zone != z { model.dropHover = (targetId, z) }
        }
    }
}

/// Sfondo della barra laterale: su iPadOS 26 resta il vetro del sistema, su iPhone e prima di iOS 26 il colore di Tratto.
private struct SidebarSurface: ViewModifier {
    let compact: Bool
    func body(content: Content) -> some View {
        if compact { content.background(LC.bar) } else { content.trattoSheetBackground(LC.bar) }
    }
}
