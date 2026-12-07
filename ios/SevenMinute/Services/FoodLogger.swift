import Foundation
import SwiftData

/// Adds, edits and removes diary entries, keeping Recent foods and Apple Health in step.
@MainActor
enum FoodLogger {
    @discardableResult
    static func log(_ item: FoodItem, servings: Double, meal: MealType, day: Date, photo: Data? = nil,
                    context: ModelContext, health: HealthStore) -> FoodEntry {
        let entry = FoodEntry(item: item, servings: servings, meal: meal, date: day.logTimestamp(for: meal), photo: photo)
        context.insert(entry)
        remember(item, servings: servings, context: context)
        try? context.save()
        let snap = snapshot(entry)
        Task { await health.saveFood(snap) }
        return entry
    }

    static func updated(_ entry: FoodEntry, context: ModelContext, health: HealthStore) {
        try? context.save()
        let snap = snapshot(entry)
        Task { await health.updateFood(snap) }
    }

    static func delete(_ entry: FoodEntry, context: ModelContext, health: HealthStore) {
        let id = entry.id
        context.delete(entry)
        try? context.save()
        Task { await health.deleteEntry(id) }
    }

    static func savedFood(key: String, context: ModelContext) -> SavedFood? {
        try? context.fetch(FetchDescriptor<SavedFood>(predicate: #Predicate { $0.key == key })).first
    }

    static func remember(_ item: FoodItem, servings: Double, context: ModelContext) {
        let saved = savedFood(key: item.key, context: context) ?? {
            let s = SavedFood(item: item)
            context.insert(s)
            return s
        }()
        saved.update(from: item)
        saved.useCount += 1
        saved.lastUsed = .now
        saved.lastServings = servings
    }

    static func snapshot(_ e: FoodEntry) -> HealthStore.FoodSnapshot {
        .init(id: e.id, name: e.name, date: e.date, nutrients: e.total)
    }

    static func entries(on day: Date, meal: MealType? = nil, context: ModelContext) -> [FoodEntry] {
        let start = day.startOfDay, end = day.endOfDay
        let all = (try? context.fetch(FetchDescriptor<FoodEntry>(
            predicate: #Predicate { $0.date >= start && $0.date < end }, sortBy: [SortDescriptor(\.date)]))) ?? []
        guard let meal else { return all }
        return all.filter { $0.meal == meal }
    }
}
