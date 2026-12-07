import Foundation
import SwiftData

// MARK: - Meals

enum MealType: String, Codable, CaseIterable, Identifiable {
    case breakfast, lunch, dinner, snack
    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    var icon: String {
        switch self {
        case .breakfast: "sunrise.fill"
        case .lunch: "sun.max.fill"
        case .dinner: "moon.stars.fill"
        case .snack: "carrot.fill"
        }
    }

    /// Typical hour used when logging to a day other than today.
    var typicalHour: Int {
        switch self {
        case .breakfast: 8
        case .lunch: 12
        case .dinner: 18
        case .snack: 15
        }
    }

    /// The meal that fits the time of day: breakfast until 10:30, lunch until 2:30,
    /// dinner 4:30–9pm, and a snack otherwise.
    static func suggested(for date: Date = .now) -> MealType {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        let minutes = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        switch minutes {
        case 4 * 60..<(10 * 60 + 30): return .breakfast
        case (10 * 60 + 30)..<(14 * 60 + 30): return .lunch
        case (16 * 60 + 30)..<(21 * 60): return .dinner
        default: return .snack
        }
    }
}

// MARK: - Nutrients

struct Nutrients: Codable, Hashable {
    var calories = 0.0
    var protein = 0.0
    var carbs = 0.0
    var fat = 0.0
    var fiber = 0.0
    var sugar = 0.0
    /// Milligrams.
    var sodium = 0.0

    static let zero = Nutrients()

    func scaled(_ f: Double) -> Nutrients {
        Nutrients(calories: calories * f, protein: protein * f, carbs: carbs * f, fat: fat * f,
                  fiber: fiber * f, sugar: sugar * f, sodium: sodium * f)
    }

    static func + (a: Nutrients, b: Nutrients) -> Nutrients {
        Nutrients(calories: a.calories + b.calories, protein: a.protein + b.protein, carbs: a.carbs + b.carbs,
                  fat: a.fat + b.fat, fiber: a.fiber + b.fiber, sugar: a.sugar + b.sugar, sodium: a.sodium + b.sodium)
    }
}

extension Sequence where Element == Nutrients {
    var sum: Nutrients { reduce(.zero, +) }
}

enum FoodSource: String, Codable {
    case barcode, search, photo, describe, quickAdd, saved
}

/// A food that can be logged: a search or barcode result, a saved food, or a photo estimate.
struct FoodItem: Identifiable, Hashable {
    var name: String
    var brand: String = ""
    var servingDescription: String
    var perServing: Nutrients
    var barcode: String?
    var gramsPerServing: Double?
    var source: FoodSource

    var id: String { key }
    var key: String {
        if let barcode, !barcode.isEmpty { return "bc:\(barcode)" }
        return "\(name)|\(brand)|\(servingDescription)".lowercased()
    }
}

// MARK: - Stored records

@Model
final class FoodEntry {
    var id: UUID = UUID()
    var date: Date = Date()
    var mealRaw: String = MealType.snack.rawValue
    var name: String = ""
    var brand: String = ""
    var servingDescription: String = ""
    var servings: Double = 1
    var gramsPerServing: Double?
    // Per serving
    var calories: Double = 0
    var protein: Double = 0
    var carbs: Double = 0
    var fat: Double = 0
    var fiber: Double = 0
    var sugar: Double = 0
    var sodium: Double = 0
    var barcode: String?
    var sourceRaw: String = FoodSource.quickAdd.rawValue
    @Attribute(.externalStorage) var photo: Data?

    init(item: FoodItem, servings: Double, meal: MealType, date: Date, photo: Data? = nil) {
        self.date = date
        self.mealRaw = meal.rawValue
        self.name = item.name
        self.brand = item.brand
        self.servingDescription = item.servingDescription
        self.servings = servings
        self.gramsPerServing = item.gramsPerServing
        self.barcode = item.barcode
        self.sourceRaw = item.source.rawValue
        self.photo = photo
        self.perServing = item.perServing
    }

    var meal: MealType {
        get { MealType(rawValue: mealRaw) ?? .snack }
        set { mealRaw = newValue.rawValue }
    }

    var perServing: Nutrients {
        get { Nutrients(calories: calories, protein: protein, carbs: carbs, fat: fat, fiber: fiber, sugar: sugar, sodium: sodium) }
        set {
            calories = newValue.calories; protein = newValue.protein; carbs = newValue.carbs; fat = newValue.fat
            fiber = newValue.fiber; sugar = newValue.sugar; sodium = newValue.sodium
        }
    }

    var total: Nutrients { perServing.scaled(servings) }

    var item: FoodItem {
        FoodItem(name: name, brand: brand, servingDescription: servingDescription, perServing: perServing,
                 barcode: barcode, gramsPerServing: gramsPerServing, source: FoodSource(rawValue: sourceRaw) ?? .saved)
    }
}

/// Foods you have logged before, for the Recent and Favorites lists.
@Model
final class SavedFood {
    @Attribute(.unique) var key: String = ""
    var name: String = ""
    var brand: String = ""
    var servingDescription: String = ""
    var gramsPerServing: Double?
    var barcode: String?
    var calories: Double = 0
    var protein: Double = 0
    var carbs: Double = 0
    var fat: Double = 0
    var fiber: Double = 0
    var sugar: Double = 0
    var sodium: Double = 0
    var lastServings: Double = 1
    var isFavorite: Bool = false
    var useCount: Int = 0
    var lastUsed: Date = Date()

    init(item: FoodItem) {
        key = item.key
        update(from: item)
    }

    func update(from item: FoodItem) {
        name = item.name; brand = item.brand; servingDescription = item.servingDescription
        gramsPerServing = item.gramsPerServing; barcode = item.barcode
        let n = item.perServing
        calories = n.calories; protein = n.protein; carbs = n.carbs; fat = n.fat
        fiber = n.fiber; sugar = n.sugar; sodium = n.sodium
    }

    var item: FoodItem {
        FoodItem(name: name, brand: brand, servingDescription: servingDescription,
                 perServing: Nutrients(calories: calories, protein: protein, carbs: carbs, fat: fat, fiber: fiber, sugar: sugar, sodium: sodium),
                 barcode: barcode, gramsPerServing: gramsPerServing, source: .saved)
    }
}

@Model
final class WaterEntry {
    var id: UUID = UUID()
    var date: Date = Date()
    var ml: Double = 0
    init(date: Date, ml: Double) { self.date = date; self.ml = ml }
}

@Model
final class WeightEntry {
    var id: UUID = UUID()
    var date: Date = Date()
    var kg: Double = 0
    init(date: Date, kg: Double) { self.date = date; self.kg = kg }
}

@Model
final class WorkoutLog {
    var id: UUID = UUID()
    var date: Date = Date()
    var workoutID: String = ""
    var title: String = ""
    var durationSeconds: Double = 0
    var calories: Double = 0
    init(date: Date, workoutID: String, title: String, durationSeconds: Double, calories: Double) {
        self.date = date; self.workoutID = workoutID; self.title = title
        self.durationSeconds = durationSeconds; self.calories = calories
    }
}

// MARK: - Dates

extension Date {
    var startOfDay: Date { Calendar.current.startOfDay(for: self) }
    var endOfDay: Date { Calendar.current.date(byAdding: .day, value: 1, to: startOfDay)! }
    func adding(days: Int) -> Date { Calendar.current.date(byAdding: .day, value: days, to: self)! }

    /// The time to stamp on something logged to this day: now for today, otherwise the meal's usual hour.
    func logTimestamp(for meal: MealType) -> Date {
        if Calendar.current.isDateInToday(self) { return .now }
        return Calendar.current.date(bySettingHour: meal.typicalHour, minute: 0, second: 0, of: self) ?? self
    }
}
