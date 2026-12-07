import SwiftUI
import SwiftData

/// Log calories (and optionally macros) without looking a food up.
struct QuickAddView: View {
    @Binding var meal: MealType
    let day: Date
    let onAdded: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(HealthStore.self) private var health
    @State private var name = ""
    @State private var calories: Double?
    @State private var protein: Double?
    @State private var carbs: Double?
    @State private var fat: Double?
    @FocusState private var focused: Bool

    var body: some View {
        Form {
            Section {
                TextField("Name (optional)", text: $name)
                numberField("Calories", $calories, unit: "kcal").focused($focused)
            }
            Section("Macros (optional)") {
                numberField("Protein", $protein, unit: "g")
                numberField("Carbs", $carbs, unit: "g")
                numberField("Fat", $fat, unit: "g")
            }
            Section {
                Picker("Meal", selection: $meal) {
                    ForEach(MealType.allCases) { Text($0.title).tag($0) }
                }
            } footer: {
                if let estimate = macroCalories, (calories ?? 0) == 0 {
                    Text("From your macros that's about \(estimate.kcal) kcal.")
                }
            }
        }
        .navigationTitle("Quick add")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Add") { add() }.disabled(totalCalories <= 0).fontWeight(.semibold)
            }
        }
        .onAppear { focused = true }
    }

    private var macroCalories: Double? {
        let p = protein ?? 0, c = carbs ?? 0, f = fat ?? 0
        return p + c + f > 0 ? p * 4 + c * 4 + f * 9 : nil
    }

    private var totalCalories: Double { calories ?? macroCalories ?? 0 }

    private func numberField(_ title: String, _ value: Binding<Double?>, unit: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField("0", value: value, format: .number).keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing).frame(width: 90)
            Text(unit).foregroundStyle(.secondary).frame(width: 34, alignment: .leading)
        }
    }

    private func add() {
        let item = FoodItem(name: name.isEmpty ? "Quick add" : name, servingDescription: "1 serving",
                            perServing: Nutrients(calories: totalCalories, protein: protein ?? 0, carbs: carbs ?? 0, fat: fat ?? 0),
                            source: .quickAdd)
        FoodLogger.log(item, servings: 1, meal: meal, day: day, context: context, health: health)
        onAdded()
    }
}
