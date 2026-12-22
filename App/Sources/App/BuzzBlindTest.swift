import Foundation
import WhoopProtocol

/// The blind test on Strap test → Buzz patterns: plays each suggested pattern a few times in a random order
/// and keeps what the wearer thought it was. Pure; the page plays the patterns.
struct BuzzBlindTest: Equatable {
    struct Answer: Equatable {
        let played: BuzzPattern.Message
        let felt: BuzzPattern.Message
        var isRight: Bool { played == felt }
    }

    struct Score: Equatable, Identifiable {
        let message: BuzzPattern.Message
        let right: Int
        let total: Int
        /// What it was mistaken for, each once, in message order.
        let feltAs: [BuzzPattern.Message]
        var id: String { message.rawValue }
    }

    /// Twice each: once can be luck, more makes the test too long to finish.
    static let repeatsPerPattern = 2
    /// Wait after every play: the strap ignores a new pattern while one plays, which would spoil a round.
    /// The same for all patterns, because a wait that fits each one would give the answer away.
    var playGuardSeconds: TimeInterval { rounds.map(\.longestPlaySeconds).max() ?? 0 }

    let rounds: [BuzzPattern]
    private(set) var answers: [Answer] = []

    /// `shuffle` is injected so tests can fix the order.
    init(patterns: [BuzzPattern] = BuzzPattern.suggested, shuffle: ([BuzzPattern]) -> [BuzzPattern] = { $0.shuffled() }) {
        rounds = shuffle((0..<Self.repeatsPerPattern).flatMap { _ in patterns })
    }

    /// The pattern to play and answer now; nil when the test is over.
    var current: BuzzPattern? { answers.count < rounds.count ? rounds[answers.count] : nil }
    var isFinished: Bool { current == nil }
    /// 1-based, for "Round 3 of 14".
    var roundNumber: Int { min(answers.count + 1, rounds.count) }
    var rightCount: Int { answers.filter(\.isRight).count }

    /// Records the answer to the current round; nil when the test is already over.
    @discardableResult
    mutating func answer(_ felt: BuzzPattern.Message) -> Answer? {
        guard let current else { return nil }
        let answer = Answer(played: current.message, felt: felt)
        answers.append(answer)
        return answer
    }

    /// One row per message answered so far, in message order.
    var scores: [Score] {
        BuzzPattern.Message.allCases.compactMap { message in
            let mine = answers.filter { $0.played == message }
            guard !mine.isEmpty else { return nil }
            let wrong = Set(mine.filter { !$0.isRight }.map(\.felt))
            return Score(message: message, right: mine.filter(\.isRight).count, total: mine.count,
                         feltAs: BuzzPattern.Message.allCases.filter(wrong.contains))
        }
    }

    /// `blind test 12 of 14 right; Check phone 1/2 (felt as Please confirm); …`, only the messages with a miss.
    var summaryLogLine: String {
        let misses = scores.filter { $0.right < $0.total }.map { score in
            "\(score.message.rawValue) \(score.right)/\(score.total) (felt as "
                + score.feltAs.map(\.rawValue).joined(separator: ", ") + ")"
        }
        return (["blind test \(rightCount) of \(answers.count) right"] + misses).joined(separator: "; ")
    }
}
