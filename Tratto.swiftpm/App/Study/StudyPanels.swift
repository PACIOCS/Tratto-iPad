import SwiftUI
import UIKit

// MARK: - Storico e flashcard

/// Pannello con le due schede Chat / Flashcard. onPick chiude il pannello a comparsa (schermi stretti).
struct StudySidePanel: View {
    @ObservedObject var m: StudyModel
    var onPick: (() -> Void)?

    private static let dateFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "it_IT")
        f.dateFormat = "d MMM, HH:mm"
        return f
    }()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                tab("Chat", on: !m.showDecks) { m.showDecks = false }
                tab("Flashcard", on: m.showDecks) { m.showDecks = true }
            }
            .padding(.horizontal, 12).padding(.top, 12).padding(.bottom, 8)
            ScrollView {
                LazyVStack(spacing: 0) {
                    if m.showDecks { decks } else { chats }
                }
                .padding(.horizontal, 8).padding(.bottom, 12)
            }
        }
        .alert("Rinomina chat", isPresented: Binding(get: { m.renaming != nil }, set: { if !$0 { m.renaming = nil } })) {
            TextField("Nome", text: $m.renameText)
            Button("Annulla", role: .cancel) {}
            Button("Rinomina") { if let c = m.renaming { m.renameChat(c, m.renameText) } }
        }
    }

    /// Nel pannello a comparsa prima si chiude il pannello, poi si apre la finestra successiva.
    private func after(_ r: @escaping () -> Void) {
        guard let onPick else { r(); return }
        onPick()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { r() }
    }

    private func tab(_ label: String, on: Bool, _ r: @escaping () -> Void) -> some View {
        Button(action: r) {
            Text(label).font(on ? .tMedium(14) : .t(14)).foregroundColor(on ? LC.accent : LC.muted)
                .frame(maxWidth: .infinity).frame(height: 36)
                .background(RoundedRectangle(cornerRadius: 10).fill(on ? LC.accentSoft : .clear))
        }
        .buttonStyle(PressStyle(radius: 10))
    }

    @ViewBuilder
    private var chats: some View {
        if m.chats.isEmpty {
            empty("Le conversazioni compaiono qui, con tutto lo storico")
        } else {
            ForEach(m.chats, id: \.id) { c in
                let sub = (c.noteTitle.isEmpty ? "Domande libere" : c.noteTitle) + " · "
                    + Self.dateFmt.string(from: Date(timeIntervalSince1970: Double(c.updated) / 1000))
                Button { m.openChat(c); onPick?() } label: {
                    row(StudyModel.kindIcon(c), c.title, sub, on: c.id == m.chat.id)
                }
                .buttonStyle(PressStyle(radius: 10))
                .contextMenu {
                    MenuItem("Rinomina", "text") { m.renameText = c.title; m.renaming = c }
                    MenuItem("Elimina", "trash", danger: true) { m.deleteChat(c) }
                }
            }
        }
    }

    @ViewBuilder
    private var decks: some View {
        if m.decks.isEmpty {
            empty("Crea un mazzo con lo strumento Flashcard: lo ripassi qui con la ripetizione dilazionata")
        } else {
            ForEach(m.decks) { d in
                let due = d.dueCount
                Button { after { m.cover = .deck(d.id) } } label: {
                    row("copy", d.title, "\(d.cards.count) carte · " + (due > 0 ? "\(due) da ripassare" : "tutto ripassato"), on: false)
                }
                .buttonStyle(PressStyle(radius: 10))
                .contextMenu {
                    MenuItem("Crea nota", "pages") { after { m.deckToNote(d.id) } }
                    MenuItem("Elimina", "trash", danger: true) { m.deleteDeck(d) }
                }
            }
        }
    }

    private func row(_ icon: String, _ title: String, _ sub: String, on: Bool) -> some View {
        HStack(spacing: 12) {
            IconView(icon, size: 20, color: on ? LC.accent : LC.muted)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.t(14)).foregroundColor(on ? LC.accent : LC.ink).lineLimit(1)
                Text(sub).font(.t(12)).foregroundColor(LC.muted).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .frame(minHeight: 52)
        .background(RoundedRectangle(cornerRadius: 10).fill(on ? LC.accentSoft : .clear))
        .contentShape(Rectangle())
    }

    private func empty(_ s: String) -> some View {
        Text(s).font(.t(14)).foregroundColor(LC.muted)
            .padding(.horizontal, 12).padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Chiave API

/// Chiave API di Gemini (CloudUi.askGeminiKey): viene provata elencando i modelli, poi salvata nel Portachiavi.
struct GeminiKeySheet: View {
    var then: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var key = ""
    @State private var checking = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("Crea una chiave gratuita su Google AI Studio con il tuo account Google e incollala qui. "
                     + "Resta solo su questo dispositivo, nel Portachiavi.")
                    .font(.t(14)).foregroundColor(LC.muted)
                    .fixedSize(horizontal: false, vertical: true)
                SecureField("Chiave API", text: $key)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .font(.t(16))
                    .padding(.horizontal, 16).frame(height: 48)
                    .background(RoundedRectangle(cornerRadius: 10).fill(LC.bg))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(LC.line, lineWidth: 1))
                    .onSubmit(save)
                if let error { Text(error).font(.t(14)).foregroundColor(LC.danger) }
                Button { openURL(Gemini.keyURL) } label: { OutlineLabel(text: "Apri AI Studio", icon: "share") }
                    .buttonStyle(.plain)
                Spacer()
            }
            .padding(20)
            .background(LC.surface)
            .navigationTitle("Chiave API di Gemini")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() }.foregroundColor(LC.ink) }
                ToolbarItem(placement: .confirmationAction) {
                    if checking { ProgressView() } else {
                        Button("Salva", action: save).disabled(key.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !k.isEmpty, !checking else { return }
        checking = true
        error = nil
        Task {
            do {
                let ms = try await Gemini.listModels(key: k)
                Gemini.setApiKey(k)
                if !Gemini.auto && !ms.contains(where: { $0.name == Gemini.model }) { Gemini.model = "" }
                checking = false
                dismiss()
                then?()
            } catch {
                checking = false
                self.error = "Chiave non valida: " + Gemini.explain(error)
            }
        }
    }
}

// MARK: - Impostazioni dell'assistente

/// Impostazioni dell'assistente: motore (Apple Intelligence o Gemini), chiave e modello di Gemini, storico.
struct StudySettingsView: View {
    @ObservedObject var m: StudyModel
    @Environment(\.dismiss) private var dismiss
    @State private var keySheet = false
    @State private var rev = 0

    /// Riga di scelta del motore, con la spunta su quello in uso.
    private func engineRow(_ id: String, _ title: String, _ summary: String) -> some View {
        Button {
            StudyEngines.choice = id
            rev += 1
            m.objectWillChange.send()
            if id == StudyEngines.gemini && !Gemini.configured { keySheet = true }
        } label: {
            SettingsRow(title: title, summary: summary) {
                if StudyEngines.effectiveId == id { IconView("check", size: 20, color: LC.accent) }
            }
        }
        .buttonStyle(PressStyle(radius: 0))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    SettingsSection("Motore", first: true) {
                        engineRow(StudyEngines.gemini, "Gemini (chiave API)",
                                  "Predefinito. Modelli di Google nel cloud: legge anche le immagini delle pagine. "
                                    + "Basta una chiave gratuita di Google AI Studio: se un modello non è nel piano gratuito si usa da solo un «Flash»")
                        Divider2()
                        engineRow(StudyEngines.apple, "Apple Intelligence (sul dispositivo)",
                                  StudyEngines.appleUnavailableReason
                                    ?? "Facoltativo. Gratis e senza connessione: nulla esce dal dispositivo. Legge il testo riconosciuto dalla scrittura a mano")
                    }
                    SettingsSection("Gemini") {
                        Button { keySheet = true } label: {
                            SettingsRow(title: "Chiave API", summary: "Da Google AI Studio, con il tuo account Google",
                                        value: Gemini.configured ? "Impostata" : "Non impostata", chevron: true)
                        }
                        .buttonStyle(PressStyle(radius: 0))
                        Divider2()
                        NavigationLink { ModelPickView { rev += 1 } } label: {
                            SettingsRow(title: "Modello", summary: "Quelli «flash» sono veloci e hanno più uso gratuito",
                                        value: Gemini.modelLabel, chevron: true)
                        }
                        .buttonStyle(PressStyle(radius: 0))
                    }
                    if Gemini.configured {
                        Button { Gemini.setApiKey(""); rev += 1; m.objectWillChange.send() } label: {
                            Text("Rimuovi la chiave da questo dispositivo").font(.t(14)).foregroundColor(LC.danger)
                                .padding(.horizontal, 16).padding(.top, 16)
                        }
                        .buttonStyle(.plain)
                    }
                    SettingsSection("Storico e privacy") {
                        Button { m.confirmClearAll = true } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Elimina lo storico delle chat").font(.t(16)).foregroundColor(LC.danger)
                                    Text("Le flashcard restano").font(.t(14)).foregroundColor(LC.muted)
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 56)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle(radius: 0))
                        Divider2()
                        SettingsRow(title: "Cosa viene inviato",
                                    summary: "Con Apple Intelligence nulla esce dal dispositivo. Con Gemini le pagine scelte della nota "
                                        + "(come immagini, con il testo riconosciuto dalla scrittura) e i tuoi messaggi vanno all'API "
                                        + "Gemini di Google; con il livello gratuito Google può usarli per migliorare i suoi servizi.")
                    }
                }
                .id(rev)
                .frame(maxWidth: 720)
                .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 32)
                .frame(maxWidth: .infinity)
            }
            .background(LC.bg)
            .navigationTitle("Assistente di studio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(LC.bar, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    IconButtonView(icon: "back", label: "Indietro") { dismiss() }
                }
            }
            .sheet(isPresented: $keySheet) { GeminiKeySheet { rev += 1; m.objectWillChange.send() }.tint(LC.accent) }
            .alert("Eliminare tutte le chat?", isPresented: $m.confirmClearAll) {
                Button("Annulla", role: .cancel) {}
                Button("Elimina", role: .destructive) { m.clearAllChats() }
            } message: {
                Text("Lo storico delle conversazioni con l'assistente verrà cancellato.")
            }
        }
    }
}

/// Scelta del modello (CloudUi.chooseModel): automatico oppure uno dei modelli dell'ultima generazione.
struct ModelPickView: View {
    var onChange: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var models: [Gemini.ModelInfo]?
    @State private var error: String?
    @State private var current = Gemini.auto ? "" : Gemini.model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if !Gemini.configured {
                    note("Imposta prima la chiave API di Gemini")
                } else if let error {
                    note(error)
                } else if let models {
                    if models.isEmpty { note("Nessun modello disponibile") }
                    SettingsSection("Modello di Gemini", first: true) {
                        row("", "Automatico (consigliato): Flash o Pro in base alla richiesta")
                        ForEach(models, id: \.name) { mi in
                            Divider2()
                            row(mi.name, mi.label)
                        }
                    }
                } else {
                    HStack { Spacer(); ProgressView(); Spacer() }.padding(.top, 48)
                    note("Carico i modelli…").frame(maxWidth: .infinity)
                }
            }
            .frame(maxWidth: 720)
            .padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 32)
            .frame(maxWidth: .infinity)
        }
        .background(LC.bg)
        .navigationTitle("Modello")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func note(_ s: String) -> some View {
        Text(s).font(.t(14)).foregroundColor(LC.muted).padding(16)
    }

    private func row(_ name: String, _ label: String) -> some View {
        Button {
            Gemini.model = name
            current = name
            onChange()
            dismiss()
        } label: {
            HStack(spacing: 12) {
                Text(label).font(.t(16)).foregroundColor(LC.ink).multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                if current == name { IconView("check", size: 20, color: LC.accent) }
            }
            .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(radius: 0))
    }

    private func load() async {
        guard Gemini.configured, models == nil else { return }
        do {
            let ms = try await Gemini.listModels(key: Gemini.apiKey)
            // in automatico l'app sceglie a ogni richiesta; si possono fissare solo i modelli più recenti
            let newest = ms.map { Gemini.version($0.name) }.max() ?? 0
            models = ms.filter { Gemini.version($0.name) >= newest.rounded(.down) }
        } catch {
            self.error = Gemini.explain(error)
        }
    }
}
