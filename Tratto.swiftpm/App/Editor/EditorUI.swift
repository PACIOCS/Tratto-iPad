import SwiftUI
import UIKit

// Pezzi d'interfaccia dell'editor, come in EditorActivity.java: pulsanti a icona (IconButton.java), pallini dei colori
// e degli spessori, righe dei menu a comparsa, chip delle opzioni e una disposizione che va a capo (Flow.java).

// MARK: - Disposizione che va a capo

/// Mette i pezzi in fila e va a capo (o in un'altra colonna) quando lo spazio finisce, come Flow.java.
/// `maxLength` limita la riga (o la colonna) anche quando chi contiene non propone una misura.
struct FlowLayout: Layout {
    var vertical = false
    var maxLength: CGFloat = .infinity
    var center = true

    private struct Arranged { var size: CGSize; var frames: [CGRect] }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(proposal, subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let a = arrange(proposal, subviews)
        for (i, f) in a.frames.enumerated() {
            subviews[i].place(at: CGPoint(x: bounds.minX + f.minX, y: bounds.minY + f.minY), anchor: .topLeading,
                              proposal: ProposedViewSize(width: f.width, height: f.height))
        }
    }

    private func arrange(_ proposal: ProposedViewSize, _ subviews: Subviews) -> Arranged {
        let prop = vertical ? proposal.height : proposal.width
        let limit = max(1, min(maxLength, prop ?? .infinity))
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        // righe (o colonne): indici, lunghezza, spessore
        var lines: [(idx: [Int], len: CGFloat, thick: CGFloat)] = []
        var cur: (idx: [Int], len: CGFloat, thick: CGFloat) = ([], 0, 0)
        for (i, s) in sizes.enumerated() {
            let main = vertical ? s.height : s.width, cross = vertical ? s.width : s.height
            if !cur.idx.isEmpty && cur.len + main > limit + 0.5 { lines.append(cur); cur = ([], 0, 0) }
            cur.idx.append(i); cur.len += main; cur.thick = max(cur.thick, cross)
        }
        if !cur.idx.isEmpty { lines.append(cur) }
        let longest = lines.map { $0.len }.max() ?? 0
        var frames = [CGRect](repeating: .zero, count: sizes.count)
        var crossPos: CGFloat = 0
        for l in lines {
            var mainPos: CGFloat = center ? (longest - l.len) / 2 : 0
            for i in l.idx {
                let s = sizes[i]
                let main = vertical ? s.height : s.width, cross = vertical ? s.width : s.height
                let off = (l.thick - cross) / 2
                frames[i] = vertical
                    ? CGRect(x: crossPos + off, y: mainPos, width: s.width, height: s.height)
                    : CGRect(x: mainPos, y: crossPos + off, width: s.width, height: s.height)
                mainPos += main
            }
            crossPos += l.thick
        }
        let size = vertical ? CGSize(width: crossPos, height: longest) : CGSize(width: longest, height: crossPos)
        return Arranged(size: size, frames: frames)
    }
}

// MARK: - Pulsante a icona

/// Pulsante quadrato con icona (IconButton.java): 44 di lato, icona 20, raggio 10; attivo = accento tenue,
/// pallino colorato facoltativo in basso a destra, aspetto spento al 35%.
struct EIcon: View {
    let icon: String
    var label: String = ""
    var active = false
    var enabled = true
    var badge: ARGB? = nil
    var color: Color = LC.ink
    var size: CGFloat = 44
    let action: () -> Void
    var longPress: (() -> Void)? = nil

    var body: some View {
        if let longPress {
            face
                .contentShape(Rectangle())
                .onTapGesture { action() }
                .onLongPressGesture(minimumDuration: 0.45) {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    longPress()
                }
                .accessibilityElement()
                .accessibilityLabel(label.isEmpty ? icon : label)
                .accessibilityAddTraits(active ? [.isButton, .isSelected] : .isButton)
                .accessibilityAction { action() }
        } else {
            Button(action: action) { face }
                .buttonStyle(PressStyle(radius: 10))
                .accessibilityLabel(label.isEmpty ? icon : label)
                .accessibilityAddTraits(active ? .isSelected : [])
        }
    }

    private var face: some View {
        ZStack {
            if active { RoundedRectangle(cornerRadius: 10).fill(LC.accentSoft).padding(2) }
            IconView(icon, size: min(20, size - 4), color: active ? LC.accent : color)
            if let badge {
                Circle().fill(Color(argb: badge))
                    .overlay(Circle().strokeBorder(LC.surface, lineWidth: 1.5))
                    .frame(width: 8.4, height: 8.4)
                    .offset(x: 7.2, y: 7.2)
            }
        }
        .frame(width: size, height: size)
        .opacity(enabled ? 1 : 0.35)
    }
}

// MARK: - Pallini

/// Pallino di un colore nella dock (36×44, raggio 12, anello blu se scelto).
struct SwatchDot: View {
    let color: ARGB
    var selected = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            if selected { Circle().stroke(LC.accent, lineWidth: 2).frame(width: 32, height: 32) }
            Circle().fill(Color(argb: color)).frame(width: 24, height: 24)
            Circle().stroke(scheme == .dark ? Color.white.opacity(0.4) : Color.black.opacity(0.2), lineWidth: 1)
                .frame(width: 24, height: 24)
        }
        .frame(width: 36, height: 44)
        .contentShape(Rectangle())
    }
}

/// Pallino dello spessore (WidthDot): pieno per penna ed evidenziatore, cerchio vuoto per la gomma.
struct WidthDotView: View {
    let index: Int
    var selected = false
    var ring = false

    var body: some View {
        let r = 2.5 + CGFloat(index) * 2.5
        ZStack {
            if selected { RoundedRectangle(cornerRadius: 8).fill(LC.accentSoft).padding(.horizontal, 2).padding(.vertical, 8) }
            if ring {
                Circle().stroke(selected ? LC.accent : LC.ink, lineWidth: 1.5).frame(width: 2 * r - 1.5, height: 2 * r - 1.5)
            } else {
                Circle().fill(selected ? LC.accent : LC.ink).frame(width: 2 * r, height: 2 * r)
            }
        }
        .frame(width: 36, height: 44)
        .contentShape(Rectangle())
    }
}

/// Anteprima di un tratto (tipo di penna) disegnata con il Renderer della tela.
struct StrokeSample: View {
    let style: UInt8
    let color: ARGB
    var width: CGFloat = 5
    var points = 40

    var body: some View {
        Canvas { ctx, size in
            let s = Stroke()
            s.style = style
            s.color = color
            s.width = width
            let n = max(4, points)
            for i in 0...n {
                let t = CGFloat(i) / CGFloat(n)
                s.add(8 + t * 144, 20 + sin(t * .pi * 2) * 9, 0.25 + 0.75 * sin(t * .pi))
            }
            let k = size.width / 160
            ctx.withCGContext { cg in
                cg.scaleBy(x: k, y: k)
                cg.translateBy(x: 0, y: (size.height / k - 40) / 2)
                UIGraphicsPushContext(cg)
                Renderer.drawStroke(cg, s, Renderer.Options())
                UIGraphicsPopContext()
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Separatori

/// Separatore della dock: verticale nella dock orizzontale, orizzontale in quella ai lati.
struct DockSep: View {
    var vertical: Bool
    var body: some View {
        Rectangle().fill(LC.line)
            .frame(width: vertical ? 28 : 1, height: vertical ? 1 : 28)
            .padding(vertical ? .vertical : .horizontal, 8)
    }
}

// MARK: - Menu a comparsa

/// Contenitore dei menu a comparsa: largo `width`, scorre se è più alto dello spazio.
struct MenuBox<Content: View>: View {
    var width: CGFloat = 300
    var maxHeight: CGFloat = 640
    @ViewBuilder var content: () -> Content
    @State private var contentH: CGFloat = 0

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 0) { content() }
                .padding(.horizontal, 4).padding(.top, 4).padding(.bottom, 8)
                .background(GeometryReader { g in Color.clear.preference(key: MenuHeightKey.self, value: g.size.height) })
        }
        .onPreferenceChange(MenuHeightKey.self) { contentH = $0 }
        .frame(width: width, height: contentH > 0 ? min(contentH, maxHeight) : nil)
        .trattoSheetBackground(LC.surface)
    }
}

private struct MenuHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// Titoletto di una sezione del menu.
struct MenuHeading: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.tMedium(12)).foregroundColor(LC.muted)
            .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 4)
    }
}

struct MenuDivider: View {
    var body: some View { Rectangle().fill(LC.line).frame(height: 1).padding(.horizontal, 12).padding(.vertical, 4) }
}

/// Riga del menu con icona, titolo, sottotitolo facoltativo e spunta a destra se attiva (menuRow/menuItem).
struct MenuRow: View {
    var icon: String?
    let title: String
    var sub: String? = nil
    var on = false
    var color: Color = LC.ink
    var font: Font? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 0) {
                if let icon {
                    IconView(icon, size: 18, color: on ? LC.accent : color == LC.ink ? LC.muted : color)
                        .padding(.trailing, 12)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(font ?? (on ? .tMedium(16) : .t(16))).foregroundColor(on ? LC.accent : color)
                        .fixedSize(horizontal: false, vertical: true)
                    if let sub { Text(sub).font(.t(12)).foregroundColor(LC.muted).fixedSize(horizontal: false, vertical: true) }
                }
                Spacer(minLength: 0)
                if on { IconView("check", size: 18, color: LC.accent).padding(.leading, 8) }
            }
            .padding(.horizontal, 12).padding(.vertical, 4)
            .frame(minHeight: 48)
            .background(RoundedRectangle(cornerRadius: 12).fill(on ? LC.accentSoft : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(radius: 12))
        .accessibilityLabel(sub != nil ? "\(title), \(sub!)" : title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Riga con titolo e interruttore; tutta la riga si tocca (menuSwitch).
struct MenuSwitch: View {
    let title: String
    let on: Bool
    let change: (Bool) -> Void

    var body: some View {
        Button { change(!on) } label: {
            HStack {
                Text(title).font(.t(16)).foregroundColor(LC.ink)
                Spacer(minLength: 8)
                Toggle("", isOn: .constant(on)).labelsHidden().tint(LC.accent).allowsHitTesting(false)
            }
            .padding(.leading, 12).padding(.trailing, 8).frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(radius: 12))
        .accessibilityLabel(title)
        .accessibilityValue(on ? "Attivo" : "Disattivo")
    }
}

// MARK: - Chip e testi delle opzioni

/// Chip della fascia delle opzioni (optChip): alto 32, raggio 16, accento tenue se attivo.
struct OptChip: View {
    let label: String
    var on = false
    var color: Color? = nil
    var font: Font? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(font ?? (on ? .tMedium(14) : .t(14)))
                .foregroundColor(color ?? (on ? LC.accent : LC.ink))
                .lineLimit(1).fixedSize()
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(Capsule().fill(on ? LC.accentSoft : LC.surface))
                .overlay(Capsule().strokeBorder(on ? Color.clear : LC.line, lineWidth: 1))
                .contentShape(Capsule())
        }
        .buttonStyle(PressStyle(radius: 16))
        .padding(.trailing, 8)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct OptLabel: View {
    let text: String
    init(_ t: String) { text = t }
    var body: some View { Text(text).font(.tMedium(12)).foregroundColor(LC.muted).lineLimit(1).fixedSize().padding(.trailing, 8) }
}

struct OptHint: View {
    let text: String
    init(_ t: String) { text = t }
    var body: some View { Text(text).font(.t(12)).foregroundColor(LC.muted).lineLimit(1).fixedSize().padding(.leading, 4) }
}

struct OptValue: View {
    let text: String
    init(_ t: String) { text = t }
    var body: some View { Text(text).font(.tMono(12)).foregroundColor(LC.ink).frame(minWidth: 36) }
}

struct OptSep: View {
    var body: some View { Rectangle().fill(LC.line).frame(width: 1, height: 24).padding(.leading, 8).padding(.trailing, 16) }
}

// MARK: - Contenitori galleggianti

extension View {
    /// Pillola galleggiante (floatingPill): superficie, bordo sottile, raggio 26.
    func floatingPill(radius: CGFloat = 26) -> some View {
        self.padding(4).trattoGlass(.rounded(radius), interactive: true)
    }

    /// Popover che resta tale anche su iPhone (iOS 16.4+), altrimenti diventa un foglio.
    @ViewBuilder func compactPopover() -> some View {
        if #available(iOS 16.4, *) { self.presentationCompactAdaptation(.popover) } else { self }
    }
}

/// Tempo come Ui.time di Android: m:ss.
func timeString(_ ms: Int64) -> String {
    let s = max(0, ms) / 1000
    return String(format: "%d:%02d", s / 60, s % 60)
}

/// Luminanza relativa (WCAG) di un colore ARGB.
func relLuminance(_ c: ARGB) -> Double {
    func ch(_ v: ARGB) -> Double {
        let x = Double(v & 255) / 255
        return x <= 0.03928 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * ch(c >> 16) + 0.7152 * ch(c >> 8) + 0.0722 * ch(c)
}
