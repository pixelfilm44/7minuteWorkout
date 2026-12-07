import SwiftUI
import SwiftData

/// Choose how much of a food you had, see its nutrition, and add it to a meal.
struct FoodDetailView: View {
    let item: FoodItem
    @Binding var meal: MealType
    let day: Date
    let onAdded: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(HealthStore.self) private var health
    @Environment(ProfileStore.self) private var profile
    @State private var amount: Double = 1
    @State private var inGrams = false
    @State private var favorite = false

    private var servings: Double {
        inGrams ? amount / (item.gramsPerServing ?? 100) : amount
    }

    private var total: Nutrients { item.perServing.scaled(servings) }

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.name).font(.title3.bold())
                    if !item.brand.isEmpty { Text(item.brand).foregroundStyle(.secondary) }
                    Text("Serving: \(item.servingDescription)").font(.caption).foregroundStyle(.secondary)
                }
            }

            Section("Amount") {
                if item.gramsPerServing != nil {
                    Picker("Unit", selection: $inGrams) {
                        Text("Servings").tag(false)
                        Text("Grams").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: inGrams) { _, grams in
                        let g = item.gramsPerServing ?? 100
                        amount = grams ? (amount * g).rounded() : max(0.25, (amount / g * 4).rounded() / 4)
                    }
                }
                HStack {
                    TextField("Amount", value: $amount, format: .number.precision(.fractionLength(0...2)))
                        .keyboardType(.decimalPad)
                        .font(.title2.monospacedDigit())
                    Text(inGrams ? "g" : (amount == 1 ? "serving" : "servings")).foregroundStyle(.secondary)
                    Stepper("", value: $amount, in: 0...10_000, step: inGrams ? 10 : 0.25).labelsHidden()
                }
                Picker("Meal", selection: $meal) {
                    ForEach(MealType.allCases) { Label($0.title, systemImage: $0.icon).tag($0) }
                }
            }

            Section {
                HStack {
                    macro("Protein", total.protein, .protein)
                    macro("Carbs", total.carbs, .carbs)
                    macro("Fat", total.fat, .fat)
                }
                NutritionTable(n: total)
            } header: {
                Text("Nutrition")
            } footer: {
                Text("\(Int(total.calories / max(1, profile.targets.calories) * 100))% of your daily calorie goal.")
            }

            Section {
                Toggle("Favorite", systemImage: "star", isOn: $favorite)
            }
        }
        .navigationTitle("Add food")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Add") { add() }.disabled(servings <= 0).fontWeight(.semibold)
            }
        }
        .onAppear {
            if let saved = FoodLogger.savedFood(key: item.key, context: context) {
                favorite = saved.isFavorite
                amount = saved.lastServings
            }
        }
    }

    private func macro(_ t: String, _ g: Double, _ c: Color) -> some View {
        VStack {
            Text(g.grams).font(.headline.monospacedDigit()).foregroundStyle(c)
            Text(t).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func add() {
        FoodLogger.log(item, servings: servings, meal: meal, day: day, context: context, health: health)
        FoodLogger.savedFood(key: item.key, context: context)?.isFavorite = favorite
        onAdded()
    }
}

/// Edit or delete a logged entry.
struct EntryEditView: View {
    @Bindable var entry: FoodEntry
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(HealthStore.self) private var health
    @State private var favorite = false

    var body: some View {
        NavigationStack {
            Form {
                if let data = entry.photo, let ui = UIImage(data: data) {
                    Section {
                        Image(uiImage: ui).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                }
                Section {
                    TextField("Name", text: $entry.name).font(.headline)
                    LabeledContent("Serving", value: entry.servingDescription)
                    HStack {
                        Text("Servings")
                        Spacer()
                        TextField("Servings", value: $entry.servings, format: .number.precision(.fractionLength(0...2)))
                            .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 70)
                        Stepper("", value: $entry.servings, in: 0...50, step: 0.25).labelsHidden()
                    }
                    Picker("Meal", selection: Binding(get: { entry.meal }, set: { entry.meal = $0 })) {
                        ForEach(MealType.allCases) { Text($0.title).tag($0) }
                    }
                    Toggle("Favorite", systemImage: "star", isOn: $favorite)
                }
                Section("Nutrition") { NutritionTable(n: entry.total) }
                Section {
                    Button("Delete entry", role: .destructive) {
                        FoodLogger.delete(entry, context: context, health: health)
                        dismiss()
                    }
                }
            }
            .navigationTitle(entry.meal.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        FoodLogger.savedFood(key: entry.item.key, context: context)?.isFavorite = favorite
                        FoodLogger.updated(entry, context: context, health: health)
                        dismiss()
                    }
                }
            }
            .onAppear {
                favorite = FoodLogger.savedFood(key: entry.item.key, context: context)?.isFavorite ?? false
            }
        }
        .presentationDetents([.medium, .large])
    }
}
