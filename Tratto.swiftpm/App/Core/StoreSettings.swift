import Foundation
import UIKit

/// Preferenze dell'app in UserDefaults, con le stesse chiavi e gli stessi valori predefiniti di Settings.java.
/// Il tema sta in ThemePref (chiave "theme"). Le chiavi in più rispetto ad Android sono quelle di iPad/iPhone:
/// "fingerDraw", "pencilSqueeze", "pencilDoubleTap".
enum Settings {
    static let curveSoft = 0, curveNormal = 1, curveFirm = 2
    static let buttonEraser = 0, buttonHighlighter = 1, buttonLasso = 2, buttonNone = 3
    static let qualityLow = 0, qualityMedium = 1, qualityHigh = 2
    static let shapeHoldMin = 300, shapeHoldMax = 1500
    /// Uso del dito (come CanvasView.FINGER_* di Android).
    static let fingerAuto = 0, fingerDrawMode = 1, fingerNavigate = 2
    /// Lingue offerte per il riconoscimento della scrittura (tag BCP 47).
    static let inkLanguages = ["it", "en", "es", "fr", "de", "pt"]

    /// Azioni della squeeze della Pencil Pro (chiave "pencilSqueeze").
    static let squeezePalette = 0, squeezeEraser = 1, squeezeLasso = 2, squeezePrevious = 3, squeezeSystem = 4, squeezeNone = 5
    static let squeezeNames = ["Tavolozza rapida", "Gomma", "Lazo", "Strumento precedente",
                               "Come nelle impostazioni di sistema", "Nessuna azione"]
    /// Azioni del doppio tocco della Pencil 2ª gen e Pro (chiave "pencilDoubleTap").
    static let tapSystem = 0, tapEraser = 1, tapPrevious = 2, tapPalette = 3, tapNone = 4
    static let tapNames = ["Come nelle impostazioni di sistema", "Gomma", "Strumento precedente",
                           "Tavolozza rapida", "Nessuna azione"]

    static var d: UserDefaults { .standard }

    /// Valori predefiniti, registrati all'avvio (così @AppStorage e le letture qui sotto coincidono).
    static var defaults: [String: Any] {
        [
            "palmRejection": true, "fingerMode": fingerAuto, "pressure": true, "pressureCurve": curveNormal,
            "smoothing": 30, "stylusButton": buttonEraser, "eraserReturns": false, "shapeAuto": false,
            "shapeHoldMs": 600, "gestureUndo": true, "haptics": true, "darkPages": true, "hoverCursor": true,
            "autoAddPages": true, "defaultTemplate": Int(TemplateID.lines), "defaultPaper": Int(Int32(bitPattern: 0xFFFFFFFF)),
            "defaultSize": 0, "quickNew": false, "lowLatency": true, "showNoteTitle": true, "noteName": noteNameDefault,
            "defaultHorizontal": false, "audioQuality": qualityMedium, "keepScreenOn": true, "playbackFollow": true,
            "inkLanguage": "it", "indexing": true,
            "fingerDraw": UIDevice.current.userInterfaceIdiom == .phone,
            "pencilSqueeze": squeezePalette, "pencilDoubleTap": tapSystem,
            "theme": 0,
        ]
    }

    static func registerDefaults() { d.register(defaults: defaults) }

    private static func b(_ k: String) -> Bool { d.bool(forKey: k) }
    private static func i(_ k: String, _ lo: Int, _ hi: Int) -> Int { max(lo, min(hi, d.integer(forKey: k))) }
    private static func set(_ k: String, _ v: Any) { d.set(v, forKey: k) }

    // MARK: scrittura

    static var palmRejection: Bool { get { b("palmRejection") } set { set("palmRejection", newValue) } }
    /// Scrivi col dito: acceso, il dito disegna sempre; spento, disegna solo finché non si usa la Pencil.
    static var fingerDraw: Bool { get { b("fingerDraw") } set { set("fingerDraw", newValue) } }
    /// Come Settings.fingerMode di Android, ricavato da "Scrivi col dito".
    static var fingerMode: Int { fingerDraw ? fingerDrawMode : fingerAuto }
    static var pressure: Bool { get { b("pressure") } set { set("pressure", newValue) } }
    /// 0 morbida, 1 normale, 2 decisa.
    static var pressureCurve: Int { get { i("pressureCurve", 0, 2) } set { set("pressureCurve", newValue) } }
    /// 0…100.
    static var smoothing: Int { get { i("smoothing", 0, 100) } set { set("smoothing", max(0, min(100, newValue))) } }
    /// 0 gomma, 1 evidenziatore, 2 lazo, 3 nessuna azione.
    static var stylusButton: Int { get { i("stylusButton", 0, 3) } set { set("stylusButton", newValue) } }
    static var eraserReturns: Bool { get { b("eraserReturns") } set { set("eraserReturns", newValue) } }
    static var shapeAuto: Bool { get { b("shapeAuto") } set { set("shapeAuto", newValue) } }
    static var shapeHoldMs: Int {
        get { i("shapeHoldMs", shapeHoldMin, shapeHoldMax) }
        set { set("shapeHoldMs", max(shapeHoldMin, min(shapeHoldMax, newValue))) }
    }
    static var gestureUndo: Bool { get { b("gestureUndo") } set { set("gestureUndo", newValue) } }
    static var haptics: Bool { get { b("haptics") } set { set("haptics", newValue) } }
    /// In modalità scura le pagine chiare vengono mostrate con i colori invertiti.
    static var darkPages: Bool { get { b("darkPages") } set { set("darkPages", newValue) } }
    /// Anteprima della punta quando la Pencil è sopra lo schermo (hover).
    static var hoverCursor: Bool { get { b("hoverCursor") } set { set("hoverCursor", newValue) } }
    static var pencilSqueeze: Int { get { i("pencilSqueeze", 0, squeezeNames.count - 1) } set { set("pencilSqueeze", newValue) } }
    static var pencilDoubleTap: Int { get { i("pencilDoubleTap", 0, tapNames.count - 1) } set { set("pencilDoubleTap", newValue) } }

    // MARK: pagine

    static var autoAddPages: Bool { get { b("autoAddPages") } set { set("autoAddPages", newValue) } }
    static var defaultTemplate: Int32 { Int32(truncatingIfNeeded: d.integer(forKey: "defaultTemplate")) }
    static var defaultPaper: ARGB { ARGB(truncatingIfNeeded: d.integer(forKey: "defaultPaper")) }
    static var defaultSize: Int { i("defaultSize", 0, Page.sizes.count - 1) }
    static func setDefaultPaper(template: Int32, paper: ARGB, size: Int) {
        set("defaultTemplate", Int(template)); set("defaultPaper", Int(Int32(bitPattern: paper))); set("defaultSize", size)
    }
    static var quickNew: Bool { get { b("quickNew") } set { set("quickNew", newValue) } }
    static var lowLatency: Bool { get { b("lowLatency") } set { set("lowLatency", newValue) } }
    static var showNoteTitle: Bool { get { b("showNoteTitle") } set { set("showNoteTitle", newValue) } }
    static var defaultHorizontal: Bool { get { b("defaultHorizontal") } set { set("defaultHorizontal", newValue) } }

    // MARK: nome delle nuove note

    static let noteNameDefault = "Nota {data}"
    static var noteName: String {
        get {
            let s = d.string(forKey: "noteName") ?? noteNameDefault
            return s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? noteNameDefault : s
        }
        set { set("noteName", newValue.trimmingCharacters(in: .whitespacesAndNewlines)) }
    }

    /// Segnaposti del nome: italiano, inglese, esempio.
    static let nameTags: [(it: String, en: String, example: String)] = [
        ("{data}", "{date}", "8 dic 2026"),
        ("{ora}", "{time}", "14:32"),
        ("{ora-sec}", "{time-sec}", "14:32:05"),
        ("{giorno}", "{day}", "lunedì"),
        ("{gg}", "{dd}", "08"),
        ("{mese}", "{month}", "dicembre"),
        ("{mm}", "{mm}", "12"),
        ("{anno}", "{year}", "2026"),
        ("{aa}", "{yy}", "26"),
        ("{data-breve}", "{short-date}", "08/12/2026"),
        ("{iso}", "{iso}", "2026-12-08"),
        ("{settimana}", "{week}", "49"),
        ("{cartella}", "{folder}", "la cartella aperta"),
        ("{n}", "{n}", "numero della nota nella cartella"),
    ]

    /// Nome di una nuova nota dal modello (vedi nameTags); n è il numero della nota nella cartella.
    static func formatNoteName(_ tpl: String, folder: String, when: Date = Date(), n: Int = 1) -> String {
        let it = Locale(identifier: "it_IT")
        let fmts = ["d MMM yyyy", "HH:mm", "HH:mm:ss", "EEEE", "dd", "MMMM", "MM", "yyyy", "yy", "dd/MM/yyyy", "yyyy-MM-dd"]
        var cal = Calendar(identifier: .gregorian)
        cal.firstWeekday = 2
        cal.minimumDaysInFirstWeek = 4
        cal.locale = it
        var s = tpl
        for (idx, t) in nameTags.enumerated() {
            let v: String
            if idx < fmts.count {
                let f = DateFormatter()
                f.locale = it
                f.calendar = cal
                f.dateFormat = fmts[idx]
                v = f.string(from: when)
            } else if idx == fmts.count {
                v = String(cal.component(.weekOfYear, from: when))
            } else if idx == fmts.count + 1 {
                v = folder
            } else {
                v = String(n)
            }
            for tag in [t.it, t.en] {
                s = s.replacingOccurrences(of: tag, with: v, options: [.caseInsensitive])
            }
        }
        // senza cartella non restano trattini o spazi doppi
        s = s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        s = s.replacingOccurrences(of: "^[\\s\\-–·,]+|[\\s\\-–·,]+$", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        return s.isEmpty ? "Senza titolo" : s
    }

    // MARK: audio

    /// 0 = 64 kbps, 1 = 128 kbps, 2 = 192 kbps.
    static var audioQuality: Int { get { i("audioQuality", 0, 2) } set { set("audioQuality", newValue) } }
    static var audioBitrate: Int { audioQuality == qualityLow ? 64_000 : audioQuality == qualityHigh ? 192_000 : 128_000 }
    static var keepScreenOn: Bool { get { b("keepScreenOn") } set { set("keepScreenOn", newValue) } }
    static var playbackFollow: Bool { get { b("playbackFollow") } set { set("playbackFollow", newValue) } }

    // MARK: riconoscimento

    static var inkLanguage: String {
        get { let s = d.string(forKey: "inkLanguage") ?? "it"; return inkLanguages.contains(s) ? s : "it" }
        set { set("inkLanguage", newValue) }
    }
    static var indexing: Bool { get { b("indexing") } set { set("indexing", newValue) } }
}
