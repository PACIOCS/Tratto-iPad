import AVFoundation
import QuartzCore
import UIKit

/// Registrazione dell'audio legata alla scrittura e riascolto (MediaRecorder/MediaPlayer di EditorActivity):
/// ogni tratto scritto durante la registrazione ricorda recId e timeMs; durante il riascolto i tratti non ancora
/// "scritti" sono sbiaditi e toccandone uno si salta a quel punto.
@MainActor
final class AudioController: NSObject, ObservableObject, AVAudioPlayerDelegate {
    // registrazione
    private var recorder: AVAudioRecorder?
    private(set) var recording: Note.Recording?
    private var recStart: CFTimeInterval = 0
    @Published private(set) var elapsedMs: Int64 = 0
    var isRecording: Bool { recorder != nil }

    // riascolto
    private var player: AVAudioPlayer?
    @Published private(set) var playing: Note.Recording?
    @Published private(set) var isPlaying = false
    @Published private(set) var positionMs: Int64 = 0
    @Published private(set) var durationMs: Int64 = 0
    private var timer: Timer?
    private var recTimer: Timer?

    /// Ogni avanzamento del riascolto (la tela ridisegna i tratti sbiaditi).
    var onTick: (() -> Void)?

    var recordingId: Int32 { recording.map { Int32($0.id) } ?? -1 }
    var recordingTimeMs: Int32 { Int32(clamping: Int64((CACurrentMediaTime() - recStart) * 1000)) }

    // MARK: - Registrazione

    /// Chiede il permesso del microfono (se serve) e avvia; completion(false) se non è stato possibile.
    func startRecording(note: Note, completion: @escaping (Bool, String?) -> Void) {
        let session = AVAudioSession.sharedInstance()
        let go: (Bool) -> Void = { [weak self] granted in
            DispatchQueue.main.async {
                guard let self else { return }
                guard granted else { completion(false, "Serve il permesso del microfono per registrare"); return }
                completion(self.begin(note: note), "Impossibile avviare la registrazione")
            }
        }
        switch session.recordPermission {
        case .granted: go(true)
        case .denied: go(false)
        default: session.requestRecordPermission { go($0) }
        }
    }

    private func begin(note: Note) -> Bool {
        if isPlaying { player?.pause(); isPlaying = false; stopTimer() }
        let id = note.nextRecId
        let r = Note.Recording(id: id, file: "rec_\(id).m4a", durationMs: 0, created: Store.nowMs())
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
            try session.setActive(true)
            let settings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: Settings.audioBitrate,
            ]
            let rec = try AVAudioRecorder(url: note.file(r.file), settings: settings)
            guard rec.record() else { return false }
            note.nextRecId += 1
            recorder = rec
            recording = r
            recStart = CACurrentMediaTime()
            elapsedMs = 0
            if Settings.keepScreenOn { UIApplication.shared.isIdleTimerDisabled = true }
            recTimer?.invalidate()
            recTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.tickRecording() }
            }
            return true
        } catch {
            print("Tratto: registrazione non avviata", error)
            return false
        }
    }

    private func tickRecording() {
        guard recorder != nil else { return }
        elapsedMs = Int64((CACurrentMediaTime() - recStart) * 1000)
    }

    /// Ferma la registrazione e la aggiunge alla nota; restituisce la registrazione salvata.
    @discardableResult
    func stopRecording(note: Note) -> Note.Recording? {
        guard let rec = recorder, var r = recording else { return nil }
        rec.stop()
        recorder = nil
        recording = nil
        r.durationMs = Int64((CACurrentMediaTime() - recStart) * 1000)
        note.recordings.append(r)
        recTimer?.invalidate(); recTimer = nil
        UIApplication.shared.isIdleTimerDisabled = false
        elapsedMs = 0
        return r
    }

    // MARK: - Riascolto

    func load(_ r: Note.Recording, note: Note) -> Bool {
        player?.stop()
        player = nil
        isPlaying = false
        stopTimer()
        playing = r
        do {
            let session = AVAudioSession.sharedInstance()
            if recorder == nil { try? session.setCategory(.playback, mode: .default) }
            try? session.setActive(true)
            let p = try AVAudioPlayer(contentsOf: note.file(r.file))
            p.delegate = self
            p.prepareToPlay()
            player = p
            durationMs = Int64(p.duration * 1000)
            positionMs = 0
            onTick?()
            return true
        } catch {
            durationMs = r.durationMs
            positionMs = 0
            return false
        }
    }

    func playPause() {
        guard let p = player else { return }
        if p.isPlaying {
            p.pause()
            isPlaying = false
            stopTimer()
        } else {
            if p.currentTime >= p.duration - 0.05 { p.currentTime = 0 }
            p.play()
            isPlaying = true
            startTimer()
        }
        update()
    }

    /// Salta a ms (un secondo e mezzo prima, come su Android) e fa partire il riascolto.
    func seek(toMs ms: Int64, play: Bool) {
        guard let p = player else { return }
        p.currentTime = max(0, Double(ms) / 1000)
        if play && !p.isPlaying { p.play(); isPlaying = true; startTimer() }
        update()
    }

    func pause() {
        player?.pause()
        isPlaying = false
        stopTimer()
        update()
    }

    /// Chiude il riascolto (la registrazione resta).
    func closePlayer() {
        player?.stop()
        player = nil
        playing = nil
        isPlaying = false
        stopTimer()
    }

    private func startTimer() {
        stopTimer()
        timer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.update() }
        }
    }

    private func stopTimer() {
        timer?.invalidate(); timer = nil
    }

    private func update() {
        guard let p = player else { return }
        positionMs = Int64(p.currentTime * 1000)
        if isPlaying != p.isPlaying { isPlaying = p.isPlaying }
        onTick?()
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.isPlaying = false
            self.stopTimer()
            self.update()
        }
    }

    /// Libera tutto (chiusura dell'editor).
    func shutdown(note: Note?) {
        if let note, recorder != nil { stopRecording(note: note) }
        recorder?.stop()
        recorder = nil
        player?.stop()
        player = nil
        isPlaying = false
        timer?.invalidate()
        timer = nil
        recTimer?.invalidate()
        recTimer = nil
        UIApplication.shared.isIdleTimerDisabled = false
    }
}
