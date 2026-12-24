import SwiftUI
import SwiftData
import AVFoundation

extension Color {
    static let work = Color(red: 0.91, green: 0.35, blue: 0.05)
    static let rest = Color(red: 0.05, green: 0.56, blue: 0.45)
    static let prep = Color(red: 0.18, green: 0.44, blue: 0.86)
    static let done = Color(red: 0.59, green: 0.46, blue: 0.98)
}

struct WorkoutView: View {
    @Environment(\.modelContext) private var context
    @Environment(ProfileStore.self) private var profile
    @Environment(HealthStore.self) private var health
    @State private var engine = WorkoutEngine()
    @State private var showSettings = false
    @State private var lastResult: (title: String, kcal: Double)?

    @AppStorage("workout.id") private var workoutID = "classic"
    @AppStorage("workout.work") private var work = 30
    @AppStorage("workout.rest") private var rest = 10
    @AppStorage("workout.rounds") private var rounds = 1
    @AppStorage("workout.break") private var brk = 60
    @AppStorage("workout.voice") private var voiceOn = true
    @AppStorage("workout.beep") private var beepOn = true
    @AppStorage("workout.voiceID") private var voiceID = ""

    private var accent: Color {
        if engine.finished { return .done }
        switch engine.current?.type {
        case .work: return .work
        case .rest: return .rest
        case .prep, .brk: return .prep
        case nil: return .work
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if !engine.started {
                        Picker("Workout", selection: $workoutID) {
                            ForEach(WorkoutDef.all) { Text($0.label).tag($0.id) }
                        }
                        .pickerStyle(.segmented)
                    }
                    header
                    ring
                    controls
                    progressSegments
                    exerciseList
                    Text(engine.workout.note)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let url = engine.workout.sourceURL {
                        Link("About this routine", destination: url).font(.footnote)
                    }
                }
                .padding()
            }
            .navigationTitle("Workouts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Settings", systemImage: "slider.horizontal.3") { showSettings = true }
                        .disabled(engine.started)
                }
            }
            .sheet(isPresented: $showSettings) {
                WorkoutSettingsView(workout: engine.workout)
            }
        }
        .onAppear(perform: configure)
        .onChange(of: settingsKey) { configure() }
        .animation(.easeInOut(duration: 0.25), value: engine.current?.type)
    }

    private var settingsKey: String {
        "\(workoutID)-\(work)-\(rest)-\(rounds)-\(brk)-\(voiceOn)-\(beepOn)-\(voiceID)"
    }

    private func configure() {
        engine.speaker.voiceOn = voiceOn
        engine.speaker.beepOn = beepOn
        engine.speaker.voiceID = voiceID
        engine.configure(workout: .byID(workoutID), timing: Timing(work: work, rest: rest, rounds: rounds, brk: brk))
        engine.onFinish = { result in logWorkout(result) }
    }

    // MARK: Sections

    private var header: some View {
        let ex = engine.current.map { engine.exercises[$0.ex] } ?? engine.exercises[0]
        let pill: String
        let title: String
        if engine.finished {
            pill = "Done"; title = "Workout complete"
        } else if let p = engine.current {
            switch p.type {
            case .prep: pill = "Get ready"; title = "First: \(ex.name)"
            case .work: pill = "Work"; title = ex.name
            case .rest: pill = "Rest"; title = "Next: \(ex.name)"
            case .brk: pill = "Round break"; title = "First: \(ex.name)"
            }
        } else {
            pill = "Ready"; title = ex.name
        }
        return VStack(spacing: 8) {
            Text(pill.uppercased())
                .font(.caption.weight(.bold))
                .padding(.horizontal, 12).padding(.vertical, 5)
                .background(accent.opacity(0.15), in: Capsule())
                .foregroundStyle(accent)
            Text(title).font(.title.bold()).multilineTextAlignment(.center)
            if engine.finished, let r = lastResult {
                Text("About \(r.kcal.kcal) kcal burned. Added to today's food budget.")
                    .foregroundStyle(.secondary).multilineTextAlignment(.center)
            } else {
                Text(engine.started ? ex.cue : "Press start. You'll get a 10-second countdown before the first move.")
                    .foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .frame(minHeight: 44)
                HStack {
                    Tag(ex.area)
                    if let g = ex.gear { Tag(g) }
                }
            }
        }
    }

    private var ring: some View {
        let dur = Double(engine.current?.dur ?? engine.timing.work)
        let fraction = engine.finished ? 1 : engine.started ? max(0, engine.remaining) / dur : 1
        return ZStack {
            Circle().stroke(accent.opacity(0.15), lineWidth: 16)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(accent, style: StrokeStyle(lineWidth: 16, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.1), value: fraction)
            VStack(spacing: 4) {
                if engine.finished {
                    Image(systemName: "checkmark").font(.system(size: 72, weight: .bold))
                } else {
                    Text("\(engine.started ? Int(engine.remaining.rounded(.up)) : engine.timing.work)")
                        .font(.system(size: 88, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(countsDown: true))
                }
                Text(engine.finished ? "All done" : "\(fmt(engine.totalLeft)) left")
                    .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            }
            .foregroundStyle(accent)
        }
        .frame(width: 250, height: 250)
        .accessibilityElement(children: .combine)
    }

    private var controls: some View {
        HStack(spacing: 28) {
            Button { engine.previous() } label: { Image(systemName: "backward.fill") }
                .disabled(!engine.started)
                .accessibilityLabel("Previous")
            Button {
                if engine.finished { engine.reset() }
                engine.toggle()
            } label: {
                Image(systemName: engine.running ? "pause.fill" : "play.fill")
                    .font(.system(size: 34))
                    .frame(width: 84, height: 84)
                    .background(accent, in: Circle())
                    .foregroundStyle(.white)
            }
            .accessibilityLabel(engine.running ? "Pause" : engine.started ? "Resume" : "Start")
            Button { engine.skip() } label: { Image(systemName: "forward.fill") }
                .disabled(!engine.started)
                .accessibilityLabel("Skip")
        }
        .font(.title2)
        .tint(accent)
        .overlay(alignment: .trailing) {
            if engine.started && !engine.running {
                Button("Reset", systemImage: "arrow.counterclockwise") { engine.reset() }
                    .labelStyle(.iconOnly).font(.title3)
                    .offset(x: 60)
            }
        }
    }

    private var progressSegments: some View {
        let total = engine.exercises.count * engine.timing.rounds
        let done = engine.workDoneCount
        let nowIdx = engine.current?.type == .work ? done : -1
        return HStack(spacing: 4) {
            ForEach(0..<total, id: \.self) { i in
                Capsule()
                    .fill(i == nowIdx ? accent : i < done ? accent.opacity(0.6) : Color.secondary.opacity(0.2))
                    .frame(height: 6)
            }
        }
    }

    private var exerciseList: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("\(engine.exercises.count) exercises\(engine.timing.rounds > 1 ? " × \(engine.timing.rounds) rounds" : "")")
                Spacer()
                Text("\(engine.timing.work)s on · \(engine.timing.rest)s rest · \(fmt(Double(engine.totalDuration)))")
            }
            .font(.caption).foregroundStyle(.secondary).padding(.bottom, 8)
            ForEach(Array(engine.exercises.enumerated()), id: \.offset) { i, ex in
                let isNow = engine.current?.ex == i && engine.current?.type == .work
                HStack {
                    Text("\(i + 1)").font(.caption.monospacedDigit()).frame(width: 22).foregroundStyle(.secondary)
                    Text(ex.name).fontWeight(isNow ? .semibold : .regular)
                    Spacer()
                    Text(ex.area).font(.caption).foregroundStyle(.secondary)
                }
                .padding(.vertical, 8).padding(.horizontal, 10)
                .background(isNow ? accent.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding()
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16))
    }

    private func fmt(_ s: Double) -> String {
        let t = Int(s.rounded(.up))
        return "\(t / 60):\(String(format: "%02d", t % 60))"
    }

    // MARK: Logging

    private func logWorkout(_ r: WorkoutEngine.Result) {
        // Calories = MET × kg × hours. Rest periods count as light activity (2 METs).
        let kg = profile.profile.weightKg
        let kcal = (r.workout.workMET * r.workSeconds + 2.0 * r.restSeconds) / 3600 * kg
        let log = WorkoutLog(date: r.end, workoutID: r.workout.id, title: r.workout.title,
                             durationSeconds: r.end.timeIntervalSince(r.start), calories: kcal)
        context.insert(log)
        try? context.save()
        lastResult = (r.workout.title, kcal)
        Task { await health.saveWorkout(start: r.start, end: r.end, kcal: kcal, isometric: r.workout.id == "isometric") }
    }
}

struct Tag: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.caption)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(.secondary.opacity(0.12), in: Capsule())
    }
}

struct WorkoutSettingsView: View {
    let workout: WorkoutDef
    @Environment(\.dismiss) private var dismiss
    @AppStorage("workout.work") private var work = 30
    @AppStorage("workout.rest") private var rest = 10
    @AppStorage("workout.rounds") private var rounds = 1
    @AppStorage("workout.break") private var brk = 60
    @AppStorage("workout.voice") private var voiceOn = true
    @AppStorage("workout.beep") private var beepOn = true
    @AppStorage("workout.voiceID") private var voiceID = ""
    private let voices = Speaker.englishVoices

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper("Work: \(work)s", value: $work, in: 10...120, step: 5)
                    Stepper("Rest: \(rest)s", value: $rest, in: 0...60, step: 5)
                    Stepper("Rounds: \(rounds)", value: $rounds, in: 1...5)
                    Stepper("Break between rounds: \(brk)s", value: $brk, in: 0...300, step: 15)
                } header: {
                    Text("Timing")
                } footer: {
                    if workout.fixed != nil {
                        Text("\(workout.title) uses fixed timing: 1-minute holds with 30 seconds of rest.")
                    }
                }
                .disabled(workout.fixed != nil)

                Section {
                    Toggle("Spoken cues", isOn: $voiceOn)
                    Picker("Voice", selection: $voiceID) {
                        Text("Natural (\(workout.id == "classic" ? "Michael" : "Heart"))").tag("")
                        ForEach(voices, id: \.identifier) { v in
                            Text("\(v.name) (\(v.language))\(v.quality == .premium ? " ★★" : v.quality == .enhanced ? " ★" : "")")
                                .tag(v.identifier)
                        }
                    }
                    .disabled(!voiceOn)
                    Button("Preview voice") {
                        let s = Speaker(); s.voiceID = voiceID; s.workoutID = workout.id; s.activate(); s.say("Get ready. First up: \(workout.exercises[0].name).")
                        previewSpeaker = s
                    }
                    .disabled(!voiceOn)
                    Toggle("Beeps", isOn: $beepOn)
                } header: {
                    Text("Sound")
                } footer: {
                    Text("Natural voices are recorded on-device with Kokoro, one per workout. Or pick a system voice; download Enhanced or Premium voices in Settings › Accessibility › Spoken Content › Voices.")
                }
            }
            .navigationTitle("Workout settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    @State private var previewSpeaker: Speaker?
}
