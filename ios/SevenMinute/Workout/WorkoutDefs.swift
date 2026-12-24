import Foundation

struct Exercise: Hashable {
    var name: String
    var cue: String
    var area: String
    var gear: String? = nil
    var switchSides = false
    var switchCue: String? = nil
}

struct Timing: Equatable {
    var work: Int
    var rest: Int
    var rounds: Int
    var brk: Int
}

struct WorkoutDef: Identifiable, Hashable {
    var id: String
    var label: String
    var title: String
    var note: String
    var sourceURL: URL?
    /// Fixed timing; when nil the user's own timing settings apply.
    var fixed: Timing?
    var exercises: [Exercise]
    /// Metabolic equivalents while working, used to estimate calories burned.
    var workMET: Double

    static func == (a: WorkoutDef, b: WorkoutDef) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

extension WorkoutDef {
    static let classic = WorkoutDef(
        id: "classic", label: "7-min classic", title: "7 Minute Workout",
        note: "Check with a doctor before starting a high-intensity routine. Based on the original 2013 circuit.",
        sourceURL: URL(string: "https://well.blogs.nytimes.com/2013/05/09/the-scientific-7-minute-workout/"),
        fixed: nil,
        exercises: [
            Exercise(name: "Jumping jacks", cue: "Feet wide, arms overhead. Keep a quick, steady rhythm.", area: "Total body"),
            Exercise(name: "Wall sit", cue: "Back flat against the wall, knees bent to 90 degrees. Hold.", area: "Lower body", gear: "Wall"),
            Exercise(name: "Push-ups", cue: "Straight line from head to heels. Lower your chest toward the floor.", area: "Upper body"),
            Exercise(name: "Abdominal crunches", cue: "Lower back stays down. Lift your shoulders and exhale on the way up.", area: "Core"),
            Exercise(name: "Step-ups onto a chair", cue: "Step all the way up, then down. Alternate the leading leg.", area: "Lower body", gear: "Chair"),
            Exercise(name: "Squats", cue: "Hips back, chest up, knees tracking over your toes.", area: "Lower body"),
            Exercise(name: "Triceps dips on a chair", cue: "Hands on the edge, elbows pointing back. Lower slowly, press up.", area: "Upper body", gear: "Chair"),
            Exercise(name: "Plank", cue: "On your forearms. Squeeze your glutes and keep your hips level.", area: "Core"),
            Exercise(name: "High knees", cue: "Run in place and drive your knees up to hip height.", area: "Total body"),
            Exercise(name: "Lunges", cue: "Alternate legs. Lower your back knee toward the floor.", area: "Lower body"),
            Exercise(name: "Push-ups with rotation", cue: "Push up, then rotate into a side T with one arm high. Alternate sides.", area: "Upper body"),
            Exercise(name: "Side plank", cue: "Stack your feet and lift your hips. Switch sides at halfway.", area: "Core", switchSides: true),
        ],
        workMET: 8.0)

    static let isometric = WorkoutDef(
        id: "isometric", label: "Isometric", title: "Isometric Holds",
        note: "Never hold your breath during a hold. Check with a doctor first, especially if you have high blood pressure. Wall sit and handgrip from Dr. Mitch Rice's video, with planks added. Aim for 3–4 mornings a week.",
        sourceURL: URL(string: "https://youtu.be/JFHnmGc9UbQ"),
        fixed: Timing(work: 60, rest: 30, rounds: 1, brk: 60),
        exercises: [
            Exercise(name: "Wall sit", cue: "Slide down the wall as if sitting in an invisible chair. Breathe steadily. Go higher if your knees need it.", area: "Lower body", gear: "Wall"),
            Exercise(name: "Wall sit", cue: "One more minute. Breathe steadily. Rest briefly and get back in if you need to.", area: "Lower body", gear: "Wall"),
            Exercise(name: "Handgrip squeeze", cue: "Squeeze a ball, gripper or rolled towel at 60–75% effort. Keep breathing. Switch hands at halfway.", area: "Forearms", gear: "Ball or towel", switchSides: true, switchCue: "Switch hands."),
            Exercise(name: "Handgrip squeeze", cue: "Same again: 30 seconds each hand at a steady, firm grip. Don't hold your breath.", area: "Forearms", gear: "Ball or towel", switchSides: true, switchCue: "Switch hands."),
            Exercise(name: "Plank", cue: "Forearms down, elbows under your shoulders, a straight line from head to heels. Breathe steadily. Drop to your knees if you need to.", area: "Core"),
            Exercise(name: "Plank", cue: "One more minute. Keep your hips level and keep breathing. Rest briefly and get back in if you need to.", area: "Core"),
        ],
        workMET: 4.0)

    static let all: [WorkoutDef] = [.classic, .isometric]
    static func byID(_ id: String) -> WorkoutDef { all.first { $0.id == id } ?? .classic }
}
