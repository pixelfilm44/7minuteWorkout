import Foundation
import HealthKit
import Observation

/// Reads weight, height and active energy from Apple Health and saves workouts, meals, water and weight.
@Observable
@MainActor
final class HealthStore {
    private let store = HKHealthStore()
    private static let entryKey = "SevenMinuteEntryID"

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    /// The user turned on Apple Health sync in Profile.
    var enabled: Bool = UserDefaults.standard.bool(forKey: "health.enabled") {
        didSet { UserDefaults.standard.set(enabled, forKey: "health.enabled") }
    }

    private let nutrientTypes: [(HKQuantityTypeIdentifier, KeyPath<Nutrients, Double>, HKUnit)] = [
        (.dietaryEnergyConsumed, \.calories, .kilocalorie()),
        (.dietaryProtein, \.protein, .gram()),
        (.dietaryCarbohydrates, \.carbs, .gram()),
        (.dietaryFatTotal, \.fat, .gram()),
        (.dietaryFiber, \.fiber, .gram()),
        (.dietarySugar, \.sugar, .gram()),
        (.dietarySodium, \.sodium, .gramUnit(with: .milli)),
    ]

    private var shareTypes: Set<HKSampleType> {
        var s: Set<HKSampleType> = [HKWorkoutType.workoutType(), HKQuantityType(.activeEnergyBurned),
                                    HKQuantityType(.dietaryWater), HKQuantityType(.bodyMass)]
        nutrientTypes.forEach { s.insert(HKQuantityType($0.0)) }
        return s
    }

    private var readTypes: Set<HKObjectType> {
        [HKQuantityType(.bodyMass), HKQuantityType(.height), HKQuantityType(.activeEnergyBurned),
         HKCharacteristicType(.dateOfBirth), HKCharacteristicType(.biologicalSex)]
    }

    @discardableResult
    func connect() async -> Bool {
        guard isAvailable else { return false }
        do {
            try await store.requestAuthorization(toShare: shareTypes, read: readTypes)
            enabled = true
            return true
        } catch {
            return false
        }
    }

    // MARK: Reading

    func activeEnergy(on day: Date) async -> Double {
        guard enabled else { return 0 }
        let predicate = HKQuery.predicateForSamples(withStart: day.startOfDay, end: day.endOfDay)
        let descriptor = HKStatisticsQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(.activeEnergyBurned), predicate: predicate),
            options: .cumulativeSum)
        let stats = try? await descriptor.result(for: store)
        return stats?.sumQuantity()?.doubleValue(for: .kilocalorie()) ?? 0
    }

    private func latest(_ id: HKQuantityTypeIdentifier, unit: HKUnit) async -> Double? {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(id))],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)], limit: 1)
        return try? await descriptor.result(for: store).first?.quantity.doubleValue(for: unit)
    }

    func latestWeightKg() async -> Double? { await latest(.bodyMass, unit: .gramUnit(with: .kilo)) }
    func latestHeightCm() async -> Double? { await latest(.height, unit: .meterUnit(with: .centi)) }

    func age() -> Int? {
        guard let dob = try? store.dateOfBirthComponents(), let date = Calendar.current.date(from: dob) else { return nil }
        return Calendar.current.dateComponents([.year], from: date, to: .now).year
    }

    func sex() -> Sex? {
        switch try? store.biologicalSex().biologicalSex {
        case .male: .male
        case .female: .female
        default: nil
        }
    }

    // MARK: Writing

    struct FoodSnapshot: Sendable {
        var id: UUID
        var name: String
        var date: Date
        var nutrients: Nutrients
    }

    func saveFood(_ s: FoodSnapshot) async {
        guard enabled else { return }
        let meta: [String: Any] = [HKMetadataKeyFoodType: s.name, Self.entryKey: s.id.uuidString]
        var samples = Set<HKSample>()
        for (id, path, unit) in nutrientTypes where s.nutrients[keyPath: path] > 0 {
            samples.insert(HKQuantitySample(type: HKQuantityType(id), quantity: HKQuantity(unit: unit, doubleValue: s.nutrients[keyPath: path]),
                                            start: s.date, end: s.date, metadata: meta))
        }
        guard !samples.isEmpty else { return }
        let food = HKCorrelation(type: HKCorrelationType(.food), start: s.date, end: s.date, objects: samples, metadata: meta)
        try? await store.save(food)
    }

    func deleteEntry(_ id: UUID) async {
        guard enabled else { return }
        let predicate = HKQuery.predicateForObjects(withMetadataKey: Self.entryKey, allowedValues: [id.uuidString])
        var types: [HKObjectType] = nutrientTypes.map { HKQuantityType($0.0) }
        types += [HKCorrelationType(.food), HKQuantityType(.dietaryWater)]
        for t in types {
            _ = try? await store.deleteObjects(of: t, predicate: predicate)
        }
    }

    func updateFood(_ s: FoodSnapshot) async {
        await deleteEntry(s.id)
        await saveFood(s)
    }

    func saveWater(id: UUID, ml: Double, date: Date) async {
        guard enabled else { return }
        let sample = HKQuantitySample(type: HKQuantityType(.dietaryWater), quantity: HKQuantity(unit: .literUnit(with: .milli), doubleValue: ml),
                                      start: date, end: date, metadata: [Self.entryKey: id.uuidString])
        try? await store.save(sample)
    }

    func saveWeight(kg: Double, date: Date) async {
        guard enabled else { return }
        let sample = HKQuantitySample(type: HKQuantityType(.bodyMass), quantity: HKQuantity(unit: .gramUnit(with: .kilo), doubleValue: kg),
                                      start: date, end: date)
        try? await store.save(sample)
    }

    func saveWorkout(start: Date, end: Date, kcal: Double, isometric: Bool) async {
        guard enabled else { return }
        let config = HKWorkoutConfiguration()
        config.activityType = isometric ? .functionalStrengthTraining : .highIntensityIntervalTraining
        config.locationType = .indoor
        let builder = HKWorkoutBuilder(healthStore: store, configuration: config, device: .local())
        do {
            try await builder.beginCollection(at: start)
            let energy = HKQuantitySample(type: HKQuantityType(.activeEnergyBurned), quantity: HKQuantity(unit: .kilocalorie(), doubleValue: kcal),
                                          start: start, end: end)
            try await builder.addSamples([energy])
            try await builder.endCollection(at: end)
            _ = try await builder.finishWorkout()
        } catch {
            // Health access was declined or is unavailable; the workout is still logged in the app.
        }
    }
}
