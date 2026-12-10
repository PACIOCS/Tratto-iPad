import SwiftUI

// Liquid Glass per i controlli galleggianti e le barre, in base al sistema:
// - iOS/iPadOS 26 e successivi: il vetro vero (glassEffect, GlassEffectContainer, glassEffectID, stili .glass);
// - sotto iOS 26: materiale traslucido con gli angoli e le ombre di Tratto;
// - con «Riduci trasparenza» o «Aumenta contrasto»: superfici opache del tema, con il bordo.
// Il blu di Tratto resta solo per la selezione e per l'azione principale.

/// Forma della superficie di vetro.
enum TrattoGlassShape {
    case capsule
    case circle
    case rounded(CGFloat)
    case rect

    var shape: AnyShape {
        switch self {
        case .capsule: return AnyShape(Capsule())
        case .circle: return AnyShape(Circle())
        case .rounded(let r): return AnyShape(RoundedRectangle(cornerRadius: r, style: .continuous))
        case .rect: return AnyShape(Rectangle())
        }
    }
}

/// Quanto si stacca dalla pagina la superficie nei ripieghi (ombra).
enum TrattoGlassLift {
    case none, low, high

    var radius: CGFloat { self == .none ? 0 : self == .low ? 2 : 8 }
    var y: CGFloat { self == .none ? 0 : self == .low ? 1 : 3 }
    var opacity: Double { self == .none ? 0 : self == .low ? 0.08 : 0.16 }
}

/// Come appare il vetro adesso.
enum TrattoGlassMode {
    case glass, material, opaque
}

extension EnvironmentValues {
    /// Modo del vetro secondo il sistema e le preferenze di accessibilità.
    var trattoGlassMode: TrattoGlassMode {
        if accessibilityReduceTransparency || colorSchemeContrast == .increased { return .opaque }
        if #available(iOS 26, *) { return .glass }
        return .material
    }
}

struct TrattoGlassModifier: ViewModifier {
    let shape: TrattoGlassShape
    let interactive: Bool
    let tint: Color?
    let lift: TrattoGlassLift
    /// Colore della superficie opaca (accessibilità) e della velatura del materiale.
    let surface: Color
    let border: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let s = shape.shape
        if reduceTransparency || contrast == .increased {
            content
                .background(s.fill(surface))
                .overlay(border ? s.stroke(contrast == .increased ? LC.ink.opacity(0.6) : LC.line, lineWidth: 1) : nil)
                .clipShape(s)
                .shadow(color: .black.opacity(lift.opacity), radius: lift.radius, y: lift.y)
        } else if #available(iOS 26, *) {
            content.glassEffect(glass, in: s)
        } else {
            content
                .background(s.fill(.regularMaterial))
                .background(s.fill(surface.opacity(0.35)))
                .overlay(border ? s.stroke(LC.line.opacity(0.7), lineWidth: 1) : nil)
                .clipShape(s)
                .shadow(color: .black.opacity(lift.opacity), radius: lift.radius, y: lift.y)
        }
    }

    @available(iOS 26, *)
    private var glass: Glass {
        var g = Glass.regular
        if let tint { g = g.tint(tint) }
        if interactive { g = g.interactive() }
        return g
    }
}

extension View {
    /// Superficie di vetro (Liquid Glass su iOS 26, materiale sotto, opaca con le preferenze di accessibilità).
    func trattoGlass(_ shape: TrattoGlassShape = .capsule, interactive: Bool = false, tint: Color? = nil,
                     lift: TrattoGlassLift = .low, surface: Color = LC.surface, border: Bool = true) -> some View {
        modifier(TrattoGlassModifier(shape: shape, interactive: interactive, tint: tint, lift: lift,
                                     surface: surface, border: border))
    }

    /// Identità per far trasformare il vetro da una forma all'altra dentro un TrattoGlassGroup (solo iOS 26).
    @ViewBuilder func trattoGlassID<ID: Hashable & Sendable>(_ id: ID, in ns: Namespace.ID) -> some View {
        if #available(iOS 26, *) { self.glassEffectID(id, in: ns) } else { self }
    }

    /// Sfondo dei fogli: su iOS 26 i fogli sono già di vetro e non vanno coperti.
    @ViewBuilder func trattoSheetBackground(_ color: Color) -> some View {
        if #available(iOS 26, *) { self } else { self.background(color) }
    }

    /// Stile dei pulsanti dell'azione principale: .glassProminent su iOS 26.
    @ViewBuilder func trattoPrimaryButton() -> some View {
        if #available(iOS 26, *) { self.buttonStyle(.glassProminent).tint(LC.accent) } else { self.buttonStyle(PressStyle(radius: 20)) }
    }
}

/// Raggruppa superfici di vetro vicine perché si fondano e si trasformino l'una nell'altra (iOS 26).
struct TrattoGlassGroup<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: () -> Content

    init(spacing: CGFloat = 12, @ViewBuilder content: @escaping () -> Content) {
        self.spacing = spacing
        self.content = content
    }

    var body: some View {
        if #available(iOS 26, *) {
            GlassEffectContainer(spacing: spacing) { content() }
        } else {
            content()
        }
    }
}
