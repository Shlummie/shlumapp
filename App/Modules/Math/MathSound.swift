import AudioToolbox

/// Short tones for a correct answer, a wrong one, and a finished set, when Sound is on in Settings.
/// System sounds follow the ring/silent switch, so a silenced phone stays quiet.
enum MathSound {
    case correct
    case incorrect
    case complete

    private var systemSoundID: SystemSoundID {
        switch self {
        case .correct: 1057
        case .incorrect: 1053
        case .complete: 1025
        }
    }

    /// Plays the answer cue, then the completion cue when the set just finished.
    static func play(_ cue: MathSound, thenComplete: Bool, enabled: Bool) {
        guard enabled else { return }
        guard thenComplete else {
            AudioServicesPlaySystemSound(cue.systemSoundID)
            return
        }
        let complete = MathSound.complete.systemSoundID
        AudioServicesPlaySystemSoundWithCompletion(cue.systemSoundID) {
            AudioServicesPlaySystemSound(complete)
        }
    }
}
