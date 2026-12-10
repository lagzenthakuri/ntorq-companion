import AVFoundation

/// Speaks directions. Music or a call from another app is ducked (lowered), not stopped,
/// and comes back to full volume after each prompt.
/// Used only from the main thread (the navigation engine), hence `@unchecked Sendable`.
final class VoiceGuide: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    private let synth = AVSpeechSynthesizer()
    private let session = AVAudioSession.sharedInstance()

    override init() {
        super.init()
        synth.delegate = self
    }

    func say(_ text: String) {
        try? session.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
        try? session.setActive(true)
        if synth.isSpeaking { synth.stopSpeaking(at: .word) }      // newest instruction wins
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(language: "en-IN") ?? AVSpeechSynthesisVoice(language: "en-GB")
        u.rate = AVSpeechUtteranceDefaultSpeechRate * 0.95
        synth.speak(u)
    }

    func stop() {
        synth.stopSpeaking(at: .immediate)
        release()
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        if !synth.isSpeaking { release() }
    }

    private func release() {
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
    }
}
