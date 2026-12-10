import SwiftUI
import UIKit

// Interfaccia di Google Drive (porting di CloudUi.java): sezione delle impostazioni, collegamento dell'account,
// opzioni di backup, backup a mano, ripristino delle note scelte, messaggi e attesa.

/// Nome del dispositivo nei testi ("tablet" su Android).
private var deviceName: String { UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone" }

// MARK: - Sezione delle impostazioni

/// Sezione «Google Drive» di Impostazioni (buildCloudSections di SettingsActivity).
struct DriveSettingsSection: View {
    /// La libreria va ricaricata (dopo un ripristino).
    var notesChanged: () -> Void

    @ObservedObject private var scheduler = DriveScheduler.shared
    @State private var panel: DrivePanel?
    @State private var confirmOff = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsSection("Google Drive") { rows }
        }
        .sheet(item: $panel) { p in
            switch p {
            case .options(let first):
                DriveOptionsSheet(first: first) { if first { backupNow() } }
                    .tint(LC.accent)
            case .restore(let list):
                DriveRestoreSheet(list: list) { doRestore($0) }
                    .tint(LC.accent)
            }
        }
        .alert("Scollegare Google Drive?", isPresented: $confirmOff) {
            Button("Annulla", role: .cancel) {}
            Button("Scollega", role: .destructive) {
                Task { await DriveBackup.disconnect() }
            }
        } message: {
            Text("Il backup automatico si ferma; i file già caricati restano nella cartella «Tratto» del Drive.\n\n"
                 + "Tratto rinuncia anche al permesso di accedere al tuo Drive: per ricollegarlo servirà di nuovo il consenso.")
        }
    }

    @ViewBuilder
    private var rows: some View {
        let _ = scheduler.rev
        if !DriveConfig.isConfigured {
            SettingsRow(title: "Collega Google Drive", summary: "Google Drive non è ancora configurato in questa versione")
                .opacity(0.5)
                .accessibilityElement(children: .combine)
        } else if !DriveBackup.connected {
            Button { connect() } label: {
                SettingsRow(title: "Collega Google Drive",
                            summary: "Backup delle note nella cartella «Tratto» del tuo Drive. Tratto vede solo i file che crea lui.",
                            chevron: true)
            }
            .buttonStyle(PressStyle(radius: 0))
        } else {
            SettingsRow(title: "Account", value: DriveBackup.email)
            Divider2()
            Button { panel = .options(first: false) } label: {
                SettingsRow(title: "Opzioni di backup",
                            summary: DriveBackup.modeNames[DriveBackup.mode] + (DriveBackup.wifiOnly ? " · solo Wi‑Fi" : ""),
                            chevron: true)
            }
            .buttonStyle(PressStyle(radius: 0))
            Divider2()
            Button { backupNow() } label: {
                SettingsRow(title: "Esegui il backup ora", summary: lastSummary, chevron: true)
            }
            .buttonStyle(PressStyle(radius: 0))
            Divider2()
            Button { restore() } label: {
                SettingsRow(title: "Ripristina da Drive", summary: "Scegli quali note riportare sull'\(deviceName)", chevron: true)
            }
            .buttonStyle(PressStyle(radius: 0))
            Divider2()
            Button { confirmOff = true } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Scollega Google Drive").font(.t(16)).foregroundColor(LC.danger)
                        Text("I backup già fatti restano sul tuo Drive").font(.t(14)).foregroundColor(LC.muted)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .frame(minHeight: 56)
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(radius: 0))
        }
    }

    private var lastSummary: String {
        if scheduler.running { return "Backup in corso…" }
        let err = DriveBackup.lastError, last = DriveBackup.lastRun
        if !err.isEmpty { return "Ultimo tentativo non riuscito: " + err }
        if last == 0 { return "Nessun backup ancora" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "it_IT")
        f.dateFormat = "d MMM yyyy, HH:mm"
        return "Ultimo backup: " + f.string(from: Date(timeIntervalSince1970: Double(last) / 1000))
    }

    // MARK: azioni

    private var overlay: CloudOverlay { CloudOverlay.shared }

    /// Accesso a Google e permesso per Drive; al primo collegamento si scelgono le opzioni e parte il backup.
    private func connect() {
        Task {
            do {
                _ = try await DriveAuth.shared.signIn()
                let email = (try? await Drive.email()) ?? ""
                let fe = email.isEmpty ? "Account Google" : email
                let first = !DriveBackup.configured
                DriveBackup.onConnected(email: fe)
                overlay.toast("Google Drive collegato: " + fe)
                if first { panel = .options(first: true) }
            } catch DriveError.cancelled {
                overlay.toast("Collegamento a Drive annullato")
            } catch DriveError.denied {
                overlay.toast("Google non ha concesso l'accesso a Drive")
            } catch {
                overlay.toast("Accesso a Google Drive non riuscito: " + DriveNet.explain(error))
            }
        }
    }

    private func backupNow() {
        guard DriveScheduler.shared.online else { overlay.toast("Nessuna connessione a internet"); return }
        overlay.busy("Backup su Drive", "Preparazione…")
        Task {
            do {
                let n = try await DriveScheduler.shared.manual {
                    try await DriveBackup.run { m in Task { @MainActor in CloudOverlay.shared.message(m) } }
                }
                overlay.done()
                overlay.toast(n == 0 ? "Già tutto salvato su Drive" : n == 1 ? "1 nota salvata su Drive" : "\(n) note salvate su Drive")
            } catch DriveError.needsConsent {
                overlay.done()
                connect()
            } catch {
                overlay.done()
                overlay.toast("Backup non riuscito: " + DriveNet.explain(error))
            }
        }
    }

    private func restore() {
        guard DriveScheduler.shared.online else { overlay.toast("Nessuna connessione a internet"); return }
        overlay.busy("Ripristino da Drive", "Leggo i backup su Drive…")
        Task {
            do {
                let list = try await DriveBackup.listBackups()
                overlay.done()
                if list.isEmpty { overlay.toast("Nessun backup di Tratto su questo Drive"); return }
                panel = .restore(list)
            } catch DriveError.needsConsent {
                overlay.done()
                connect()
            } catch {
                overlay.done()
                overlay.toast("Impossibile leggere Drive: " + DriveNet.explain(error))
            }
        }
    }

    private func doRestore(_ chosen: [DriveBackup.RemoteBackup]) {
        guard !chosen.isEmpty else { return }
        overlay.busy("Ripristino da Drive", "")
        Task {
            do {
                let n = try await DriveScheduler.shared.manual {
                    try await DriveBackup.restore(chosen) { m in Task { @MainActor in CloudOverlay.shared.message(m) } }
                }
                overlay.done()
                overlay.toast(n == 1 ? "1 nota ripristinata" : "\(n) note ripristinate")
                notesChanged()
            } catch {
                overlay.done()
                overlay.toast("Ripristino non riuscito: " + DriveNet.explain(error))
                notesChanged()
            }
        }
    }
}

enum DrivePanel: Identifiable {
    case options(first: Bool)
    case restore([DriveBackup.RemoteBackup])

    var id: String {
        switch self {
        case .options(let f): return "options\(f)"
        case .restore: return "restore"
        }
    }
}

// MARK: - Opzioni di backup

/// Quando fare il backup e con quale rete. first = mostrata subito dopo il collegamento.
struct DriveOptionsSheet: View {
    let first: Bool
    var onSave: () -> Void
    @State private var mode = DriveBackup.mode
    @State private var wifi = DriveBackup.wifiOnly
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if first {
                        Text("Nel tuo Drive troverai la cartella «Tratto» con dentro «PDF», le note da aprire ovunque, e «Backup», "
                             + "i file per ripristinarle in Tratto; con le stesse cartelle dell'app. Scegli come:")
                            .font(.t(14)).foregroundColor(LC.muted)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 12).padding(.bottom, 4)
                    }
                    heading("Quando fare il backup")
                    ForEach(DriveBackup.modeNames.indices, id: \.self) { i in
                        DriveChoiceRow(title: DriveBackup.modeNames[i], sub: DriveBackup.modeHints[i], on: mode == i) { mode = i }
                    }
                    heading("Rete")
                    DriveChoiceRow(title: "Qualsiasi connessione", sub: nil, on: !wifi) { wifi = false }
                    DriveChoiceRow(title: "Solo con Wi‑Fi", sub: "Non usa i dati mobili", on: wifi) { wifi = true }
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .background(LC.surface)
            .navigationTitle(first ? "Backup su Google Drive" : "Opzioni di backup")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !first {
                    ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() }.foregroundColor(LC.ink) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(first ? "Inizia il backup" : "Salva") {
                        DriveBackup.setOptions(mode: mode, wifiOnly: wifi)
                        dismiss()
                        onSave()
                    }
                    .foregroundColor(LC.accent)
                }
            }
        }
        .interactiveDismissDisabled(first)
    }

    private func heading(_ s: String) -> some View {
        Text(s).font(.tMedium(14)).foregroundColor(LC.muted)
            .padding(.horizontal, 12).padding(.top, 16).padding(.bottom, 4)
    }
}

/// Riga di scelta singola: cerchio pieno se attiva (choiceRow di CloudUi).
private struct DriveChoiceRow: View {
    let title: String
    let sub: String?
    let on: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                ZStack {
                    Circle().strokeBorder(on ? LC.accent : LC.muted, lineWidth: 2)
                    if on { Circle().fill(LC.accent).padding(5) }
                }
                .frame(width: 20, height: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(on ? .tMedium(16) : .t(16)).foregroundColor(on ? LC.accent : LC.ink)
                    if let sub { Text(sub).font(.t(12)).foregroundColor(LC.muted) }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(minHeight: 48)
            .background(RoundedRectangle(cornerRadius: 10).fill(on ? LC.accentSoft : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(radius: 10))
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - Ripristino

/// Note da ripristinare: quelle già presenti sono escluse in partenza e, se scelte, vengono copiate.
struct DriveRestoreSheet: View {
    let list: [DriveBackup.RemoteBackup]
    var onRestore: ([DriveBackup.RemoteBackup]) -> Void
    @State private var checked: Set<String> = []
    @Environment(\.dismiss) private var dismiss

    init(list: [DriveBackup.RemoteBackup], onRestore: @escaping ([DriveBackup.RemoteBackup]) -> Void) {
        self.list = list
        self.onRestore = onRestore
        _checked = State(initialValue: Set(list.filter { !$0.existsLocally }.map { $0.fileId }))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(list) { b in
                        row(b)
                        if b.fileId != list.last?.fileId { Divider2() }
                    }
                }
                .background(RoundedRectangle(cornerRadius: Theme.radius).fill(LC.surface))
                .overlay(RoundedRectangle(cornerRadius: Theme.radius).strokeBorder(LC.line, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: Theme.radius))
                .padding(16)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .background(LC.bg)
            .navigationTitle("Note da ripristinare")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annulla") { dismiss() }.foregroundColor(LC.ink) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ripristina") {
                        let chosen = list.filter { checked.contains($0.fileId) }
                        dismiss()
                        // la finestra di attesa compare dopo la chiusura del foglio
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { onRestore(chosen) }
                    }
                    .disabled(checked.isEmpty)
                    .foregroundColor(checked.isEmpty ? LC.faint : LC.accent)
                }
                ToolbarItem(placement: .bottomBar) {
                    Button(checked.count == list.count ? "Deseleziona tutte" : "Seleziona tutte") {
                        checked = checked.count == list.count ? [] : Set(list.map { $0.fileId })
                    }
                    .foregroundColor(LC.ink)
                }
            }
        }
    }

    private func row(_ b: DriveBackup.RemoteBackup) -> some View {
        let on = checked.contains(b.fileId)
        return Button {
            if on { checked.remove(b.fileId) } else { checked.insert(b.fileId) }
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 5).fill(on ? LC.accent : .clear)
                    RoundedRectangle(cornerRadius: 5).strokeBorder(on ? LC.accent : LC.muted, lineWidth: 2)
                    if on { IconView("check", size: 16, color: LC.onAccent) }
                }
                .frame(width: 22, height: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Text(b.name).font(.t(16)).foregroundColor(LC.ink).lineLimit(2)
                    if b.existsLocally {
                        Text("Già su questo \(deviceName): verrà copiata").font(.t(13)).foregroundColor(LC.muted)
                    }
                }
                Spacer(minLength: 8)
                if b.size > 0 {
                    Text(ByteCountFormatter.string(fromByteCount: b.size, countStyle: .file))
                        .font(.t(13)).foregroundColor(LC.faint)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle(radius: 0))
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - Messaggi e attesa

/// Messaggi brevi e finestra di avanzamento sopra tutto (Toast e Busy di Android), in una finestra propria:
/// così si vedono anche sopra le impostazioni e i fogli aperti.
@MainActor
final class CloudOverlay: ObservableObject {
    static let shared = CloudOverlay()

    @Published fileprivate var toastText: String?
    @Published fileprivate var busyTitle: String?
    @Published fileprivate var busyMessage = ""

    private var window: OverlayWindow?
    private var toastTask: Task<Void, Never>?

    func toast(_ text: String) {
        attach()
        toastTask?.cancel()
        withAnimation(.easeOut(duration: 0.15)) { toastText = text }
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.2)) { self?.toastText = nil }
        }
    }

    /// Finestra di attesa non annullabile: blocca i tocchi finché non si chiama done().
    func busy(_ title: String, _ message: String) {
        attach()
        busyMessage = message
        withAnimation(.easeOut(duration: 0.15)) { busyTitle = title }
        window?.blocking = true
    }

    func message(_ text: String) { if busyTitle != nil { busyMessage = text } }

    func done() {
        withAnimation(.easeIn(duration: 0.15)) { busyTitle = nil }
        window?.blocking = false
    }

    private func attach() {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first else { return }
        if let w = window, w.windowScene === scene { applyTheme(w); return }
        let w = OverlayWindow(windowScene: scene)
        w.windowLevel = .alert + 1
        w.backgroundColor = .clear
        let host = UIHostingController(rootView: CloudOverlayView(overlay: self))
        host.view.backgroundColor = .clear
        w.rootViewController = host
        applyTheme(w)
        w.isHidden = false
        window = w
    }

    private func applyTheme(_ w: UIWindow) {
        let v = ThemePref.value
        w.overrideUserInterfaceStyle = v == 1 ? .light : v == 2 ? .dark : .unspecified
    }
}

/// Finestra trasparente ai tocchi, tranne mentre c'è un'attesa in corso.
private final class OverlayWindow: UIWindow {
    var blocking = false

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        blocking ? super.hitTest(point, with: event) : nil
    }
}

private struct CloudOverlayView: View {
    @ObservedObject var overlay: CloudOverlay

    var body: some View {
        ZStack {
            if let title = overlay.busyTitle {
                Color.black.opacity(0.2).ignoresSafeArea()
                    .transition(.opacity)
                VStack(alignment: .leading, spacing: 14) {
                    Text(title).font(.tMedium(18)).foregroundColor(LC.ink)
                    HStack(spacing: 12) {
                        ProgressView().tint(LC.accent)
                        Text(overlay.busyMessage.isEmpty ? "Attendi…" : overlay.busyMessage)
                            .font(.t(15)).foregroundColor(LC.ink).lineLimit(3)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                }
                .padding(24)
                .frame(maxWidth: 380)
                .trattoGlass(.rounded(Theme.radiusLarge), lift: .high)
                .padding(24)
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .bottom) {
            if let t = overlay.toastText { ToastView(text: t) }
        }
    }
}
