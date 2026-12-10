import SwiftUI

/// Entrata dell'app: la libreria come schermata iniziale, con il tema scelto nelle impostazioni (ThemePref).
@main
struct TrattoApp: App {
    @AppStorage("theme") private var theme = 0

    init() {
        Settings.registerDefaults()
        _ = Store.shared
        Glue.install()
    }

    var body: some Scene {
        WindowGroup {
            LibraryView()
                .onAppear { applyThemePref(theme) }
                .onChange(of: theme) { v in applyThemePref(v) }
        }
    }
}
