import SwiftUI

/// Collega l'assistente di studio e l'indice della scrittura a mano alla libreria (da chiamare all'avvio, in Glue).
@MainActor
enum StudyGlue {
    static func install() {
        LibraryHooks.studyView = { AnyView(StudyView()) }
        LibraryHooks.contentMatch = { note, q in StudyIndex.contentMatch(note, q) }
        // le note che non hanno ancora l'indice (precedenti, importate) vengono lette in background
        StudyIndex.backfill()
    }
}
