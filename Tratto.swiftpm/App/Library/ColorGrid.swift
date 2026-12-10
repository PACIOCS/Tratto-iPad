import SwiftUI
import UIKit

/// Tavolozza completa a griglia (10 colonne, ColorGrid.java): una fila con i colori di Tratto, poi rossi e rosa,
/// arancioni e gialli, verdi, azzurri e blu, indaco e viola, viola e grigi, marroni e neutri.
/// Le caselle si allargano o si stringono con lo spazio disponibile.
struct ColorGrid: View {
    static let colors: [ARGB] = [
        // i toni di Tratto
        0xFF2F5D8A, 0xFF5B8A6B, 0xFFC0643F, 0xFFC9A03A, 0xFF7D4E7A, 0xFF5E6B78, 0xFFA8433F, 0xFF2F7F86, 0xFF8A6F5B, 0xFF3D3D45,
        0xFFA0124D, 0xFFC2185B, 0xFFE81E63, 0xFFEF5B8E, 0xFFF48FB1, 0xFFB71C1C, 0xFFD32F2F, 0xFFE8452C, 0xFFE57373, 0xFFEF9A9A,
        0xFFE65100, 0xFFEF6C00, 0xFFFB8C00, 0xFFFFA94D, 0xFFFFCC80, 0xFFF59E1B, 0xFFF9BE24, 0xFFFDE047, 0xFFFFEB6E, 0xFFFFF59D,
        0xFF1B5E20, 0xFF2E7D32, 0xFF43A047, 0xFF81C784, 0xFFA5D6A7, 0xFF004D40, 0xFF00695C, 0xFF00897B, 0xFF4DB6AC, 0xFF80CBC4,
        0xFF006978, 0xFF0097A7, 0xFF00BCD4, 0xFF4DD0E1, 0xFF80DEEA, 0xFF0D47A1, 0xFF1565C0, 0xFF1E88E5, 0xFF2196F3, 0xFF64B5F6,
        0xFF1A237E, 0xFF283593, 0xFF3949AB, 0xFF7986CB, 0xFF9FA8DA, 0xFF311B92, 0xFF4527A0, 0xFF5E35B1, 0xFF9575CD, 0xFFB39DDB,
        0xFF6A1B9A, 0xFF7B1FA2, 0xFF8E24AA, 0xFFBA68C8, 0xFFCE93D8, 0xFF263238, 0xFF37474F, 0xFF546E7A, 0xFF90A4AE, 0xFFB0BEC5,
        0xFF3E2723, 0xFF4E342E, 0xFF6D4C41, 0xFFA1887F, 0xFFBCAAA4, 0xFF111111, 0xFF424242, 0xFF9E9E9E, 0xFFE0E0E0, 0xFFFFFFFF,
    ]
    static let cols = 10

    var colors: [ARGB] = ColorGrid.colors
    @Binding var selected: ARGB
    /// Larghezza massima preferita (34 punti per casella, come su Android).
    var maxWidth: CGFloat = CGFloat(ColorGrid.cols) * 34

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { g in
            let cell = g.size.width / CGFloat(ColorGrid.cols)
            let r = min(cell * 0.42, 18)
            ZStack(alignment: .topLeading) {
                ForEach(Array(colors.enumerated()), id: \.offset) { i, col in
                    swatch(col, r: r)
                        .frame(width: cell, height: cell)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            UISelectionFeedbackGenerator().selectionChanged()
                            selected = col
                        }
                        .offset(x: CGFloat(i % ColorGrid.cols) * cell, y: CGFloat(i / ColorGrid.cols) * cell)
                        .accessibilityLabel(String(format: "Colore %06X", col & 0xFFFFFF))
                        .accessibilityAddTraits((col & 0xFFFFFF) == (selected & 0xFFFFFF) ? .isSelected : [])
                }
            }
        }
        .aspectRatio(CGFloat(ColorGrid.cols) / CGFloat(rows), contentMode: .fit)
        .frame(maxWidth: maxWidth)
        .accessibilityLabel("Tavolozza dei colori")
    }

    private var rows: Int { (colors.count + ColorGrid.cols - 1) / ColorGrid.cols }

    @ViewBuilder
    private func swatch(_ col: ARGB, r: CGFloat) -> some View {
        let surface = scheme == .dark ? 0xFF1C1C1F : 0xFFFFFFFF as ARGB
        ZStack {
            Circle().fill(Color(argb: col)).frame(width: 2 * r, height: 2 * r)
            // contorno per i colori che si confondono con lo sfondo della finestra
            if abs(ColorGrid.lum(col) - ColorGrid.lum(surface)) < 0.12 {
                Circle().strokeBorder(LC.line, lineWidth: 1).frame(width: 2 * r, height: 2 * r)
            }
            if (col & 0xFFFFFF) == (selected & 0xFFFFFF) {
                // segno di spunta, chiaro sui colori scuri e scuro su quelli chiari
                CheckMark(k: r * 0.42)
                    .stroke(ColorGrid.lum(col) > 0.6 ? Color(argb: 0xFF111111) : .white,
                            style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
                    .frame(width: 2 * r, height: 2 * r)
            }
        }
    }

    static func lum(_ c: ARGB) -> Double {
        (0.2126 * Double((c >> 16) & 0xFF) + 0.7152 * Double((c >> 8) & 0xFF) + 0.0722 * Double(c & 0xFF)) / 255
    }

    private struct CheckMark: Shape {
        let k: CGFloat
        func path(in r: CGRect) -> Path {
            var p = Path()
            let cx = r.midX, cy = r.midY
            p.move(to: CGPoint(x: cx - k, y: cy))
            p.addLine(to: CGPoint(x: cx - k * 0.25, y: cy + k * 0.7))
            p.addLine(to: CGPoint(x: cx + k, y: cy - k * 0.6))
            return p
        }
    }
}

/// Tavolozza più il colore personalizzato (addColorChooser di MainActivity): il personalizzato usa il ColorPicker di sistema.
struct ColorChooser: View {
    @Binding var color: ARGB
    @State private var custom = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ColorGrid(selected: $color)
            Button {
                withAnimation(.easeOut(duration: 0.15)) { custom.toggle() }
            } label: {
                Text(custom ? "Nascondi colore personalizzato" : "Colore personalizzato…")
                    .font(.tMedium(14)).foregroundColor(LC.accent)
            }
            .padding(.top, 12).padding(.bottom, 8)
            if custom {
                ColorPicker(selection: Binding(
                    get: { Color(argb: color) },
                    set: { color = 0xFF000000 | (UIColor($0).argb & 0xFFFFFF) }
                ), supportsOpacity: false) {
                    HStack(spacing: 12) {
                        RoundedRectangle(cornerRadius: 8).fill(Color(argb: color)).frame(height: 28)
                    }
                }
            }
        }
    }
}
