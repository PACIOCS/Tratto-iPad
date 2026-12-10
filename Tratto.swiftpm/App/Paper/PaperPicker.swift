import SwiftUI
import UIKit

/// Scelta confermata nel PaperPicker.
struct PaperChoice: Equatable {
    var template: Int32
    var paper: ARGB
    var sizeIndex: Int
    /// true se l'utente ha scelto "Tutte le pagine" (sempre true sulla lavagna infinita, dove c'è una sola pagina).
    var allPages: Bool
}

/// Scelta di modello, colore carta e (facoltativo) formato pagina, con anteprime vere per categoria.
/// Porting di PaperPicker.java più la finestra che lo contiene (titolo, Annulla / conferma,
/// e "Questa pagina / Tutte le pagine" come nel dialogo Carta dell'editor).
///
/// Uso tipico:
/// - editor: `PaperPicker(template:, paper:, sizeIndex:, showSizes: !whiteboard && pdfIndex < 0,
///   tileableOnly: whiteboard, showScope: !whiteboard) { scelta in … }`
/// - nuova nota: `PaperPicker(…, title: "Nuova nota", confirmTitle: "Crea") { … }`
/// - nuova lavagna: `PaperPicker(…, showSizes: false, tileableOnly: true, title: "Nuova lavagna infinita", confirmTitle: "Crea")`
/// Va presentato in `.sheet` (iPhone: a tutto schermo) o `.popover` (iPad: si adatta da solo a foglio su iPhone).
struct PaperPicker: View {
    private let showSizes: Bool
    private let tileableOnly: Bool
    private let showScope: Bool
    private let title: String
    private let confirmTitle: String
    private let onCancel: (() -> Void)?
    private let onConfirm: (PaperChoice) -> Void

    @State private var template: Int32
    @State private var paper: ARGB
    @State private var sizeIndex: Int
    @State private var category: Int
    @State private var allPages: Bool

    @Environment(\.dismiss) private var dismiss

    /// - showSizes: mostra la scelta del formato (Page.sizes).
    /// - tileableOnly: lavagna infinita, solo i modelli che si ripetono all'infinito.
    /// - showScope: mostra "Questa pagina / Tutte le pagine" (dialogo Carta dell'editor, non sulla lavagna).
    init(template: Int32, paper: ARGB, sizeIndex: Int = 0, showSizes: Bool = true, tileableOnly: Bool = false,
         showScope: Bool = false, allPages: Bool = false, title: String = "Carta", confirmTitle: String = "Applica",
         onCancel: (() -> Void)? = nil, onConfirm: @escaping (PaperChoice) -> Void) {
        let t = tileableOnly && !Templates.isTileable(template) ? TemplateID.blank : template
        self.showSizes = showSizes
        self.tileableOnly = tileableOnly
        self.showScope = showScope
        self.title = title
        self.confirmTitle = confirmTitle
        self.onCancel = onCancel
        self.onConfirm = onConfirm
        _template = State(initialValue: t)
        _paper = State(initialValue: paper)
        _sizeIndex = State(initialValue: max(0, min(Page.sizes.count - 1, sizeIndex)))
        var cat = Templates.categoryOf(t, paper: paper)
        if PaperPicker.presets(cat, tileableOnly).isEmpty { cat = 0 }
        _category = State(initialValue: cat)
        // Sulla lavagna infinita (nessuna scelta dell'ambito) si applica sempre a tutto.
        _allPages = State(initialValue: showScope ? allPages : tileableOnly || allPages)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Color(uiColor: Theme.line)).frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if showScope {
                        HStack(spacing: 0) {
                            chip("Questa pagina", on: !allPages) { allPages = false }
                            chip("Tutte le pagine", on: allPages) { allPages = true }
                        }
                        .padding(.bottom, 12)
                    }
                    categoryRow
                    grid.padding(.top, 16)
                    sectionHeader("Carta")
                    swatchRow
                    if showSizes {
                        sectionHeader("Formato")
                        sizeRow
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
        }
        .background(Color(uiColor: Theme.surface).ignoresSafeArea())
        .frame(idealWidth: 640, idealHeight: 760)
    }

    // MARK: - Parti

    private var header: some View {
        HStack {
            Button("Annulla") {
                onCancel?()
                dismiss()
            }
            .foregroundColor(Color(uiColor: Theme.ink))
            Spacer(minLength: 8)
            Button {
                onConfirm(PaperChoice(template: template, paper: paper, sizeIndex: sizeIndex, allPages: allPages))
                dismiss()
            } label: {
                Text(confirmTitle).fontWeight(.semibold)
            }
            .foregroundColor(Color(uiColor: Theme.accent))
        }
        .overlay(
            Text(title)
                .font(.headline)
                .foregroundColor(Color(uiColor: Theme.ink))
                .lineLimit(1)
                .padding(.horizontal, 90)
        )
        .font(.body)
        .padding(.horizontal, 20)
        .frame(height: 52)
    }

    private var categoryRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(Templates.categories.indices, id: \.self) { i in
                    if !PaperPicker.presets(i, tileableOnly).isEmpty {
                        chip(Templates.categories[i], on: i == category) { category = i }
                    }
                }
            }
        }
    }

    private var grid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12, alignment: .top)], spacing: 16) {
            ForEach(Array(PaperPicker.presets(category, tileableOnly).enumerated()), id: \.offset) { _, p in
                card(p)
            }
        }
    }

    private func card(_ p: Templates.Preset) -> some View {
        let on = chosen(p)
        return Button {
            pick(p)
        } label: {
            VStack(spacing: 8) {
                PaperPreview(template: p.template, paper: p.paper ?? paper, sizeIndex: sizeIndex, selected: on)
                Text(p.name)
                    .font(.system(size: 12))
                    .foregroundColor(Color(uiColor: on ? Theme.ink : Theme.muted))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(p.name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var swatchRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 4) {
                ForEach(Templates.papers.indices, id: \.self) { i in
                    let color = Templates.papers[i], on = color == paper
                    Button {
                        paper = color
                    } label: {
                        VStack(spacing: 4) {
                            PaperSwatch(color: color, selected: on).frame(width: 40, height: 40)
                            Text(Templates.paperNames[i])
                                .font(.system(size: 12))
                                .foregroundColor(Color(uiColor: on ? Theme.ink : Theme.muted))
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(width: 64)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Carta " + Templates.paperNames[i])
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }

    private var sizeRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(Page.sizeNames.indices, id: \.self) { i in
                    chip(Page.sizeNames[i], on: i == sizeIndex) { sizeIndex = i }
                }
            }
        }
    }

    private func sectionHeader(_ s: String) -> some View {
        Text(s)
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(Color(uiColor: Theme.muted))
            .padding(.top, 20)
            .padding(.bottom, 8)
    }

    /// Chip arrotondato: azzurro tenue con testo blu se scelto, altrimenti solo contorno.
    private func chip(_ s: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(s)
                .font(.system(size: 14))
                .lineLimit(1)
                .foregroundColor(Color(uiColor: on ? Theme.accent : Theme.ink))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(on ? Color(uiColor: Theme.accentSoft) : Color.clear)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(on ? Color.clear : Color(uiColor: Theme.line), lineWidth: 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.trailing, 8)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: - Logica (come PaperPicker.java)

    /// Preset di una categoria, filtrati per la lavagna infinita se serve.
    private static func presets(_ cat: Int, _ tileableOnly: Bool) -> [Templates.Preset] {
        let all = Templates.presets(cat)
        return tileableOnly ? all.filter { Templates.isTileable($0.template) } : all
    }

    private func pick(_ p: Templates.Preset) {
        template = p.template
        if let pc = p.paper { paper = pc }
    }

    private func chosen(_ p: Templates.Preset) -> Bool {
        p.template == template && (p.paper == nil || p.paper == paper)
    }
}

// MARK: - Anteprima della pagina

/// Pagina in miniatura disegnata con Templates.draw e tenuta in cache. Le pagine lunghe mostrano solo la parte alta.
struct PaperPreview: View {
    let template: Int32
    let paper: ARGB
    let sizeIndex: Int
    var selected = false

    private var pageSize: CGSize { Page.sizes[max(0, min(Page.sizes.count - 1, sizeIndex))] }
    private var aspect: CGFloat { min(pageSize.height / pageSize.width, 1.5) }

    var body: some View {
        Color.clear
            .aspectRatio(1 / aspect, contentMode: .fit)
            .overlay(
                GeometryReader { geo in
                    if geo.size.width > 1 {
                        Image(uiImage: PaperPreview.image(template: template, paper: paper, page: pageSize,
                                                          size: CGSize(width: geo.size.width, height: geo.size.width * aspect)))
                            .resizable()
                            .interpolation(.high)
                    }
                }
            )
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color(uiColor: selected ? Theme.accent : Theme.line), lineWidth: selected ? 2 : 1)
            )
    }

    private static let cache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 200
        return c
    }()

    /// Miniatura di una pagina (carta, modello e cornice della lavagna, senza grana) larga size.width punti.
    static func image(template: Int32, paper: ARGB, page: CGSize, size: CGSize) -> UIImage {
        let w = max(1, size.width.rounded()), h = max(1, size.height.rounded())
        let key = "\(template)/\(paper)/\(page.width)x\(page.height)/\(w)x\(h)" as NSString
        if let img = cache.object(forKey: key) { return img }
        let r = UIGraphicsImageRenderer(size: CGSize(width: w, height: h))
        let img = r.image { ctx in
            let c = ctx.cgContext
            c.setFillColor(CGColor.argb(paper))
            c.fill(CGRect(x: 0, y: 0, width: w, height: h))
            let s = w / page.width
            c.scaleBy(x: s, y: s)
            // la pagina lunga viene tagliata: il bordo inferiore della cornice non si vede
            Templates.draw(c, template: template, paper: paper, size: page, whiteboard: false, grain: false)
        }
        cache.setObject(img, forKey: key)
        return img
    }
}

// MARK: - Pallino del colore carta

/// Pallino del colore carta; le lavagne hanno un filo marrone che richiama la cornice.
struct PaperSwatch: View {
    let color: ARGB
    var selected = false

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            let R = side / 2
            let inner = selected ? R - 6 : R - 4
            ZStack {
                Circle().fill(Color(argb: color)).frame(width: 2 * inner, height: 2 * inner)
                if Templates.isBoard(color) {
                    Circle().stroke(Color(argb: Templates.frameWood), lineWidth: 2.5)
                        .frame(width: 2 * (inner - 1.25), height: 2 * (inner - 1.25))
                } else {
                    Circle().stroke(Color(uiColor: Theme.line), lineWidth: 1)
                        .frame(width: 2 * inner, height: 2 * inner)
                }
                if selected {
                    Circle().stroke(Color(uiColor: Theme.accent), lineWidth: 2)
                        .frame(width: 2 * (R - 1), height: 2 * (R - 1))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }
}
