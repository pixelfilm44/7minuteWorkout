import SwiftUI
import SwiftData
import Charts

/// Calories, macros, workouts and weight over the past week or month, plus your logging streak.
struct TrendsView: View {
    @Environment(\.modelContext) private var context
    @Environment(ProfileStore.self) private var profile
    @Environment(HealthStore.self) private var health
    @State private var range = 7
    @State private var showWeight = false
    @Query private var entries: [FoodEntry]
    @Query private var workouts: [WorkoutLog]
    @Query(sort: \WeightEntry.date) private var weights: [WeightEntry]
    @State private var streak = 0

    init() {
        let start = Date.now.startOfDay.adding(days: -29)
        _entries = Query(filter: #Predicate<FoodEntry> { $0.date >= start })
        _workouts = Query(filter: #Predicate<WorkoutLog> { $0.date >= start })
    }

    struct DayStat: Identifiable {
        var day: Date
        var food: Nutrients
        var exercise: Double
        var id: Date { day }
    }

    private var days: [DayStat] {
        let today = Date.now.startOfDay
        let foodByDay = Dictionary(grouping: entries, by: { $0.date.startOfDay })
        let workByDay = Dictionary(grouping: workouts, by: { $0.date.startOfDay })
        return (0..<range).reversed().map { offset in
            let d = today.adding(days: -offset)
            return DayStat(day: d, food: (foodByDay[d] ?? []).map(\.total).sum,
                           exercise: (workByDay[d] ?? []).reduce(0) { $0 + $1.calories })
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Picker("Range", selection: $range) {
                        Text("7 days").tag(7)
                        Text("30 days").tag(30)
                    }
                    .pickerStyle(.segmented)

                    statTiles
                    caloriesCard
                    macrosCard
                    weightCard
                }
                .padding()
            }
            .navigationTitle("Trends")
            .task(id: entries.count + workouts.count) { streak = computeStreak() }
            .sheet(isPresented: $showWeight) { LogWeightView() }
        }
    }

    // MARK: Tiles

    private var statTiles: some View {
        let logged = days.filter { $0.food.calories > 0 }
        let avg = logged.isEmpty ? 0 : logged.map(\.food.calories).reduce(0, +) / Double(logged.count)
        let count = workouts.filter { $0.date >= Date.now.startOfDay.adding(days: -(range - 1)) }.count
        return HStack(spacing: 10) {
            tile("\(streak)", streak == 1 ? "day streak" : "day streak", "flame.fill", .orange)
            tile(avg.kcal, "avg kcal", "fork.knife", .accentColor)
            tile("\(count)", count == 1 ? "workout" : "workouts", "figure.run", .rest)
        }
    }

    private func tile(_ value: String, _ label: String, _ icon: String, _ color: Color) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon).foregroundStyle(color)
            Text(value).font(.title2.bold()).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }

    // MARK: Calories

    private var caloriesCard: some View {
        let goal = profile.targets.calories
        return Card {
            Text("Calories").font(.headline)
            Chart {
                ForEach(days) { d in
                    BarMark(x: .value("Day", d.day, unit: .day), y: .value("Calories", d.food.calories))
                        .foregroundStyle(d.food.calories > goal + d.exercise ? Color.red.opacity(0.8) : Color.accentColor)
                        .cornerRadius(4)
                }
                RuleMark(y: .value("Goal", goal))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .foregroundStyle(.secondary)
                    .annotation(position: .top, alignment: .leading) {
                        Text("Goal \(goal.kcal)").font(.caption2).foregroundStyle(.secondary)
                    }
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: range == 7 ? 1 : 5)) { _ in
                    AxisValueLabel(format: range == 7 ? .dateTime.weekday(.narrow) : .dateTime.month(.defaultDigits).day())
                }
            }
            .frame(height: 190)
            Text("Red bars are days over budget, counting workouts.").font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: Macros

    private var macrosCard: some View {
        let logged = days.filter { $0.food.calories > 0 }
        let n = Double(max(1, logged.count))
        let avg = logged.map(\.food).sum.scaled(1 / n)
        let t = profile.targets
        return Card {
            Text("Average macros").font(.headline)
            NutrientBar(title: "Protein", value: avg.protein, goal: t.protein, color: .protein)
            NutrientBar(title: "Carbs", value: avg.carbs, goal: t.carbs, color: .carbs)
            NutrientBar(title: "Fat", value: avg.fat, goal: t.fat, color: .fat)
            NutrientBar(title: "Fiber", value: avg.fiber, goal: t.fiber, color: .green)
            if logged.isEmpty {
                Text("Log food to see your averages.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    // MARK: Weight

    private var weightCard: some View {
        let units = profile.units
        let factor = units == .imperial ? Units.lbPerKg : 1
        let shown = weights.filter { $0.date >= Date.now.startOfDay.adding(days: -(max(range, 30) * 3)) }
        return Card {
            HStack {
                Text("Weight").font(.headline)
                Spacer()
                Button("Log weight", systemImage: "plus") { showWeight = true }
                    .font(.subheadline).buttonStyle(.bordered)
            }
            if shown.count >= 2 {
                let values = shown.map { $0.kg * factor }
                Chart(shown) { w in
                    LineMark(x: .value("Date", w.date), y: .value("Weight", w.kg * factor))
                        .interpolationMethod(.catmullRom)
                    PointMark(x: .value("Date", w.date), y: .value("Weight", w.kg * factor))
                }
                .chartYScale(domain: (values.min()! - 2)...(values.max()! + 2))
                .frame(height: 160)
                if let first = shown.first, let last = shown.last {
                    let change = (last.kg - first.kg) * factor
                    Text("\(change <= 0 ? "Down" : "Up") \(Units.oneDecimal(abs(change))) \(units == .imperial ? "lb" : "kg") since \(first.date.formatted(.dateTime.month().day()))")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            } else {
                Text(weights.isEmpty ? "Log your weight to see your trend." : "Current: \(Units.weight(weights.last!.kg, units)). Log again to see a trend.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    /// Consecutive days, ending today (or yesterday if nothing is logged yet today), with food or a workout logged.
    private func computeStreak() -> Int {
        let since = Date.now.startOfDay.adding(days: -365)
        let foodDays = (try? context.fetch(FetchDescriptor<FoodEntry>(predicate: #Predicate { $0.date >= since })))?.map(\.date.startOfDay) ?? []
        let workoutDays = (try? context.fetch(FetchDescriptor<WorkoutLog>(predicate: #Predicate { $0.date >= since })))?.map(\.date.startOfDay) ?? []
        let active = Set(foodDays + workoutDays)
        var d = Date.now.startOfDay
        if !active.contains(d) { d = d.adding(days: -1) }
        var count = 0
        while active.contains(d) { count += 1; d = d.adding(days: -1) }
        return count
    }
}

struct LogWeightView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(ProfileStore.self) private var store
    @Environment(HealthStore.self) private var health
    @State private var value: Double = 0
    @State private var date = Date.now

    var body: some View {
        let imperial = store.units == .imperial
        NavigationStack {
            Form {
                HStack {
                    TextField("Weight", value: $value, format: .number.precision(.fractionLength(0...1)))
                        .keyboardType(.decimalPad).font(.title.monospacedDigit())
                    Text(imperial ? "lb" : "kg").foregroundStyle(.secondary)
                }
                DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: .date)
            }
            .navigationTitle("Log weight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let kg = imperial ? value / Units.lbPerKg : value
                        context.insert(WeightEntry(date: date, kg: kg))
                        if Calendar.current.isDateInToday(date) { store.profile.weightKg = kg }
                        Task { await health.saveWeight(kg: kg, date: date) }
                        dismiss()
                    }
                    .disabled(value <= 0)
                }
            }
            .onAppear {
                let kg = store.profile.weightKg
                value = ((imperial ? kg * Units.lbPerKg : kg) * 10).rounded() / 10
            }
        }
        .presentationDetents([.medium])
    }
}
