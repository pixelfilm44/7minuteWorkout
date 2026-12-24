import AVFoundation

/// Spoken cues and beeps for the workout timer.
@MainActor
final class Speaker {
    var voiceOn = true
    var beepOn = true
    /// A system voice identifier; empty means the bundled natural (Kokoro) voice for the current workout.
    var voiceID = ""
    /// Selects which workout's recorded voice to use.
    var workoutID = "classic"

    private let synth = AVSpeechSynthesizer()
    private var clipPlayer: AVAudioPlayer?
    private static let manifest: [String: [String: String]] = {
        guard let url = Bundle.main.url(forResource: "manifest", withExtension: "json", subdirectory: "Voice"),
              let data = try? Data(contentsOf: url),
              let m = try? JSONDecoder().decode([String: [String: String]].self, from: data) else { return [:] }
        return m
    }()
    private var tones: [String: AVAudioPlayer] = [:]

    func activate() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
        try? session.setActive(true)
    }

    func deactivate() {
        synth.stopSpeaking(at: .immediate)
        clipPlayer?.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func say(_ text: String, interrupt: Bool = false) {
        guard voiceOn else { return }
        if interrupt { synth.stopSpeaking(at: .immediate); clipPlayer?.stop() }
        if voiceID.isEmpty, let p = clip(for: text) {
            clipPlayer = p
            p.play()
            return
        }
        let u = AVSpeechUtterance(string: text)
        u.voice = AVSpeechSynthesisVoice(identifier: voiceID) ?? Self.defaultVoice
        u.prefersAssistiveTechnologySettings = false
        synth.speak(u)
    }

    private func clip(for text: String) -> AVAudioPlayer? {
        guard let file = Self.manifest[workoutID]?[text],
              let url = Bundle.main.url(forResource: file, withExtension: nil, subdirectory: "Voice") else { return nil }
        return try? AVAudioPlayer(contentsOf: url)
    }

    func beep(_ freq: Double = 660, _ dur: Double = 0.12) {
        guard beepOn else { return }
        let key = "\(freq)-\(dur)"
        if tones[key] == nil, let p = try? AVAudioPlayer(data: Self.wav(freq: freq, dur: dur)) {
            p.volume = 0.6
            p.prepareToPlay()
            tones[key] = p
        }
        guard let p = tones[key] else { return }
        p.currentTime = 0
        p.play()
    }

    // MARK: Voices

    /// English voices, best quality first.
    static var englishVoices: [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("en") && !$0.voiceTraits.contains(.isNoveltyVoice) }
            .sorted { ($0.quality.rawValue, $1.name) > ($1.quality.rawValue, $0.name) }
    }

    static var defaultVoice: AVSpeechSynthesisVoice? {
        englishVoices.first { $0.language == "en-US" } ?? AVSpeechSynthesisVoice(language: "en-US")
    }

    // MARK: Tone synthesis

    /// A short sine tone as 16-bit mono WAV data, with a soft attack and decay.
    static func wav(freq: Double, dur: Double, rate: Int = 44_100) -> Data {
        let n = Int(Double(rate) * dur)
        var samples = [Int16](repeating: 0, count: n)
        for i in 0..<n {
            let t = Double(i) / Double(rate)
            let env = min(1, t / 0.01) * min(1, (dur - t) / 0.06)
            samples[i] = Int16(max(-1, min(1, sin(2 * .pi * freq * t) * env * 0.8)) * Double(Int16.max))
        }
        var d = Data()
        func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        let bytes = n * 2
        d.append(contentsOf: Array("RIFF".utf8)); put(UInt32(36 + bytes))
        d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8)); put(UInt32(16)); put(UInt16(1)); put(UInt16(1))
        put(UInt32(rate)); put(UInt32(rate * 2)); put(UInt16(2)); put(UInt16(16))
        d.append(contentsOf: Array("data".utf8)); put(UInt32(bytes))
        samples.forEach { put($0) }
        return d
    }
}
