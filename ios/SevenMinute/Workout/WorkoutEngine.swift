import Foundation
import Observation
import UIKit

/// The workout timeline and timer, ported from the web app: a 10-second prep, then work and rest
/// phases for each exercise, with a break between rounds.
@Observable
@MainActor
final class WorkoutEngine {
    enum PhaseType { case prep, work, rest, brk }

    struct Phase {
        var type: PhaseType
        var ex: Int
        var round: Int
        var dur: Int
    }

    struct Result {
        var workout: WorkoutDef
        var start: Date
        var end: Date
        var workSeconds: Double
        var restSeconds: Double
    }

    static let prep = 10

    private(set) var workout: WorkoutDef = .classic
    private(set) var timing = Timing(work: 30, rest: 10, rounds: 1, brk: 60)
    private(set) var phases: [Phase] = []
    private(set) var idx = 0
    private(set) var remaining: Double = 0
    private(set) var running = false
    private(set) var started = false
    private(set) var finished = false

    let speaker = Speaker()
    var onFinish: ((Result) -> Void)?

    private var elapsedBefore: Double = 0
    private var resumedAt: Date?
    private var lastSec: Int?
    private var loop: Task<Void, Never>?
    private var startDate = Date()
    private var workDone: Double = 0
    private var restDone: Double = 0

    var current: Phase? { started && idx < phases.count ? phases[idx] : nil }
    var exercises: [Exercise] { workout.exercises }

    var elapsed: Double {
        elapsedBefore + (resumedAt.map { Date.now.timeIntervalSince($0) } ?? 0)
    }

    var totalDuration: Int {
        let n = exercises.count, t = timing
        return Self.prep + n * t.work * t.rounds + (n - 1) * t.rest * t.rounds + (t.rounds - 1) * t.brk
    }

    var totalLeft: Double {
        guard started else { return Double(totalDuration) }
        var t = max(0, remaining)
        for i in (idx + 1)..<phases.count { t += Double(phases[i].dur) }
        return t
    }

    /// Number of work phases completed, for the progress segments.
    var workDoneCount: Int {
        guard started else { return finished ? exercises.count * timing.rounds : 0 }
        return phases[..<idx].filter { $0.type == .work }.count
    }

    func configure(workout: WorkoutDef, timing userTiming: Timing) {
        guard !started else { return }
        self.workout = workout
        speaker.workoutID = workout.id
        self.timing = workout.fixed ?? userTiming
        finished = false
        remaining = Double(timing.work)
    }

    // MARK: Controls

    func play() {
        speaker.activate()
        if !started {
            build()
            started = true; finished = false
            idx = 0; elapsedBefore = 0; lastSec = Self.prep
            workDone = 0; restDone = 0; startDate = .now
            announce(phases[0])
        } else {
            speaker.say("Resume.", interrupt: true)
        }
        resumedAt = .now
        running = true
        UIApplication.shared.isIdleTimerDisabled = true
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    func pause() {
        elapsedBefore = elapsed
        resumedAt = nil
        running = false
        loop?.cancel()
        speaker.say("Paused.", interrupt: true)
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func toggle() { running ? pause() : play() }

    func skip() { guard started else { return }; account(elapsed); go(idx + 1, jump: true) }

    func previous() {
        guard started else { return }
        // Within the first 3 seconds go back a phase, otherwise restart this one.
        let target = elapsed < 3 ? max(0, idx - 1) : idx
        go(target, jump: true)
    }

    func reset() {
        loop?.cancel()
        running = false; started = false; finished = false
        phases = []; idx = 0; elapsedBefore = 0; resumedAt = nil
        remaining = Double(timing.work)
        speaker.deactivate()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    // MARK: Timeline

    private func build() {
        var p = [Phase(type: .prep, ex: 0, round: 1, dur: Self.prep)]
        let t = timing
        for r in 1...max(1, t.rounds) {
            for i in exercises.indices {
                p.append(Phase(type: .work, ex: i, round: r, dur: t.work))
                if i < exercises.count - 1 {
                    p.append(Phase(type: .rest, ex: i + 1, round: r, dur: t.rest))
                } else if r < t.rounds {
                    p.append(Phase(type: .brk, ex: 0, round: r + 1, dur: t.brk))
                }
            }
        }
        phases = p.filter { $0.dur > 0 }
    }

    private func account(_ seconds: Double) {
        guard let p = current else { return }
        if p.type == .work { workDone += seconds } else if p.type != .prep { restDone += seconds }
    }

    private func go(_ newIdx: Int, jump: Bool = false) {
        guard newIdx < phases.count else { return finish() }
        idx = max(0, newIdx)
        elapsedBefore = 0
        resumedAt = running ? .now : nil
        lastSec = phases[idx].dur
        remaining = Double(phases[idx].dur)
        if running { announce(phases[idx], jump: jump) }
    }

    private func tick() {
        guard running, started else { return }
        var e = elapsed
        var advanced = false
        // Catch up if the app was suspended for longer than a phase.
        while let p = current, e >= Double(p.dur) {
            account(Double(p.dur))
            e -= Double(p.dur)
            if idx + 1 >= phases.count { return finish() }
            idx += 1
            elapsedBefore = e
            resumedAt = .now
            lastSec = phases[idx].dur
            advanced = true
        }
        guard let p = current else { return }
        if advanced { announce(p) }
        remaining = Double(p.dur) - e
        let s = Int(remaining.rounded(.up))
        if s != lastSec {
            lastSec = s
            cue(p, s)
        }
    }

    private func finish() {
        loop?.cancel()
        running = false; started = false; finished = true
        resumedAt = nil
        remaining = 0
        speaker.say("Workout complete. Great job!", interrupt: true)
        speaker.beep(990, 0.4)
        UIApplication.shared.isIdleTimerDisabled = false
        onFinish?(Result(workout: workout, start: startDate, end: .now, workSeconds: workDone, restSeconds: restDone))
        Task { [speaker] in
            try? await Task.sleep(for: .seconds(4))
            speaker.deactivate()
        }
    }

    // MARK: Narration

    private func announce(_ p: Phase, jump: Bool = false) {
        let ex = exercises[p.ex]
        switch p.type {
        case .prep:
            speaker.say("Get ready. First up: \(ex.name).", interrupt: true)
        case .work:
            speaker.say(jump ? "\(ex.name). Go!" : "Go!", interrupt: true)
            speaker.beep(990, 0.25)
        case .rest:
            speaker.say(p.dur <= 5 ? "Next: \(ex.name)." : "Rest. Next up: \(ex.name).", interrupt: true)
        case .brk:
            speaker.say("Round \(p.round - 1) complete. Take a break. Round \(p.round) starts with \(ex.name).", interrupt: true)
        }
    }

    private func cue(_ p: Phase, _ s: Int) {
        if (1...3).contains(s) {
            speaker.say(["", "One.", "Two.", "Three."][s], interrupt: true)
            speaker.beep(660)
            return
        }
        switch p.type {
        case .work:
            let half = Int((Double(p.dur) / 2).rounded(.up))
            if s == half && p.dur >= 20 {
                let ex = exercises[p.ex]
                speaker.say(ex.switchSides ? (ex.switchCue ?? "Switch sides.") : "Halfway.")
            } else if s == 10 && p.dur > 20 {
                speaker.say("Ten seconds.")
            }
        case .brk where s == 10:
            speaker.say("Ten seconds.")
        default:
            break
        }
    }
}
