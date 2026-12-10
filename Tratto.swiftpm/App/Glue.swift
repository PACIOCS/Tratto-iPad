import SwiftUI

/// Collega tra loro le parti dell'app (libreria, fogli, editor) all'avvio.
@MainActor
enum Glue {
    static func install() {
        LibraryHooks.paperPicker = { i, wb, title, ok, done in
            AnyView(PaperPicker(template: i.template, paper: i.paper, sizeIndex: i.sizeIndex,
                                showSizes: !wb, tileableOnly: wb, title: title, confirmTitle: ok) { c in
                done(LibraryPaper(template: c.template, paper: c.paper, sizeIndex: c.sizeIndex))
            })
        }
        LibraryHooks.drawTemplate = { ctx, t, size, paper in
            Templates.drawPattern(ctx, template: t, paper: paper, w: size.width, h: size.height)
        }
        LibraryHooks.templateName = Templates.name
        // fogli che la libreria conosce: carte e modelli di Templates
        LibraryHooks.papers = zip(Templates.papers, Templates.paperNames).map { ($0, $1) }
        // media: PDF e scansione
        LibraryHooks.importPDF = { url, folder, title in try await PdfTools.importPDF(url, folder: folder, title: title) }
        LibraryHooks.exportPDF = { notes in
            var urls: [URL] = []
            for n in notes {
                let full = try Store.shared.load(id: n.id)
                urls.append(try PdfTools.exportPDF(full))
            }
            return urls
        }
        LibraryHooks.scanView = { folder, done in AnyView(ScanToNoteView(folder: folder, done: done)) }
        // studio: assistente, indice della scrittura e assistente dall'editor
        StudyGlue.install()
        EditorHooks.studyView = { id, page in AnyView(StudyView(noteId: id, page: page)) }
    }
}
