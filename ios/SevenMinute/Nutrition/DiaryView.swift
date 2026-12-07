import SwiftUI
import SwiftData

/// The Nutrition tab: one day's food diary with calorie and macro progress.
struct DiaryView: View {
    @Environment(ProfileStore.self) private var profile
    @State private var day = Date.now.startOfDay
    @State private var adding: AddRequest?
    @State private var showOnboarding = false

    struct AddRequest: Identifiable {
        var meal: MealType
        var mode: AddFoodView.StartMode = .search
        var id: String { "\(meal.rawValue)-\(mode)" }
    }

    var body: some View {
        NavigationStack {
            DayDiary(day: day, onAdd: { meal, mode in adding = AddRequest(meal: meal, mode: mode) })
                .id(day)
                .navigationTitle("Nutrition")
                .toolbar {
                    ToolbarItem(placement: .principal) { dayPicker }
                    ToolbarItem(placement: .topBarTrailing) {
                        Menu {
                            Button("Scan barcode", systemImage: "barcode.viewfinder") { add(.scan) }
                            Button("Photo of meal", systemImage: "camera") { add(.photo) }
                            Button("Search foods", systemImage: "magnifyingglass") { add(.search) }
                            Button("Quick add calories", systemImage: "bolt") { add(.quickAdd) }
                        } label: {
                            Label("Add food", systemImage: "plus")
                        } primaryAction: {
                            add(.search)
                        }
                    }
                }
                .navigationBarTitleDisplayMode(.inline)
                .gesture(DragGesture(minimumDistance: 40).onEnded { v in
                    guard abs(v.translation.width) > abs(v.translation.height) * 2 else { return }
                    let next = day.adding(days: v.translation.width < 0 ? 1 : -1)
                    if next <= Date.now.startOfDay { withAnimation { day = next } }
                })
        }
        .sheet(item: $adding) { req in
            AddFoodView(day: day, meal: req.meal, startMode: req.mode)
        }
        .sheet(isPresented: $showOnboarding) {
            OnboardingView()
                .interactiveDismissDisabled()
        }
        .onAppear { if !profile.profile.isSet { showOnboarding = true } }
    }

    private func add(_ mode: AddFoodView.StartMode) {
        let meal = Calendar.current.isDateInToday(day) ? MealType.suggested() : .snack
        adding = AddRequest(meal: meal, mode: mode)
    }

    private var dayPicker: some View {
        HStack(spacing: 14) {
            Button { day = day.adding(days: -1) } label: { Image(systemName: "chevron.left") }
                .accessibilityLabel("Previous day")
            Text(dayTitle).font(.headline).frame(minWidth: 120)
            Button { day = day.adding(days: 1) } label: { Image(systemName: "chevron.right") }
                .disabled(Calendar.current.isDateInToday(day))
                .accessibilityLabel("Next day")
        }
    }

    private var dayTitle: String {
        let cal = Calendar.current
        if cal.isDateInToday(day) { return "Today" }
        if cal.isDateInYesterday(day) { return "Yesterday" }
        return day.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }
}

private struct DayDiary: View {
    let day: Date
    let onAdd: (MealType, AddFoodView.StartMode) -> Void

    @Environment(\.modelContext) private var context
    @Environment(ProfileStore.self) private var profile
    @Environment(HealthStore.self) private var health
    @Query private var entries: [FoodEntry]
    @Query private var water: [WaterEntry]
    @Query private var workouts: [WorkoutLog]
    @State private var healthActive: Double = 0
    @State private var editing: FoodEntry?

    init(day: Date, onAdd: @escaping (MealType, AddFoodView.StartMode) -> Void) {
        self.day = day
        self.onAdd = onAdd
        let start = day.startOfDay, end = day.endOfDay
        _entries = Query(filter: #Predicate<FoodEntry> { $0.date >= start && $0.date < end }, sort: \.date)
        _water = Query(filter: #Predicate<WaterEntry> { $0.date >= start && $0.date < end }, sort: \.date)
        _workouts = Query(filter: #Predicate<WorkoutLog> { $0.date >= start && $0.date < end }, sort: \.date)
    }

    private var targets: Targets { profile.targets }
    private var food: Nutrients { entries.map(\.total).sum }
    private var inAppExercise: Double { workouts.reduce(0) { $0 + $1.calories } }
    /// Apple Health active energy already includes in-app workouts that were saved to Health,
    /// so take the larger of the two instead of adding them.
    private var exercise: Double {
        profile.profile.useHealthActiveEnergy ? max(inAppExercise, healthActive) : inAppExercise
    }
    private var budget: Double { targets.calories + exercise }

    var body: some View {
        List {
            Section { summaryCard }
                .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
            Section { waterCard }
                .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)

            ForEach(MealType.allCases) { meal in
                mealSection(meal)
            }

            if !workouts.isEmpty || exercise > 0 {
                Section("Exercise") {
                    ForEach(workouts) { w in
                        LabeledContent {
                            Text("+\(w.calories.kcal)").monospacedDigit()
                        } label: {
                            Label(w.title, systemImage: "figure.run")
                            Text("\(Int(w.durationSeconds / 60)) min · \(w.date.formatted(date: .omitted, time: .shortened))")
                        }
                    }
                    if profile.profile.useHealthActiveEnergy && healthActive > inAppExercise {
                        LabeledContent {
                            Text("+\((healthActive - inAppExercise).kcal)").monospacedDigit()
                        } label: {
                            Label("Other activity (Apple Health)", systemImage: "heart.fill")
                        }
                    }
                }
            }
        }
        .listSectionSpacing(14)
        .task(id: "\(day)-\(profile.profile.useHealthActiveEnergy)") {
            healthActive = await health.activeEnergy(on: day)
        }
        .sheet(item: $editing) { entry in
            EntryEditView(entry: entry)
        }
    }

    // MARK: Summary

    private var summaryCard: some View {
        Card {
            HStack(spacing: 18) {
                CalorieRing(eaten: food.calories, budget: budget)
                    .frame(width: 130, height: 130)
                VStack(alignment: .leading, spacing: 6) {
                    equationRow("Goal", targets.calories, nil)
                    equationRow("Food", food.calories, "−")
                    equationRow("Exercise", exercise, "+")
                    Divider()
                    equationRow(budget >= food.calories ? "Remaining" : "Over", abs(budget - food.calories), "=", bold: true)
                }
            }
            HStack {
                MacroRing(title: "Protein", value: food.protein, goal: targets.protein, color: .protein)
                MacroRing(title: "Carbs", value: food.carbs, goal: targets.carbs, color: .carbs)
                MacroRing(title: "Fat", value: food.fat, goal: targets.fat, color: .fat)
            }
            DisclosureGroup("More nutrients") {
                VStack(spacing: 10) {
                    NutrientBar(title: "Fiber", value: food.fiber, goal: targets.fiber, color: .green)
                    NutrientBar(title: "Sugar", value: food.sugar, goal: targets.sugar, color: .pink)
                    NutrientBar(title: "Sodium", value: food.sodium, goal: targets.sodium, unit: "mg", color: .gray)
                }
                .padding(.top, 8)
            }
            .font(.subheadline)
        }
    }

    private func equationRow(_ label: String, _ value: Double, _ op: String?, bold: Bool = false) -> some View {
        HStack {
            Text(op ?? " ").foregroundStyle(.secondary).frame(width: 12)
            Text(label)
            Spacer()
            Text(value.kcal).monospacedDigit()
        }
        .font(bold ? .subheadline.bold() : .subheadline)
    }

    // MARK: Water

    private var waterCard: some View {
        let units = profile.units
        let glass = Units.glassMl(units)
        let total = water.reduce(0) { $0 + $1.ml }
        let goalGlasses = max(1, Int((targets.waterMl / glass).rounded()))
        let filled = Int((total / glass).rounded(.down))
        return Card {
            HStack {
                Label("Water", systemImage: "drop.fill").font(.headline).foregroundStyle(Color.water)
                Spacer()
                Text("\(Units.water(total, units)) of \(Units.water(targets.waterMl, units))")
                    .font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            }
            HStack(spacing: 6) {
                ForEach(0..<max(goalGlasses, filled), id: \.self) { i in
                    Image(systemName: i < filled ? "drop.fill" : "drop")
                        .font(.title3)
                        .foregroundStyle(i < filled ? Color.water : Color.secondary.opacity(0.4))
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
            HStack {
                Button {
                    if let last = water.last {
                        let id = last.id
                        context.delete(last)
                        Task { await health.deleteEntry(id) }
                    }
                } label: { Label("Undo", systemImage: "minus") }
                    .disabled(water.isEmpty)
                Spacer()
                Button {
                    let e = WaterEntry(date: day.logTimestamp(for: .snack), ml: glass)
                    context.insert(e)
                    let id = e.id, date = e.date
                    Task { await health.saveWater(id: id, ml: glass, date: date) }
                } label: { Label("\(Units.water(glass, units))", systemImage: "plus") }
                    .buttonStyle(.borderedProminent).tint(.water)
            }
            .labelStyle(.titleAndIcon)
            .font(.subheadline)
            .buttonStyle(.bordered)
        }
    }

    // MARK: Meals

    @ViewBuilder
    private func mealSection(_ meal: MealType) -> some View {
        let items = entries.filter { $0.meal == meal }
        Section {
            ForEach(items) { e in
                Button { editing = e } label: { EntryRow(entry: e) }
                    .tint(.primary)
            }
            .onDelete { idx in
                idx.map { items[$0] }.forEach { FoodLogger.delete($0, context: context, health: health) }
            }
            Button {
                onAdd(meal, .search)
            } label: {
                Label("Add food", systemImage: "plus.circle.fill").font(.subheadline.weight(.medium))
            }
        } header: {
            HStack {
                Label(meal.title, systemImage: meal.icon)
                Spacer()
                if !items.isEmpty {
                    Text("\(items.map(\.total.calories).reduce(0, +).kcal) kcal").monospacedDigit()
                }
            }
            .font(.headline)
            .foregroundStyle(.primary)
            .textCase(nil)
        }
    }
}

struct EntryRow: View {
    let entry: FoodEntry

    var body: some View {
        HStack(spacing: 12) {
            if let data = entry.photo, let ui = UIImage(data: data) {
                Image(uiImage: ui).resizable().scaledToFill()
                    .frame(width: 40, height: 40).clipShape(RoundedRectangle(cornerRadius: 8))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name).lineLimit(1)
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Text(entry.total.calories.kcal).monospacedDigit()
        }
    }

    private var subtitle: String {
        var parts: [String] = []
        if !entry.brand.isEmpty { parts.append(entry.brand) }
        let qty = entry.servings == 1 ? "" : "\(Units.oneDecimal(entry.servings)) × "
        parts.append(qty + entry.servingDescription)
        let t = entry.total
        parts.append("P \(Int(t.protein)) · C \(Int(t.carbs)) · F \(Int(t.fat))")
        return parts.joined(separator: " · ")
    }
}
