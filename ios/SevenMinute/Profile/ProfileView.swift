import SwiftUI
import SwiftData

/// Age, sex, height, weight, activity and goal fields, shared by onboarding and the Profile tab.
struct BodyFields: View {
    @Binding var p: Profile

    var body: some View {
        Section("About you") {
            Picker("Units", selection: $p.units) {
                ForEach(UnitSystem.allCases) { Text($0.title).tag($0) }
            }
            Stepper("Age: \(p.age)", value: $p.age, in: 13...100)
            Picker("Sex", selection: $p.sex) {
                ForEach(Sex.allCases) { Text($0.title).tag($0) }
            }
            heightField
            weightField
        }
        Section {
            Picker("Activity level", selection: $p.activity) {
                ForEach(ActivityLevel.allCases) { a in
                    VStack(alignment: .leading) {
                        Text(a.title)
                        Text(a.detail).font(.caption).foregroundStyle(.secondary)
                    }
                    .tag(a)
                }
            }
            .pickerStyle(.navigationLink)
            Picker("Goal", selection: $p.goal) {
                ForEach(WeightGoal.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.navigationLink)
        } header: {
            Text("Activity and goal")
        } footer: {
            Text("Choose your activity level without counting workouts. Workouts add to each day's calorie budget, like in MyFitnessPal.")
        }
    }

    @ViewBuilder
    private var heightField: some View {
        if p.units == .imperial {
            let totalIn = Int((p.heightCm / 2.54).rounded())
            HStack {
                Text("Height")
                Spacer()
                Picker("Feet", selection: Binding(get: { totalIn / 12 }, set: { p.heightCm = Double($0 * 12 + totalIn % 12) * 2.54 })) {
                    ForEach(4...7, id: \.self) { Text("\($0) ft").tag($0) }
                }
                .labelsHidden()
                Picker("Inches", selection: Binding(get: { totalIn % 12 }, set: { p.heightCm = Double((totalIn / 12) * 12 + $0) * 2.54 })) {
                    ForEach(0...11, id: \.self) { Text("\($0) in").tag($0) }
                }
                .labelsHidden()
            }
        } else {
            Stepper("Height: \(Int(p.heightCm.rounded())) cm", value: $p.heightCm, in: 120...230, step: 1)
        }
    }

    private var weightField: some View {
        let imperial = p.units == .imperial
        return HStack {
            Text("Weight")
            Spacer()
            TextField("Weight", value: Binding(
                get: { ((imperial ? p.weightKg * Units.lbPerKg : p.weightKg) * 10).rounded() / 10 },
                set: { p.weightKg = imperial ? $0 / Units.lbPerKg : $0 }),
                format: .number.precision(.fractionLength(0...1)))
                .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 80)
            Text(imperial ? "lb" : "kg").foregroundStyle(.secondary)
        }
    }
}

struct TargetsSummary: View {
    let p: Profile

    var body: some View {
        let t = p.targets
        Section {
            LabeledContent("Resting burn (BMR)", value: "\(t.bmr.kcal) kcal")
            LabeledContent("With daily activity", value: "\(t.tdee.kcal) kcal")
            LabeledContent("Daily calorie goal") { Text("\(t.calories.kcal) kcal").fontWeight(.bold).foregroundStyle(Color.accentColor) }
            LabeledContent("Protein · carbs · fat", value: "\(Int(t.protein)) g · \(Int(t.carbs)) g · \(Int(t.fat)) g")
        } header: {
            Text("Your daily targets")
        } footer: {
            Text("Calculated with the Mifflin–St Jeor equation. This is an estimate, not medical advice. Talk to a doctor or dietitian before a big change in diet, and the goal never drops below \(p.sex == .male ? "1,500" : "1,200") kcal.")
        }
    }
}

struct OnboardingView: View {
    @Environment(ProfileStore.self) private var store
    @Environment(HealthStore.self) private var health
    @Environment(\.dismiss) private var dismiss
    @State private var p = Profile()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Image(systemName: "fork.knife.circle.fill").font(.system(size: 44)).foregroundStyle(Color.accentColor)
                        Text("Let's set your daily goals").font(.title2.bold())
                        Text("Your age, height and weight set a calorie and macro budget. You can change these any time in Profile.")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 6)
                    if health.isAvailable {
                        Button("Fill in from Apple Health", systemImage: "heart.fill") { Task { await fillFromHealth() } }
                    }
                }
                BodyFields(p: $p)
                TargetsSummary(p: p)
            }
            .navigationTitle("Welcome")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start tracking") {
                        p.isSet = true
                        store.profile = p
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear { p = store.profile }
        }
    }

    private func fillFromHealth() async {
        guard await health.connect() else { return }
        if let a = health.age() { p.age = a }
        if let s = health.sex() { p.sex = s }
        if let h = await health.latestHeightCm() { p.heightCm = h }
        if let w = await health.latestWeightKg() { p.weightKg = w }
    }
}

struct ProfileView: View {
    @Environment(ProfileStore.self) private var store
    @Environment(HealthStore.self) private var health
    @Environment(\.modelContext) private var context
    @State private var apiKey = Keychain.get(Keychain.anthropicKey) ?? ""
    @State private var keySaved = false
    @State private var useCustom = false
    @State private var healthMessage: String?

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            Form {
                BodyFields(p: $store.profile)

                Section("Nutrition goals") {
                    Picker("Macro split", selection: $store.profile.macroSplit) {
                        ForEach(MacroSplit.allCases) { m in
                            VStack(alignment: .leading) {
                                Text(m.title)
                                Text(m.label).font(.caption).foregroundStyle(.secondary)
                            }
                            .tag(m)
                        }
                    }
                    .pickerStyle(.navigationLink)
                    Toggle("Set my own calorie goal", isOn: Binding(
                        get: { store.profile.customCalories != nil },
                        set: { store.profile.customCalories = $0 ? store.profile.targets.calories : nil }))
                    if let custom = store.profile.customCalories {
                        Stepper("\(custom.kcal) kcal", value: Binding(get: { custom }, set: { store.profile.customCalories = $0 }),
                                in: 1000...6000, step: 50)
                    }
                    Stepper("Water: \(Units.water(store.profile.waterGoalMl, store.units))",
                            value: $store.profile.waterGoalMl, in: 500...6000, step: Units.glassMl(store.units))
                }

                TargetsSummary(p: store.profile)

                Section {
                    if !health.isAvailable {
                        Text("Apple Health isn't available on this device.").foregroundStyle(.secondary)
                    } else if health.enabled {
                        Label("Connected", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        Toggle("Add Apple Health active calories", isOn: $store.profile.useHealthActiveEnergy)
                        Button("Update weight from Apple Health", systemImage: "scalemass") {
                            Task {
                                if let kg = await health.latestWeightKg() {
                                    store.profile.weightKg = kg
                                    healthMessage = "Weight updated to \(Units.weight(kg, store.units))."
                                } else {
                                    healthMessage = "No weight found in Apple Health."
                                }
                            }
                        }
                        Button("Turn off sync", role: .destructive) { health.enabled = false }
                    } else {
                        Button("Connect Apple Health", systemImage: "heart.fill") {
                            Task { await health.connect() }
                        }
                    }
                } header: {
                    Text("Apple Health")
                } footer: {
                    Text(healthMessage ?? "Saves workouts, meals, water and weight to Health. With active calories on, movement your iPhone or Apple Watch records is added to your food budget (in-app workouts aren't counted twice).")
                }

                Section {
                    SecureField("sk-ant-…", text: $apiKey)
                        .textContentType(.password)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    Button(keySaved ? "Saved" : "Save key") {
                        Keychain.set(apiKey.trimmingCharacters(in: .whitespacesAndNewlines), for: Keychain.anthropicKey)
                        keySaved = true
                    }
                    .disabled(apiKey.isEmpty)
                    Link("Get an API key", destination: URL(string: "https://console.anthropic.com/settings/keys")!)
                } header: {
                    Text("Meal photo analysis")
                } footer: {
                    Text("Photos and descriptions are sent to Claude (\(MealAnalyzer.model)) to estimate nutrition, billed to your Anthropic account (a few cents per photo). The key is stored only in this device's Keychain.")
                }
                .onChange(of: apiKey) { keySaved = false }
            }
            .navigationTitle("Profile")
            .scrollDismissesKeyboard(.interactively)
        }
    }
}
