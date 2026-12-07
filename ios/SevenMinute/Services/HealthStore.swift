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
        let base: Set<HKObjectType> = [HKQuantityType(.bodyMass), HKQuantityType(.height), HKQuantityType(.activeEnergyBurned),
                                       HKCharacteristicType(.dateOfBirth), HKCharacteristicType(.biologicalSex)]
        return base.union(stressReadTypes)
    }

    /// What the stress score reads: heart rate, resting heart rate, HRV, steps, sleep and workouts.
    private var stressReadTypes: Set<HKObjectType> {
        [HKQuantityType(.heartRate), HKQuantityType(.restingHeartRate), HKQuantityType(.heartRateVariabilitySDNN),
         HKQuantityType(.stepCount), HKCategoryType(.sleepAnalysis), HKWorkoutType.workoutType()]
    }

    /// True when Health has types the app hasn't asked about yet, such as the heart data added for the stress score.
    func needsAuthorization() async -> Bool {
        guard isAvailable else { return false }
        let status = try? await store.statusForAuthorizationRequest(toShare: shareTypes, read: readTypes)
        return status == .shouldRequest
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

    // MARK: Stress

    private static let bpm = HKUnit.count().unitDivided(by: .minute())

    private func samples(_ id: HKQuantityTypeIdentifier, unit: HKUnit, from: Date, to: Date) async -> [StressModel.Sample] {
        let predicate = HKQuery.predicateForSamples(withStart: from, end: to)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(id), predicate: predicate)],
            sortDescriptors: [SortDescriptor(\.startDate)])
        let results = (try? await descriptor.result(for: store)) ?? []
        return results.map { .init(date: $0.startDate, value: $0.quantity.doubleValue(for: unit)) }
    }

    /// Sums in 15-minute buckets starting at `from`, keyed by bucket start.
    private func windowSums(_ id: HKQuantityTypeIdentifier, unit: HKUnit, from: Date, to: Date) async -> [Date: Double] {
        let predicate = HKQuery.predicateForSamples(withStart: from, end: to)
        let descriptor = HKStatisticsCollectionQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(id), predicate: predicate),
            options: .cumulativeSum, anchorDate: from,
            intervalComponents: DateComponents(minute: Int(StressModel.windowLength / 60)))
        guard let collection = try? await descriptor.result(for: store) else { return [:] }
        var sums: [Date: Double] = [:]
        for stats in collection.statistics() {
            if let sum = stats.sumQuantity() { sums[stats.startDate] = sum.doubleValue(for: unit) }
        }
        return sums
    }

    private func sleepIntervals(from: Date, to: Date) async -> [StressModel.Interval] {
        let predicate = HKQuery.predicateForSamples(withStart: from, end: to)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.categorySample(type: HKCategoryType(.sleepAnalysis), predicate: predicate)],
            sortDescriptors: [])
        let asleep = HKCategoryValueSleepAnalysis.allAsleepValues
        let results = (try? await descriptor.result(for: store)) ?? []
        return results
            .filter { HKCategoryValueSleepAnalysis(rawValue: $0.value).map(asleep.contains) ?? false }
            .map { .init(start: $0.startDate, end: $0.endDate) }
    }

    private func workouts(from: Date, to: Date) async -> [StressModel.Interval] {
        let predicate = HKQuery.predicateForSamples(withStart: from, end: to)
        let descriptor = HKSampleQueryDescriptor(predicates: [.workout(predicate)], sortDescriptors: [])
        let results = (try? await descriptor.result(for: store)) ?? []
        return results.map { .init(start: $0.startDate, end: $0.endDate) }
    }

    /// Today's stress and energy from Apple Health, scored against your 60-day baseline.
    func dailyStress(now: Date = .now) async -> DailyStress? {
        await stressHistory(days: 1, now: now).last
    }

    /// Stress and energy for the last `days` days, ending today. Each day is scored against the 60 days before it.
    func stressHistory(days: Int, now: Date = .now) async -> [DailyStress] {
        guard enabled, isAvailable else { return [] }
        let firstDay = now.startOfDay.adding(days: -(days - 1))
        let baselineStart = firstDay.adding(days: -StressModel.baselineDays)
        // Sleep and HRV start half a day earlier so the first baseline night is complete.
        let nightStart = baselineStart.addingTimeInterval(-12 * 3600)
        // One window early, so the first window of the day knows whether you were just moving.
        let sumsStart = firstDay.addingTimeInterval(-StressModel.windowLength)

        async let rhr = samples(.restingHeartRate, unit: Self.bpm, from: baselineStart, to: now)
        async let hrv = samples(.heartRateVariabilitySDNN, unit: .secondUnit(with: .milli), from: nightStart, to: now)
        async let sleep = sleepIntervals(from: nightStart, to: now)
        async let heartRate = samples(.heartRate, unit: Self.bpm, from: firstDay, to: now)
        async let steps = windowSums(.stepCount, unit: .count(), from: sumsStart, to: now)
        async let kcal = windowSums(.activeEnergyBurned, unit: .kilocalorie(), from: sumsStart, to: now)
        async let sessions = workouts(from: firstDay.addingTimeInterval(-3 * 3600), to: now)

        let data = await StressModel.HealthData(restingHR: rhr, hrv: hrv, sleep: StressModel.merge(sleep),
                                                heartRate: heartRate, steps: steps, kcal: kcal, workouts: sessions)
        // Scoring a month of 15-minute windows is real work; keep it off the main thread.
        return await Task.detached(priority: .userInitiated) {
            StressModel.days(from: firstDay, now: now, data: data)
        }.value
    }
}
