import Foundation
import Observation

enum Sex: String, Codable, CaseIterable, Identifiable {
    case male, female
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum ActivityLevel: String, Codable, CaseIterable, Identifiable {
    case sedentary, light, moderate, active, veryActive
    var id: String { rawValue }

    var title: String {
        switch self {
        case .sedentary: "Not very active"
        case .light: "Lightly active"
        case .moderate: "Active"
        case .active: "Very active"
        case .veryActive: "Extremely active"
        }
    }

    var detail: String {
        switch self {
        case .sedentary: "Desk job, mostly sitting"
        case .light: "On your feet part of the day, like a teacher"
        case .moderate: "On your feet most of the day, like a server"
        case .active: "Physical work, like a carpenter"
        case .veryActive: "Heavy labor all day"
        }
    }

    var multiplier: Double {
        switch self {
        case .sedentary: 1.2
        case .light: 1.375
        case .moderate: 1.55
        case .active: 1.725
        case .veryActive: 1.9
        }
    }
}

enum WeightGoal: String, Codable, CaseIterable, Identifiable {
    case loseFast, lose, loseSlow, maintain, gainSlow, gain
    var id: String { rawValue }

    var title: String {
        switch self {
        case .loseFast: "Lose 2 lb (0.9 kg) a week"
        case .lose: "Lose 1 lb (0.45 kg) a week"
        case .loseSlow: "Lose ½ lb (0.25 kg) a week"
        case .maintain: "Maintain weight"
        case .gainSlow: "Gain ½ lb (0.25 kg) a week"
        case .gain: "Gain 1 lb (0.45 kg) a week"
        }
    }

    /// Daily calorie change: about 3,500 kcal per pound.
    var dailyDelta: Double {
        switch self {
        case .loseFast: -1000
        case .lose: -500
        case .loseSlow: -250
        case .maintain: 0
        case .gainSlow: 250
        case .gain: 500
        }
    }
}

enum UnitSystem: String, Codable, CaseIterable, Identifiable {
    case imperial, metric
    var id: String { rawValue }
    var title: String { self == .imperial ? "US (lb, ft, oz)" : "Metric (kg, cm, ml)" }
}

enum MacroSplit: String, Codable, CaseIterable, Identifiable {
    case balanced, highProtein, lowCarb, endurance
    var id: String { rawValue }

    var title: String {
        switch self {
        case .balanced: "Balanced"
        case .highProtein: "High protein"
        case .lowCarb: "Lower carb"
        case .endurance: "Endurance"
        }
    }

    /// Percent of calories from protein, carbs and fat.
    var percents: (protein: Double, carbs: Double, fat: Double) {
        switch self {
        case .balanced: (0.20, 0.50, 0.30)
        case .highProtein: (0.35, 0.35, 0.30)
        case .lowCarb: (0.30, 0.25, 0.45)
        case .endurance: (0.20, 0.55, 0.25)
        }
    }

    var label: String {
        let p = percents
        return "\(Int(p.protein * 100))% protein · \(Int(p.carbs * 100))% carbs · \(Int(p.fat * 100))% fat"
    }
}

struct Profile: Codable, Equatable {
    var isSet = false
    var age = 35
    var sex: Sex = .male
    var heightCm = 175.0
    var weightKg = 80.0
    var activity: ActivityLevel = .sedentary
    var goal: WeightGoal = .lose
    var units: UnitSystem = Locale.current.measurementSystem == .metric ? .metric : .imperial
    var macroSplit: MacroSplit = .balanced
    var waterGoalMl = 2000.0
    /// Add Apple Health active calories to the daily budget (instead of only in-app workouts).
    var useHealthActiveEnergy = false
    /// Overrides the calculated calorie goal when set.
    var customCalories: Double?
}

struct Targets {
    var bmr: Double
    var tdee: Double
    var calories: Double
    var protein: Double
    var carbs: Double
    var fat: Double
    var fiber: Double
    var sugar: Double
    var sodium: Double
    var waterMl: Double
}

extension Profile {
    /// Mifflin–St Jeor resting metabolic rate.
    var bmr: Double {
        10 * weightKg + 6.25 * heightCm - 5 * Double(age) + (sex == .male ? 5 : -161)
    }

    var targets: Targets {
        let tdee = bmr * activity.multiplier
        let floor: Double = sex == .male ? 1500 : 1200
        let calories = customCalories ?? (max(floor, tdee + goal.dailyDelta) / 10).rounded() * 10
        let p = macroSplit.percents
        return Targets(
            bmr: bmr, tdee: tdee, calories: calories,
            protein: (calories * p.protein / 4).rounded(),
            carbs: (calories * p.carbs / 4).rounded(),
            fat: (calories * p.fat / 9).rounded(),
            fiber: (calories / 1000 * 14).rounded(),
            sugar: (calories * 0.10 / 4).rounded(), // added-sugar guideline: under 10% of calories
            sodium: 2300,
            waterMl: waterGoalMl)
    }
}

@Observable
final class ProfileStore {
    var profile: Profile {
        didSet { save() }
    }

    private static let key = "profile.v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let p = try? JSONDecoder().decode(Profile.self, from: data) {
            profile = p
        } else {
            profile = Profile()
        }
    }

    var targets: Targets { profile.targets }
    var units: UnitSystem { profile.units }

    private func save() {
        if let data = try? JSONEncoder().encode(profile) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}

// MARK: - Unit formatting

enum Units {
    static let lbPerKg = 2.20462
    static let mlPerOz = 29.5735

    static func weight(_ kg: Double, _ u: UnitSystem) -> String {
        u == .imperial ? "\(oneDecimal(kg * lbPerKg)) lb" : "\(oneDecimal(kg)) kg"
    }

    static func height(_ cm: Double, _ u: UnitSystem) -> String {
        guard u == .imperial else { return "\(Int(cm.rounded())) cm" }
        let inches = Int((cm / 2.54).rounded())
        return "\(inches / 12)′ \(inches % 12)″"
    }

    static func water(_ ml: Double, _ u: UnitSystem) -> String {
        u == .imperial ? "\(Int((ml / mlPerOz).rounded())) oz" : (ml >= 1000 ? "\(oneDecimal(ml / 1000)) L" : "\(Int(ml)) ml")
    }

    /// One glass: 8 fl oz or 250 ml.
    static func glassMl(_ u: UnitSystem) -> Double { u == .imperial ? 8 * mlPerOz : 250 }

    static func oneDecimal(_ v: Double) -> String {
        v.formatted(.number.precision(.fractionLength(0...1)))
    }
}

extension Double {
    var kcal: String { Int(rounded()).formatted() }
    var grams: String { "\(Units.oneDecimal(self)) g" }
}
