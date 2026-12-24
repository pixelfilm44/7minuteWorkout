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
    /// Target number of workout days per week.
    @AppStorage("trends.weeklyGoal") private var weeklyGoal = 3
    @Query private var entries: [FoodEntry]
    @Query private var workouts: [WorkoutLog]
    @Query(sort: \WeightEntry.date) private var weights: [WeightEntry]
    @State private var streak = 0
    /// The last 30 days of stress and energy, oldest first.
    @State private var stressDays: [DailyStress] = []

    init() {
        let start = Date.now.startOfDay.adding(days: -29)
        _entries = Query(filter: #Predicate<FoodEntry> { $0.date >= start })
        let weeksStart = Calendar.current.dateInterval(of: .weekOfYear, for: .now)!.start.adding(days: -7 * (Self.weeksShown - 1))
        _workouts = Query(filter: #Predicate<WorkoutLog> { $0.date >= weeksStart })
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
                    weeklyWorkoutsCard
                    caloriesCard
                    macrosCard
                    if !shownStress.isEmpty {
                        stressCard
                        energyCard
                    }
                    weightCard
                }
                .padding()
            }
            .navigationTitle("Trends")
            .task(id: entries.count + workouts.count) { streak = computeStreak() }
            .task { await loadStress() }
            .refreshable { await loadStress() }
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

    // MARK: Weekly workouts

    static let weeksShown = 8

    struct WeekStat: Identifiable {
        var start: Date
        var classic: Int
        var isometric: Int
        var any: Int
        var id: Date { start }
    }

    /// Distinct days per week with each workout type, oldest week first, ending with this week.
    private var weeks: [WeekStat] {
        let cal = Calendar.current
        let thisWeek = cal.dateInterval(of: .weekOfYear, for: .now)!.start
        func daySet(_ id: String?, in week: Date) -> Int {
            let end = week.adding(days: 7)
            return Set(workouts.filter { $0.date >= week && $0.date < end && (id == nil || $0.workoutID == id) }
                .map { $0.date.startOfDay }).count
        }
        return (0..<Self.weeksShown).reversed().map { back in
            let start = thisWeek.adding(days: -7 * back)
            return WeekStat(start: start, classic: daySet("classic", in: start),
                            isometric: daySet("isometric", in: start), any: daySet(nil, in: start))
        }
    }

    private var weeklyWorkoutsCard: some View {
        let weeks = weeks
        let current = weeks.last?.any ?? 0
        let hit = weeks.dropLast().filter { $0.any >= weeklyGoal }.count
        return Card {
            HStack {
                Text("Workout days").font(.headline)
                Spacer()
                Text("\(current) of \(weeklyGoal) this week")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(current >= weeklyGoal ? Color.done : .secondary)
            }
            Chart {
                ForEach(weeks) { w in
                    BarMark(x: .value("Week", w.start, unit: .weekOfYear), y: .value("Days", w.classic))
                        .foregroundStyle(by: .value("Workout", "7-min"))
                        .position(by: .value("Workout", "7-min"))
                        .cornerRadius(3)
                    BarMark(x: .value("Week", w.start, unit: .weekOfYear), y: .value("Days", w.isometric))
                        .foregroundStyle(by: .value("Workout", "Isometric"))
                        .position(by: .value("Workout", "Isometric"))
                        .cornerRadius(3)
                }
                RuleMark(y: .value("Goal", weeklyGoal))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .foregroundStyle(.secondary)
                    .annotation(position: .top, alignment: .leading) {
                        Text("Goal \(weeklyGoal)").font(.caption2).foregroundStyle(.secondary)
                    }
            }
            .chartForegroundStyleScale(["7-min": Color.work, "Isometric": Color.rest])
            .chartYScale(domain: 0...7)
            .chartYAxis { AxisMarks(position: .leading, values: [0, 1, 2, 3, 4, 5, 6, 7]) }
            .chartXAxis {
                AxisMarks(values: .stride(by: .weekOfYear)) { _ in
                    AxisValueLabel(format: .dateTime.month(.defaultDigits).day(), centered: true)
                }
            }
            .chartLegend(position: .bottom, alignment: .leading)
            .frame(height: 190)
            Stepper("Goal: \(weeklyGoal) \(weeklyGoal == 1 ? "day" : "days") a week", value: $weeklyGoal, in: 1...7)
            Text(hit == 0 ? "Bars show the days each week you did each workout, labeled by the week's first day."
                          : "You hit your goal in \(hit) of the last \(weeks.count - 1) weeks.")
                .font(.caption).foregroundStyle(.secondary)
        }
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

    // MARK: Stress and energy

    private var shownStress: [DailyStress] {
        let days = stressDays.suffix(range)
        return days.contains { !$0.windows.isEmpty } ? Array(days) : []
    }

    private func loadStress() async {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "stressDemo") {
            stressDays = DailyStress.sampleDays(30)
            return
        }
        #endif
        stressDays = await health.stressHistory(days: 30)
    }

    private var dayAxis: some AxisContent {
        AxisMarks(values: .stride(by: .day, count: range == 7 ? 1 : 5)) { _ in
            AxisValueLabel(format: range == 7 ? .dateTime.weekday(.narrow) : .dateTime.month(.defaultDigits).day())
        }
    }

    private var stressCard: some View {
        let days = shownStress
        let averages = days.compactMap(\.average)
        let overall = averages.isEmpty ? nil : averages.reduce(0, +) / Double(averages.count)
        return Card {
            HStack {
                Text("Stress").font(.headline)
                Spacer()
                if let overall {
                    let level = StressLevel(score: overall)
                    Text("Avg \(Int(overall.rounded())) · \(level.title)")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(level.color)
                }
            }
            Chart {
                ForEach(days, id: \.day) { d in
                    if let avg = d.average {
                        BarMark(x: .value("Day", d.day, unit: .day), y: .value("Stress", avg))
                            .foregroundStyle(StressLevel(score: avg).color)
                            .cornerRadius(4)
                    }
                }
                RuleMark(y: .value("Calm", 25))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .foregroundStyle(.secondary)
            }
            .chartYScale(domain: 0...100)
            .chartYAxis { AxisMarks(position: .leading, values: [0, 25, 50, 75, 100]) }
            .chartXAxis { dayAxis }
            .frame(height: 190)
            HStack(spacing: 12) {
                ForEach(StressLevel.allCases, id: \.self) { level in
                    HStack(spacing: 4) {
                        Circle().fill(level.color).frame(width: 8, height: 8)
                        Text(level.title).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            Text("Each bar is the day's average stress while you were still. The dashed line at 25 is your calm baseline.").font(.caption).foregroundStyle(.secondary)
        }
    }

    private var energyCard: some View {
        let days = shownStress
        let mornings = days.map(\.energy.start)
        let avgMorning = mornings.reduce(0, +) / Double(max(1, mornings.count))
        return Card {
            HStack {
                Text("Energy").font(.headline)
                Spacer()
                Text("Avg morning \(Int(avgMorning.rounded()))")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(EnergyLevel(value: avgMorning).color)
            }
            Chart(days, id: \.day) { d in
                BarMark(x: .value("Day", d.day, unit: .day),
                        yStart: .value("Low", d.energy.lowest), yEnd: .value("Morning", d.energy.start))
                    .foregroundStyle(LinearGradient(colors: [EnergyLevel(value: d.energy.lowest).color, EnergyLevel(value: d.energy.start).color],
                                                    startPoint: .bottom, endPoint: .top))
                    .cornerRadius(4)
            }
            .chartYScale(domain: 0...100)
            .chartYAxis { AxisMarks(position: .leading, values: [0, 25, 50, 75, 100]) }
            .chartXAxis { dayAxis }
            .frame(height: 190)
            Text("Each bar runs from your energy on waking down to the day's low. Higher tops mean better sleep and recovery.")
                .font(.caption).foregroundStyle(.secondary)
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
