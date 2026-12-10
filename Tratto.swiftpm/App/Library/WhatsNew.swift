import SwiftUI

/// «Novità»: alla prima apertura dopo un aggiornamento mostra il changelog delle versioni nuove
/// (WhatsNew.java). Si può riaprire dalle impostazioni («Note della patch»).
enum WhatsNew {
    static var versionName: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.1" }
    static var versionCode: Int { Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 1 }

    /// Le novità da mostrare all'avvio (una volta per versione), oppure nil.
    static func pending() -> (title: String, markdown: String)? {
        let d = UserDefaults.standard
        let code = versionCode, name = versionName
        let seen = d.object(forKey: "seenVersionCode") as? Int ?? -1
        let seenName = d.string(forKey: "seenVersionName") ?? ""
        // stessa versione ma build diversa: conta il nome, così un nuovo numero di build non ripete la finestra
        if seen == code && seenName == name { return nil }
        d.set(code, forKey: "seenVersionCode")
        d.set(name, forKey: "seenVersionName")
        if seenName == name { return nil }
        let major = name.range(of: "^[0-9]+[.]0$", options: .regularExpression) != nil
        let fresh = seen < 0
        // prima installazione: solo il benvenuto delle versioni principali (1.0, 2.0…)
        if fresh && !major { return nil }
        let md = sections(from: name, until: fresh ? nil : seenName)
        if md.isEmpty { return nil }
        return (major ? "Benvenuto in Tratto \(name)" : "Novità di Tratto \(name)", md)
    }

    /// Le versioni del changelog, dalla più recente.
    static var versions: [String] {
        Changelog.markdown.components(separatedBy: "\n").filter { $0.hasPrefix("## ") }
            .map { String($0.dropFirst(3)).trimmingCharacters(in: .whitespaces) }
    }

    /// Sezioni "## versione": tutte (from nil), oppure dalla versione attuale fino a quella già vista (esclusa).
    static func sections(from: String?, until: String?) -> String {
        var vs: [String] = [], bodies: [String] = []
        for raw in Changelog.markdown.components(separatedBy: "\n") {
            var l = raw
            if l.hasPrefix("## ") { vs.append(String(l.dropFirst(3)).trimmingCharacters(in: .whitespaces)); bodies.append(""); continue }
            if bodies.isEmpty { continue }
            // i sottotitoli "#### Modifiche" diventano titoletti
            if l.hasPrefix("#### ") { l = "### " + l.dropFirst(5) }
            bodies[bodies.count - 1] += l + "\n"
        }
        var start = 0, end = vs.count
        if let from {
            guard let s = vs.firstIndex(of: from) else { return "" }
            start = s
            let stop = until.flatMap { $0.isEmpty ? nil : vs.firstIndex(of: $0) } ?? -1
            end = stop > start ? stop : start + 1
        }
        let single = end - start == 1 && from != nil
        var out = ""
        for i in start..<end {
            if !single { out += "# " + vs[i] + (i >= 3 ? " · obsoleta" : "") + "\n" }
            out += bodies[i].trimmingCharacters(in: .whitespacesAndNewlines) + "\n\n"
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Testo del changelog: titoli, titoletti, elenchi puntati e grassetti.
struct MarkdownText: View {
    let markdown: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(markdown.components(separatedBy: "\n").enumerated()), id: \.offset) { _, line in
                lineView(line)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func lineView(_ l: String) -> some View {
        if l.hasPrefix("### ") {
            Text(inline(String(l.dropFirst(4)))).font(.tMedium(14)).foregroundColor(LC.muted).padding(.top, 8)
        } else if l.hasPrefix("# ") {
            Text(inline(String(l.dropFirst(2)))).font(.tMedium(18)).foregroundColor(LC.ink).padding(.top, 12)
        } else if l.hasPrefix("- ") {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("•").font(.t(14)).foregroundColor(LC.muted)
                Text(inline(String(l.dropFirst(2)))).font(.t(14)).foregroundColor(LC.ink).lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else if l.trimmingCharacters(in: .whitespaces).isEmpty {
            Spacer().frame(height: 2)
        } else {
            Text(inline(l)).font(.t(14)).foregroundColor(LC.ink).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func inline(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
}

/// Finestra con le note di una o più versioni.
struct PatchNotesView: View {
    let title: String
    let markdown: String
    /// true = finestra all'avvio («Ho capito»).
    var single = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack { content }
    }

    var content: some View {
        ScrollView {
            MarkdownText(markdown: markdown).padding(.horizontal, 24).padding(.vertical, 8)
        }
        .background(LC.surface)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if single {
                ToolbarItem(placement: .confirmationAction) { Button("Ho capito") { dismiss() } }
            }
        }
    }
}

/// Dalle impostazioni: l'elenco di tutte le versioni, dall'ultima (quella installata) alla 0.1.
struct PatchNotesList: View {
    var body: some View {
        let versions = WhatsNew.versions
        let installed = WhatsNew.versionName
        ScrollView {
            VStack(spacing: 0) {
                link("Tutte le versioni", PatchNotesView(title: "Tutte le versioni", markdown: WhatsNew.sections(from: nil, until: nil)).content)
                ForEach(Array(versions.enumerated()), id: \.offset) { i, v in
                    // le ultime tre versioni sono attuali, quelle prima sono obsolete
                    let tag = v == installed ? "  ·  installata" : i >= 3 ? "  ·  obsoleta" : ""
                    Hairline().padding(.leading, 16)
                    link("Tratto " + v + tag, PatchNotesView(title: "Tratto " + v + (i >= 3 ? " (obsoleta)" : ""),
                                                             markdown: WhatsNew.sections(from: v, until: nil)).content)
                }
            }
            .background(RoundedRectangle(cornerRadius: 12).fill(LC.surface))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(LC.line, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .padding(16)
        }
        .background(LC.bg)
        .navigationTitle("Note della patch")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func link<D: View>(_ title: String, _ dest: D) -> some View {
        NavigationLink { dest } label: {
            HStack {
                Text(title).font(.t(16)).foregroundColor(LC.ink)
                Spacer()
                IconView("chevron_right", size: 20, color: LC.muted)
            }
            .padding(.horizontal, 16).frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(radius: 0))
    }
}
