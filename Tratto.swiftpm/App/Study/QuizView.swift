import SwiftUI

/// Quiz di verifica (QuizActivity): una domanda alla volta, correzione immediata (le risposte aperte le corregge
/// Gemini), punteggio finale salvato nella chat.
struct QuizView: View {
    @ObservedObject var m: StudyModel
    let message: StudyStore.Message
    @Environment(\.dismiss) private var dismiss

    @State private var quiz: [String: Any] = [:]
    @State private var questions: [[String: Any]] = []
    @State private var pos = 0
    @State private var points: Double = 0
    @State private var results: [[String: Any]] = []
    @State private var answered = false
    @State private var chosen: Int?
    @State private var given = ""
    @State private var grading = false
    @State private var feedback: (ok: Bool, extra: String?)?
    @State private var finished = false
    @State private var toast: String?

    var body: some View {
        VStack(spacing: 0) {
            StudyBar(title: quiz["title"] as? String ?? "Quiz",
                     progress: finished || questions.isEmpty ? "" : "Domanda \(pos + 1) di \(questions.count)") { dismiss() }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if finished { result } else if pos < questions.count { question(questions[pos]) }
                        Color.clear.frame(height: 1).id("end")
                    }
                    .padding(.horizontal, 24).padding(.top, 16).padding(.bottom, 32)
                    .frame(maxWidth: 720)
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: answered) { a in if a { withAnimation { proxy.scrollTo("end", anchor: .bottom) } } }
                .onChange(of: feedback?.ok) { _ in withAnimation { proxy.scrollTo("end", anchor: .bottom) } }
            }
        }
        .background(LC.bg.ignoresSafeArea())
        .overlay(alignment: .bottom) { if let toast { ToastView(text: toast) } }
        .onAppear(perform: load)
    }

    private func load() {
        guard quiz.isEmpty, let s = message.data,
              let o = (try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any] else { return }
        quiz = o
        questions = o["questions"] as? [[String: Any]] ?? []
    }

    // MARK: - Domanda

    @ViewBuilder
    private func question(_ q: [String: Any]) -> some View {
        Text(q["question"] as? String ?? "").font(.tMedium(20)).foregroundColor(LC.ink)
            .lineSpacing(4)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 8).padding(.bottom, 20)
        let type = q["type"] as? String ?? "multipla"
        let opts = (q["options"] as? [Any] ?? []).map { "\($0)" }
        if type != "aperta" && !opts.isEmpty {
            let correct = Store.optInt(q, "correct", -1)
            ForEach(Array(opts.enumerated()), id: \.offset) { k, o in
                optionView(o, mark: answered ? (k == correct ? LC.accent : k == chosen ? LC.danger : nil) : nil) {
                    guard !answered else { return }
                    answered = true
                    chosen = k
                    let ok = k == correct
                    record(ok, ok ? 10 : 0, nil)
                    feedback = (ok, nil)
                }
            }
        } else {
            TextField("Scrivi la tua risposta", text: $given, axis: .vertical)
                .lineLimit(3...10)
                .font(.t(16)).foregroundColor(LC.ink)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 10).fill(LC.surface))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(LC.line, lineWidth: 1))
                .disabled(answered)
            if feedback == nil {
                StudyButton(grading ? "Correzione…" : "Correggi", primary: true) { grade(q) }
                    .disabled(grading)
                    .padding(.top, 16)
            }
        }
        if let f = feedback { feedbackView(f.ok, f.extra, q) }
    }

    private func optionView(_ s: String, mark: Color?, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            Text(s).font(mark != nil ? .tMedium(16) : .t(16)).foregroundColor(mark ?? LC.ink)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 10).fill(LC.surface))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(mark ?? LC.line, lineWidth: mark != nil ? 2 : 1))
        }
        .buttonStyle(PressStyle(radius: 10))
        .padding(.bottom, 8)
    }

    private func grade(_ q: [String: Any]) {
        let g = given.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !g.isEmpty, !answered else { return }
        answered = true
        grading = true
        Task {
            do {
                let r = try await StudyEngines.current().generateJSON(StudyTools.gradeRequest(
                    question: q["question"] as? String ?? "", expected: q["answer"] as? String ?? "", given: g))
                let sc = max(0, min(10, Store.optInt(r, "score", 0)))
                let ok = r["correct"] as? Bool ?? (sc >= 6)
                grading = false
                record(ok, sc, g)
                feedback = (ok, "Voto \(sc)/10 · " + (r["feedback"] as? String ?? ""))
            } catch {
                grading = false
                answered = false
                show(Gemini.explain(error))
            }
        }
    }

    private func show(_ s: String) {
        withAnimation { toast = s }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { withAnimation { toast = nil } }
    }

    private func record(_ ok: Bool, _ score: Int, _ given: String?) {
        points += Double(score) / 10
        var r: [String: Any] = ["ok": ok, "score": score]
        if let given { r["given"] = given }
        results.append(r)
    }

    @ViewBuilder
    private func feedbackView(_ ok: Bool, _ extra: String?, _ q: [String: Any]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(ok ? "Giusto" : "Non proprio").font(.tMedium(16)).foregroundColor(ok ? LC.accent : LC.danger)
            if let extra { Text(extra).font(.t(14)).foregroundColor(LC.ink) }
            Text("Risposta: " + (q["answer"] as? String ?? "")).font(.t(14)).foregroundColor(LC.ink)
            let ex = q["explanation"] as? String ?? ""
            if !ex.isEmpty { Text(ex).font(.t(14)).foregroundColor(LC.muted) }
        }
        .textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12).fill(ok ? LC.accentSoft : LC.danger.opacity(0.1)))
        .padding(.top, 16)
        let last = pos == questions.count - 1
        StudyButton(last ? "Vedi il risultato" : "Prossima domanda", primary: true) {
            pos += 1
            answered = false; chosen = nil; given = ""; feedback = nil
            if pos >= questions.count { showResult() }
        }
        .padding(.top, 20)
    }

    // MARK: - Risultato

    private func showResult() {
        let score = Int(points.rounded())
        quiz["score"] = score
        quiz["results"] = results
        quiz["done"] = StudyStore.nowMs()
        if let d = try? JSONSerialization.data(withJSONObject: quiz) { message.data = String(decoding: d, as: UTF8.self) }
        m.quizDone()
        finished = true
    }

    @ViewBuilder
    private var result: some View {
        let n = questions.count
        let pct = n == 0 ? 0 : points / Double(n)
        Text("\(Int(points.rounded())) / \(n)").font(.tMedium(40)).foregroundColor(LC.ink)
            .frame(maxWidth: .infinity).padding(.top, 32).padding(.bottom, 8)
        Text(pct >= 0.9 ? "Ottimo, sei pronto" : pct >= 0.7 ? "Bene: ripassa le domande sbagliate"
             : pct >= 0.5 ? "Ci sei quasi: rivedi gli argomenti delle risposte sbagliate" : "Conviene ripassare la nota e rifare il quiz")
            .font(.t(16)).foregroundColor(LC.muted).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
        ForEach(0..<n, id: \.self) { i in
            let ok = i < results.count && (results[i]["ok"] as? Bool ?? false)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                IconView(ok ? "check" : "close", size: 16, color: ok ? LC.accent : LC.danger)
                Text("\(i + 1). " + (questions[i]["question"] as? String ?? "")).font(.t(14)).foregroundColor(ok ? LC.ink : LC.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, i == 0 ? 24 : 8)
        }
        HStack(spacing: 8) {
            StudyButton("Rifai", primary: false) {
                pos = 0; points = 0; results = []
                answered = false; chosen = nil; given = ""; feedback = nil
                finished = false
            }
            StudyButton("Torna alla chat", primary: true) { dismiss() }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 28)
    }
}
