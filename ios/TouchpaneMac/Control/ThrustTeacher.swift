import Foundation
import TouchpaneLogic

/// Records Ash's double thrusts and some ordinary arm movement so the click recogniser can learn them (spec section 5,
/// step 1: "Ask for several deliberate double thrusts in free air ... Also record ordinary arm movements as negative
/// examples").
@MainActor @Observable
final class ThrustTeacher {
    enum Recording: Equatable { case none, example, negative }

    static let exampleSeconds = 2.5
    static let negativeSeconds = 10.0
    static let examplesNeeded = 3

    private(set) var recording = Recording.none
    private(set) var examples: [[MotionSample]] = []
    private(set) var negatives: [[MotionSample]] = []
    @ObservationIgnored private var buffer: [MotionSample] = []

    /// Both are needed: deliberate double thrusts, and ordinary movement that must not click (spec section 5).
    var canLearn: Bool { examples.count >= Self.examplesNeeded && !negatives.isEmpty }

    func recordExample() { begin(.example, seconds: Self.exampleSeconds) }
    func recordNegative() { begin(.negative, seconds: Self.negativeSeconds) }

    private func begin(_ kind: Recording, seconds: Double) {
        guard recording == .none else { return }
        buffer = []
        recording = kind
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            self?.end()
        }
    }

    private func end() {
        switch recording {
        case .example: if !buffer.isEmpty { examples.append(buffer) }
        case .negative: if !buffer.isEmpty { negatives.append(buffer) }
        case .none: break
        }
        recording = .none
        buffer = []
    }

    func receive(_ batch: MotionBatch) {
        guard recording != .none else { return }
        buffer.append(contentsOf: batch.samples)
    }

    func learn() -> ThrustProfile? {
        guard canLearn else { return nil }
        return ThrustProfile.learn(examples: examples, negatives: negatives)
    }

    func clear() {
        examples = []
        negatives = []
    }
}
