import CoreGraphics
import Foundation

/// Preferenze degli strumenti dell'editor (le prefs "tools" di Android) e punto della nota in cui si era
/// alla chiusura (le prefs "note_views"). Chiavi con il prefisso "tools." in UserDefaults.
enum ToolPrefs {
    private static var d: UserDefaults { .standard }
    private static func k(_ key: String) -> String { "tools." + key }

    static func has(_ key: String) -> Bool { d.object(forKey: k(key)) != nil }
    static func int(_ key: String, _ def: Int) -> Int { has(key) ? d.integer(forKey: k(key)) : def }
    static func bool(_ key: String, _ def: Bool) -> Bool { has(key) ? d.bool(forKey: k(key)) : def }
    static func float(_ key: String, _ def: CGFloat) -> CGFloat { has(key) ? CGFloat(d.double(forKey: k(key))) : def }
    static func argb(_ key: String, _ def: ARGB) -> ARGB {
        has(key) ? ARGB(truncatingIfNeeded: d.integer(forKey: k(key))) : def
    }
    static func set(_ key: String, _ v: Any) { d.set(v, forKey: k(key)) }
    static func setARGB(_ key: String, _ v: ARGB) { d.set(Int(Int32(bitPattern: v)), forKey: k(key)) }

    /// Elenco di colori lungo quanto def (altrimenti def).
    static func argbs(_ key: String, _ def: [ARGB]) -> [ARGB] {
        guard let s = d.string(forKey: k(key)) else { return def }
        let v = s.split(separator: ",").compactMap { Int64($0) }.map { ARGB(truncatingIfNeeded: $0) }
        return v.count == def.count ? v : def
    }
    static func setARGBs(_ key: String, _ v: [ARGB]) {
        d.set(v.map { String(Int32(bitPattern: $0)) }.joined(separator: ","), forKey: k(key))
    }
    /// Elenco libero di colori (colori recenti).
    static func argbList(_ key: String) -> [ARGB] {
        guard let s = d.string(forKey: k(key)) else { return [] }
        return s.split(separator: ",").compactMap { Int64($0) }.map { ARGB(truncatingIfNeeded: $0) }
    }

    static func floats(_ key: String, _ def: [CGFloat]) -> [CGFloat] {
        guard let s = d.string(forKey: k(key)) else { return def }
        let v = s.split(separator: ",").compactMap { Double($0) }.map { CGFloat($0) }
        return v.count == def.count ? v : def
    }
    static func setFloats(_ key: String, _ v: [CGFloat]) {
        d.set(v.map { String(Double($0)) }.joined(separator: ","), forKey: k(key))
    }

    // MARK: punto di vista delle note

    static func loadView(_ noteID: String) -> [CGFloat]? {
        guard let s = d.string(forKey: "noteView." + noteID) else { return nil }
        let p = s.split(separator: ",").compactMap { Double($0) }.map { CGFloat($0) }
        return p.count >= 3 ? p : nil
    }

    static func saveView(_ noteID: String, _ v: [CGFloat]?) {
        guard let v, v.count >= 3, !v.contains(where: { $0.isNaN || $0.isInfinite }) else { return }
        d.set(v.prefix(3).map { String(Double($0)) }.joined(separator: ","), forKey: "noteView." + noteID)
    }
}
