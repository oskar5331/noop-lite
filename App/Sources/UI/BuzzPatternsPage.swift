import SwiftUI
import WhoopProtocol

/// Strap test › Buzz › Buzz patterns: one-tap candidate message patterns, variations to compare, and a blind test.
struct BuzzPatternsPage: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var live: LiveState
    /// The pattern that is buzzing now; plays stay disabled until it is done.
    @State private var playing: BuzzPattern?
    @State private var test: BuzzBlindTest?
    @State private var lastAnswer: BuzzBlindTest.Answer?
    /// True once the current round has been played, so an answer is never given to a buzz that wasn't sent.
    @State private var roundPlayed = false

    private var canPlay: Bool { live.strapReady && playing == nil }

    var body: some View {
        StrapTestPage(title: "Buzz patterns",
                      intro: "Tries one buzz per kind of message. Nothing in the app uses these yet.") {
            if let test {
                blindTestSection(test)
                if !test.scores.isEmpty { scoresSection(test) }
            } else {
                patternsSection("Messages", BuzzPattern.suggested)
                patternsSection("Variations", BuzzPattern.variations)
                startSection
            }
            Section {
                RebootRow(detail: "If a buzz won't end, reboot. Data on the strap is kept.")
            } header: { GroupHeader("Stuck buzzing?") }
            .groupedRows()
        }
        .task(id: playing) { await waitUntilPlayed() }
    }

    // MARK: Patterns

    private func patternsSection(_ title: String, _ patterns: [BuzzPattern]) -> some View {
        Section {
            ForEach(patterns) { pattern in
                DetailRow(pattern.name, detail: pattern.feel) {
                    Button("Play") { play(pattern, context: "button") }
                        .buttonStyle(.pill(playing == pattern ? .accent : .plain))
                        .disabled(!canPlay)
                        .accessibilityLabel("Play \(pattern.name)")
                }
            }
        } header: { GroupHeader(title) }
        .groupedRows()
    }

    private var startSection: some View {
        Section {
            DetailRow("Blind test", detail: "Plays the seven messages twice each, in random order. Pick what you felt.") {
                Button("Start") { startTest() }.buttonStyle(.pill(.accent)).disabled(!canPlay)
            }
        } header: { GroupHeader("Blind test") }
        .groupedRows()
    }

    // MARK: Blind test

    @ViewBuilder
    private func blindTestSection(_ test: BuzzBlindTest) -> some View {
        Section {
            if let lastAnswer { DetailRow(answerTitle(lastAnswer), detail: answerDetail(lastAnswer)) }
            if let current = test.current {
                DetailRow("Round \(test.roundNumber) of \(test.rounds.count)", detail: "Play it, then pick what you felt.") {
                    Button(roundPlayed ? "Again" : "Play") {
                        play(current, context: "blind test \(test.roundNumber)")
                        roundPlayed = true
                    }
                    .buttonStyle(.pill(.accent)).disabled(!canPlay)
                }
                FlowLayout {
                    ForEach(BuzzPattern.Message.allCases, id: \.self) { message in
                        Button(message.rawValue) { answer(message) }.buttonStyle(.pill)
                    }
                }
                .disabled(!roundPlayed)
                .padding(.vertical, ThemeSpace.s2)
            }
            DetailRow("\(test.rightCount) of \(test.answers.count) right") {
                Button(test.isFinished ? "Done" : "Stop") { endTest() }.buttonStyle(.pill)
            }
        } header: { GroupHeader("Blind test") }
        .groupedRows()
    }

    private func scoresSection(_ test: BuzzBlindTest) -> some View {
        Section {
            ForEach(test.scores) { score in
                DetailRow(score.message.rawValue,
                          detail: score.feltAs.isEmpty ? nil
                              : "Felt as " + score.feltAs.map(\.rawValue).joined(separator: ", ")) {
                    StateChip(text: "\(score.right) of \(score.total)", warning: score.right < score.total)
                }
            }
        } header: { GroupHeader("Score") }
        .groupedRows()
    }

    private func answerTitle(_ answer: BuzzBlindTest.Answer) -> String {
        answer.isRight ? "Right" : "Not quite"
    }

    private func answerDetail(_ answer: BuzzBlindTest.Answer) -> String {
        answer.isRight ? "It was \(answer.played.rawValue)."
            : "It was \(answer.played.rawValue), you felt \(answer.felt.rawValue)."
    }

    // MARK: Actions

    private func play(_ pattern: BuzzPattern, context: String) {
        playing = pattern
        model.probePatternPlay(pattern, context: context)
    }

    private func waitUntilPlayed() async {
        guard let playing else { return }
        do {
            try await Task.sleep(for: .seconds(test?.playGuardSeconds ?? playing.longestPlaySeconds))
            self.playing = nil
        } catch {
            // Cancelled: the page closed, and its state goes with it.
        }
    }

    private func startTest() {
        test = BuzzBlindTest()
        lastAnswer = nil
        roundPlayed = false
        model.probeBlindTestLog("blind test started")
    }

    private func answer(_ felt: BuzzPattern.Message) {
        guard let given = test?.answer(felt) else { return }
        lastAnswer = given
        roundPlayed = false
        model.probeBlindTestLog("blind test: played \(given.played.rawValue), felt \(given.felt.rawValue)")
        if let test, test.isFinished { model.probeBlindTestLog(test.summaryLogLine) }
    }

    private func endTest() {
        if let test, !test.isFinished { model.probeBlindTestLog("stopped early, " + test.summaryLogLine) }
        test = nil
        lastAnswer = nil
        roundPlayed = false
    }
}
