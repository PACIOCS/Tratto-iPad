import SwiftUI

/// Ripasso di un mazzo di flashcard (FlashcardActivity): tocca la carta per girarla, poi di' quanto la sapevi
/// (ripetizione dilazionata con le scatole di Leitner).
struct FlashcardView: View {
    let deck: StudyStore.Deck
    let study: StudyStore
    @Environment(\.dismiss) private var dismiss

    @State private var queue: [StudyStore.Card] = []
    @State private var pos = 0
    @State private var known = 0
    @State private var unsure = 0
    @State private var wrong = 0
    @State private var flipped = false
    @State private var angle: Double = 0
    @State private var done = false
    @State private var nothingDue = false

    var body: some View {
        VStack(spacing: 0) {
            StudyBar(title: deck.title, progress: done ? "" : (queue.isEmpty ? "" : "\(pos + 1) / \(queue.count)")) { dismiss() }
            Group {
                if done { doneView } else if pos < queue.count { cardView(queue[pos]) }
            }
            .padding(.horizontal, 24).padding(.top, 16).padding(.bottom, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(LC.bg.ignoresSafeArea())
        .onAppear { if queue.isEmpty && !done { start(all: false) } }
    }

    /// Coda: le carte da ripassare ora; con all = tutte, mescolate.
    private func start(all: Bool) {
        let now = StudyStore.nowMs()
        queue = deck.cards.filter { all || $0.due <= now }.shuffled()
        pos = 0; known = 0; unsure = 0; wrong = 0
        flipped = false; angle = 0
        nothingDue = queue.isEmpty
        done = queue.isEmpty
    }

    private func cardView(_ c: StudyStore.Card) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    Text(flipped ? "Risposta" : "Domanda").font(.tMedium(12)).foregroundColor(LC.muted)
                    Text(flipped ? c.back : c.front)
                        .font(.t(flipped ? 20 : 24)).foregroundColor(LC.ink)
                        .multilineTextAlignment(.center)
                        .lineSpacing(4)
                        .padding(.top, 16)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 28).padding(.vertical, 24)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 240)
            }
            .frame(maxWidth: 640, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 16).fill(LC.surface).shadow(color: .black.opacity(0.08), radius: 2, y: 1))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(LC.line, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 16))
            .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
            .onTapGesture(perform: flip)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(flipped ? "" : "Tocca la carta per vedere la risposta")

            if flipped {
                HStack(spacing: 8) {
                    grade("Non la sapevo", LC.danger, 0)
                    grade("Quasi", LC.muted, 1)
                    grade("La sapevo", LC.accent, 2)
                }
                .frame(maxWidth: 640)
                .padding(.top, 12)
                .frame(height: 72)
            } else {
                Text("Tocca la carta per vedere la risposta").font(.t(14)).foregroundColor(LC.muted)
                    .multilineTextAlignment(.center)
                    .padding(.top, 16)
                    .frame(height: 72)
            }
        }
    }

    private func grade(_ label: String, _ color: Color, _ result: Int) -> some View {
        Button { answer(result) } label: {
            Text(label).font(.tMedium(14)).foregroundColor(color)
                .lineLimit(1).minimumScaleFactor(0.8)
                .frame(maxWidth: 200).frame(height: 52)
                .frame(maxWidth: .infinity)
                .background(RoundedRectangle(cornerRadius: 10).fill(LC.surface))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(color, lineWidth: 1.5))
        }
        .buttonStyle(PressStyle(radius: 10))
    }

    private func flip() {
        withAnimation(.easeIn(duration: 0.12)) { angle = 90 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            flipped.toggle()
            angle = -90
            withAnimation(.easeOut(duration: 0.12)) { angle = 0 }
        }
    }

    private func answer(_ result: Int) {
        let c = queue[pos]
        StudyStore.grade(c, result)
        if result == 2 { known += 1 } else if result == 1 { unsure += 1 } else { wrong += 1 }
        study.save(deck)
        pos += 1
        flipped = false
        angle = 0
        if pos >= queue.count { nothingDue = false; done = true }
    }

    @ViewBuilder
    private var doneButtons: some View {
        if !nothingDue && deck.dueCount > 0 { StudyButton("Ripassa gli errori", primary: true) { start(all: false) } }
        StudyButton("Ripassa tutte", primary: nothingDue || deck.dueCount == 0) { start(all: true) }
        StudyButton("Chiudi", primary: false) { dismiss() }
    }

    private var doneView: some View {
        VStack(spacing: 0) {
            IconView("check", size: 40, color: LC.muted)
            Text(nothingDue ? "Niente da ripassare adesso" : "Ripasso finito").font(.tMedium(20)).foregroundColor(LC.ink)
                .padding(.top, 16).padding(.bottom, 8)
            Text(nothingDue
                 ? "Le carte tornano quando è il momento giusto per ripassarle. Puoi comunque ripassarle tutte ora."
                 : "La sapevi: \(known) · Quasi: \(unsure) · Da rivedere: \(wrong)\nImparate in tutto: \(deck.learned) su \(deck.cards.count)")
                .font(.t(14)).foregroundColor(LC.muted).multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            // in riga se c'è spazio, altrimenti (iPhone) uno sotto l'altro
            ViewThatFits {
                HStack(spacing: 8) { doneButtons }
                VStack(spacing: 8) { doneButtons }
            }
            .padding(.top, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Barra in alto delle schermate di ripasso e quiz: indietro, titolo e avanzamento.
struct StudyBar: View {
    let title: String
    var progress: String
    let back: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            IconButtonView(icon: "back", size: 44, label: "Indietro", action: back)
            Text(title).font(.tMedium(16)).foregroundColor(LC.ink).lineLimit(1)
                .padding(.leading, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(progress).font(.t(14)).foregroundColor(LC.muted)
        }
        .padding(.leading, 8).padding(.trailing, 16).padding(.vertical, 4)
        .frame(minHeight: 56)
    }
}

/// Pulsante con testo: principale (accento pieno) o secondario (bordo).
struct StudyButton: View {
    let label: String
    let primary: Bool
    let action: () -> Void

    init(_ label: String, primary: Bool, action: @escaping () -> Void) {
        self.label = label; self.primary = primary; self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(label).font(.tMedium(14)).foregroundColor(primary ? LC.onAccent : LC.ink)
                .lineLimit(1).fixedSize()
                .padding(.horizontal, 20).frame(height: 48)
                .background(RoundedRectangle(cornerRadius: 10).fill(primary ? LC.accent : LC.surface))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(primary ? .clear : LC.line, lineWidth: 1))
        }
        .buttonStyle(PressStyle(radius: 10))
    }
}
