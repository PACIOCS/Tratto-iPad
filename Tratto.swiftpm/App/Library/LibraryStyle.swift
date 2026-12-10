import SwiftUI
import UIKit

/// Colori di Theme come Color SwiftUI (si adattano da soli al tema chiaro/scuro).
enum LC {
    static let bg = Color(uiColor: Theme.bg)
    static let surface = Color(uiColor: Theme.surface)
    static let bar = Color(uiColor: Theme.bar)
    static let workspace = Color(uiColor: Theme.workspace)
    static let ink = Color(uiColor: Theme.ink)
    static let muted = Color(uiColor: Theme.muted)
    static let faint = Color(uiColor: Theme.faint)
    static let accent = Color(uiColor: Theme.accent)
    static let accentSoft = Color(uiColor: Theme.accentSoft)
    static let line = Color(uiColor: Theme.line)
    static let danger = Color(uiColor: Theme.danger)
    static let contextBar = Color(uiColor: Theme.contextBar)
    static let onAccent = Color(uiColor: Theme.onAccent)
    static let ripple = Color(uiColor: Theme.ripple)
}

extension Font {
    /// Testo normale a dimensione fissa (sp di Android = pt).
    static func t(_ size: CGFloat) -> Font { .system(size: size) }
    /// Peso 500 per l'enfasi: la gerarchia la fanno dimensione e colore, non il grassetto.
    static func tMedium(_ size: CGFloat) -> Font { .system(size: size, weight: .medium) }
    static func tMono(_ size: CGFloat) -> Font { .system(size: size, design: .monospaced) }
}

/// Riscontro al tocco col colore unico dell'app (equivalente del ripple).
struct PressStyle: ButtonStyle {
    var radius: CGFloat = 10
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(RoundedRectangle(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).fill(configuration.isPressed ? LC.ripple : .clear))
    }
}

/// Pulsante quadrato con icona (IconButton.java): 44 di lato, icona 20, raggio 10; attivo = accento tenue.
struct IconButtonView: View {
    let icon: String
    var color: Color = LC.ink
    var active = false
    var size: CGFloat = 40
    var label: String = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                if active { RoundedRectangle(cornerRadius: 10).fill(LC.accentSoft).padding(2) }
                IconView(icon, size: min(20, size - 4), color: active ? LC.accent : color)
            }
            .frame(width: size, height: size)
        }
        .buttonStyle(PressStyle(radius: 10))
        .accessibilityLabel(label.isEmpty ? icon : label)
    }
}

/// Etichetta di un pulsante secondario con bordo, testo e icona facoltativa (textButton di MainActivity).
struct OutlineLabel: View {
    let text: String
    var icon: String?
    var color: Color = LC.ink

    var body: some View {
        HStack(spacing: 8) {
            if let icon { IconView(icon, size: 18, color: color) }
            Text(text).font(.t(14)).foregroundColor(color).lineLimit(1).fixedSize()
        }
        .padding(.leading, icon != nil ? 12 : 16)
        .padding(.trailing, 16)
        .frame(height: 40)
        .background(RoundedRectangle(cornerRadius: 10).fill(LC.surface))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(LC.line, lineWidth: 1))
    }
}

/// Icona per i menu di sistema (Menu, contextMenu): immagine template colorata dal sistema.
func menuIcon(_ name: String) -> Image {
    Image(uiImage: Icons.image(name, size: 20, color: .black, template: true))
}

/// Voce di menu con l'icona di Tratto.
struct MenuItem: View {
    let title: String
    let icon: String
    var danger = false
    let action: () -> Void

    init(_ title: String, _ icon: String, danger: Bool = false, action: @escaping () -> Void) {
        self.title = title; self.icon = icon; self.danger = danger; self.action = action
    }

    var body: some View {
        Button(role: danger ? .destructive : nil, action: action) {
            Label { Text(title) } icon: { menuIcon(icon) }
        }
    }
}

/// Messaggio breve in basso (Toast di Android).
struct ToastView: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.t(14))
            .foregroundColor(.white)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(Capsule().fill(LC.contextBar))
            .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
            .padding(.bottom, 32)
            .padding(.horizontal, 24)
            .transition(.opacity.combined(with: .move(edge: .bottom)))
            .allowsHitTesting(false)
    }
}

/// Linea sottile dell'interfaccia.
struct Hairline: View {
    var vertical = false
    var body: some View {
        Rectangle().fill(LC.line).frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
    }
}

/// Mostra il foglio di condivisione di sistema (AirDrop, «Salva in File», app…).
@MainActor
func presentShareSheet(_ urls: [URL], from source: CGRect? = nil) {
    guard let top = topViewController() else { return }
    let vc = UIActivityViewController(activityItems: urls, applicationActivities: nil)
    if let pop = vc.popoverPresentationController {
        pop.sourceView = top.view
        pop.sourceRect = source ?? CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 1, height: 1)
        pop.permittedArrowDirections = source == nil ? [] : .any
    }
    top.present(vc, animated: true)
}

@MainActor
func topViewController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let window = scenes.flatMap { $0.windows }.first { $0.isKeyWindow } ?? scenes.first?.windows.first
    var vc = window?.rootViewController
    while let p = vc?.presentedViewController { vc = p }
    return vc
}

/// Applica il tema scelto (0 sistema, 1 chiaro, 2 scuro) a tutte le finestre, UIKit compreso.
@MainActor
func applyThemePref(_ v: Int) {
    let style: UIUserInterfaceStyle = v == 1 ? .light : v == 2 ? .dark : .unspecified
    for s in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
        for w in s.windows { w.overrideUserInterfaceStyle = style }
    }
}
