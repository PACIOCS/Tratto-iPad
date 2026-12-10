import SwiftUI
import UIKit

/// Colori dell'interfaccia, gli stessi di Ui.java (tema chiaro e scuro).
/// Il blu (accent) si usa solo per ciò che è selezionato o per l'azione principale.
enum Theme {
    static let bg = dyn(0xFFF2F2F4, 0xFF121214)
    static let surface = dyn(0xFFFFFFFF, 0xFF1C1C1F)
    static let bar = dyn(0xFFFFFFFF, 0xFF1C1C1F)
    static let workspace = dyn(0xFFEBEBEE, 0xFF0C0C0E)
    static let ink = dyn(0xFF1C1C1F, 0xFFECECEF)
    static let muted = dyn(0xFF6C6C72, 0xFFA2A2AA)
    static let faint = dyn(0xFF9A9AA0, 0xFF6E6E76)
    static let accent = dyn(0xFF1E63C4, 0xFF79A8F2)
    static let accentSoft = dyn(0xFFE4EDF9, 0xFF1F2C40)
    static let line = dyn(0xFFE2E2E6, 0xFF2E2E33)
    static let danger = dyn(0xFFC0392B, 0xFFE5736A)
    static let record = danger
    static let contextBar = dyn(0xFF22262B, 0xFF2C2C31)
    /// Testo e icone sopra l'accento.
    static let onAccent = dyn(0xFFFFFFFF, 0xFF0E1A2E)
    static let ripple = dyn(0x1F000000, 0x29FFFFFF)

    /// Raggi degli angoli e spaziature coerenti in tutta l'app (versione 1.1).
    static let radiusSmall: CGFloat = 8, radius: CGFloat = 12, radiusLarge: CGFloat = 18
    static let gap: CGFloat = 8, pad: CGFloat = 16

    static func dyn(_ light: UInt32, _ dark: UInt32) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? UIColor(argb: dark) : UIColor(argb: light) }
    }
}

extension UIColor {
    convenience init(argb c: UInt32) {
        self.init(red: CGFloat((c >> 16) & 0xFF) / 255, green: CGFloat((c >> 8) & 0xFF) / 255,
                  blue: CGFloat(c & 0xFF) / 255, alpha: CGFloat((c >> 24) & 0xFF) / 255)
    }

    /// Colore come ARGB a 32 bit (formato dei file di Tratto).
    var argb: UInt32 {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        func c(_ v: CGFloat) -> UInt32 { UInt32(max(0, min(255, (v * 255).rounded()))) }
        return c(a) << 24 | c(r) << 16 | c(g) << 8 | c(b)
    }
}

extension Color {
    init(argb: UInt32) { self.init(uiColor: UIColor(argb: argb)) }
    init(_ ui: UIColor) { self.init(uiColor: ui) }
}

/// Preferenza del tema: 0 sistema, 1 chiaro, 2 scuro (come su Android).
enum ThemePref {
    static var value: Int {
        get { UserDefaults.standard.integer(forKey: "theme") }
        set { UserDefaults.standard.set(newValue, forKey: "theme") }
    }
    static var colorScheme: ColorScheme? { value == 1 ? .light : value == 2 ? .dark : nil }
}
