import SwiftUI
import UIKit
import VisionKit

// Fotocamera e scansione dei documenti (VisionKit al posto dello scanner di Google Play di DocScanner.java).

/// Fotocamera di sistema per aggiungere una foto alla nota.
struct CameraPicker: UIViewControllerRepresentable {
    let done: (UIImage?) -> Void

    static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let vc = UIImagePickerController()
        vc.sourceType = CameraPicker.isAvailable ? .camera : .photoLibrary
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(done) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (UIImage?) -> Void
        init(_ done: @escaping (UIImage?) -> Void) { self.done = done }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            done(info[.originalImage] as? UIImage)
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { done(nil) }
    }
}

/// Scanner dei documenti: raddrizza le pagine in automatico; done riceve le immagini (vuoto se annullato).
struct DocumentScanner: UIViewControllerRepresentable {
    let done: ([UIImage]) -> Void

    static var isAvailable: Bool { VNDocumentCameraViewController.isSupported }

    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let vc = VNDocumentCameraViewController()
        vc.delegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: VNDocumentCameraViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(done) }

    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let done: ([UIImage]) -> Void
        init(_ done: @escaping ([UIImage]) -> Void) { self.done = done }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            done((0..<scan.pageCount).map { scan.imageOfPage(at: $0) })
        }
        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { done([]) }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { done([]) }
    }
}

/// Scansione dalla libreria: le pagine diventano un PDF importato come nuova nota «Scansione <data>».
struct ScanToNoteView: View {
    let folder: String
    let done: (String?) -> Void
    @State private var busy = false
    @State private var failed = false

    var body: some View {
        ZStack {
            if DocumentScanner.isAvailable && !busy && !failed {
                DocumentScanner { images in finish(images) }.ignoresSafeArea()
            } else {
                VStack(spacing: 16) {
                    if busy {
                        ProgressView()
                        Text("Importazione…").font(.t(14)).foregroundColor(LC.muted)
                    } else {
                        IconView("scan", size: 40, color: LC.muted)
                        Text(failed ? "Impossibile importare la scansione" : "Scanner non disponibile su questo dispositivo")
                            .font(.t(16)).foregroundColor(LC.ink).multilineTextAlignment(.center)
                        Button("Chiudi") { done(nil) }.foregroundColor(LC.accent)
                    }
                }
                .padding(32)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(LC.surface.ignoresSafeArea())
            }
        }
    }

    private func finish(_ images: [UIImage]) {
        guard !images.isEmpty else { done(nil); return }
        busy = true
        Task { @MainActor in
            do {
                let url = try PdfTools.makePDF(from: images)
                defer { try? FileManager.default.removeItem(at: url) }
                let f = DateFormatter()
                f.locale = Locale(identifier: "it_IT")
                f.dateFormat = "d MMM yyyy"
                let id = try await PdfTools.importPDF(url, folder: folder, title: "Scansione " + f.string(from: Date()))
                done(id)
            } catch {
                busy = false
                failed = true
            }
        }
    }
}
