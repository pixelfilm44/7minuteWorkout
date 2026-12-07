import SwiftUI
import SwiftData
import PhotosUI

/// Photograph a meal (or describe it) and let Claude estimate each food's portion and nutrition.
/// Every estimate is shown for review before anything is logged.
struct PhotoMealView: View {
    @Binding var meal: MealType
    let day: Date
    let onAdded: () -> Void

    @Environment(\.modelContext) private var context
    @Environment(HealthStore.self) private var health
    @State private var image: UIImage?
    @State private var pickerItem: PhotosPickerItem?
    @State private var showCamera = false
    @State private var details = ""
    @State private var analyzing = false
    @State private var error: String?
    @State private var analysis: MealAnalyzer.Analysis?
    @State private var included: [String: Bool] = [:]
    @State private var portions: [String: Double] = [:]

    private let cameraAvailable = UIImagePickerController.isSourceTypeAvailable(.camera)

    var body: some View {
        Form {
            if !MealAnalyzer.hasKey {
                Section {
                    Label("Add your Anthropic API key in Profile › Meal photo analysis to use this.", systemImage: "key")
                        .foregroundStyle(.orange)
                }
            }

            Section {
                if let image {
                    Image(uiImage: image).resizable().scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(alignment: .topTrailing) {
                            Button { self.image = nil; analysis = nil } label: {
                                Image(systemName: "xmark.circle.fill").font(.title2).symbolRenderingMode(.palette)
                                    .foregroundStyle(.white, .black.opacity(0.5))
                            }
                            .padding(8)
                            .accessibilityLabel("Remove photo")
                        }
                }
                HStack {
                    if cameraAvailable {
                        Button("Take photo", systemImage: "camera") { showCamera = true }
                            .buttonStyle(.bordered)
                    }
                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        Label(cameraAvailable ? "Library" : "Choose photo", systemImage: "photo.on.rectangle")
                    }
                    .buttonStyle(.bordered)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            } footer: {
                Text("Works with plates of food, packaged snacks and nutrition labels.")
            }

            Section {
                TextField("e.g. large bowl, cooked in olive oil, half the rice", text: $details, axis: .vertical)
                    .lineLimit(2...5)
            } header: {
                Text(image == nil ? "Describe your meal" : "Details (optional)")
            }

            Section {
                Button {
                    Task { await analyze() }
                } label: {
                    HStack {
                        Spacer()
                        if analyzing {
                            ProgressView().padding(.trailing, 6)
                            Text("Estimating…")
                        } else {
                            Label(analysis == nil ? "Estimate nutrition" : "Estimate again", systemImage: "sparkles")
                        }
                        Spacer()
                    }
                    .fontWeight(.semibold)
                }
                .disabled(analyzing || !MealAnalyzer.hasKey || (image == nil && details.trimmingCharacters(in: .whitespaces).isEmpty))
            } footer: {
                if let error { Text(error).foregroundStyle(.red) }
            }

            if let analysis { resultSections(analysis) }
        }
        .navigationTitle("Meal photo")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if analysis != nil {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") { addSelected() }.fontWeight(.semibold).disabled(selectedCount == 0)
                }
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker(image: $image).ignoresSafeArea()
        }
        .onChange(of: pickerItem) { _, item in
            Task {
                if let data = try? await item?.loadTransferable(type: Data.self), let ui = UIImage(data: data) {
                    image = ui
                    analysis = nil
                }
            }
        }
        .onChange(of: image) { _, new in
            // Start estimating as soon as a photo is chosen.
            if new != nil && MealAnalyzer.hasKey && analysis == nil && !analyzing { Task { await analyze() } }
        }
    }

    // MARK: Results

    private var selectedCount: Int { analysis?.items.filter { included[$0.id] ?? true }.count ?? 0 }

    private func portion(_ item: MealAnalyzer.Analysis.Item) -> Double { portions[item.id] ?? 1 }

    private var selectedTotal: Nutrients {
        (analysis?.items ?? []).filter { included[$0.id] ?? true }
            .map { $0.foodItem.perServing.scaled(portion($0)) }.sum
    }

    @ViewBuilder
    private func resultSections(_ a: MealAnalyzer.Analysis) -> some View {
        Section {
            ForEach(a.items) { item in
                VStack(alignment: .leading, spacing: 8) {
                    Toggle(isOn: Binding(get: { included[item.id] ?? true }, set: { included[item.id] = $0 })) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(item.name).fontWeight(.medium)
                                confidenceBadge(item.confidence)
                            }
                            Text("\(item.portion) · \(Int(item.grams)) g").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    HStack {
                        Text("\((item.calories * portion(item)).kcal) kcal").monospacedDigit().fontWeight(.semibold)
                        Text("P \(Int(item.protein_g * portion(item))) · C \(Int(item.carbs_g * portion(item))) · F \(Int(item.fat_g * portion(item)))")
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Stepper("\(portionLabel(portion(item)))", value: Binding(get: { portion(item) }, set: { portions[item.id] = $0 }),
                                in: 0.25...4, step: 0.25)
                            .font(.caption.monospacedDigit())
                            .fixedSize()
                    }
                    .opacity((included[item.id] ?? true) ? 1 : 0.4)
                }
            }
        } header: {
            Text(a.meal_name)
        } footer: {
            if !a.notes.isEmpty { Text(a.notes) }
        }

        Section("Total for \(meal.title.lowercased())") {
            HStack {
                Text("\(selectedTotal.calories.kcal) kcal").font(.title3.bold()).monospacedDigit()
                Spacer()
                Text("P \(Int(selectedTotal.protein))g · C \(Int(selectedTotal.carbs))g · F \(Int(selectedTotal.fat))g")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Picker("Meal", selection: $meal) {
                ForEach(MealType.allCases) { Text($0.title).tag($0) }
            }
            Button {
                addSelected()
            } label: {
                Text("Add \(selectedCount) item\(selectedCount == 1 ? "" : "s") to \(meal.title)").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(selectedCount == 0)
            .listRowBackground(Color.clear)
        }
    }

    private func portionLabel(_ p: Double) -> String { "×\(Units.oneDecimal(p))" }

    private func confidenceBadge(_ c: String) -> some View {
        let color: Color = c == "high" ? .green : c == "medium" ? .orange : .red
        return Text(c).font(.caption2.weight(.semibold))
            .padding(.horizontal, 6).padding(.vertical, 1)
            .background(color.opacity(0.15), in: Capsule()).foregroundStyle(color)
            .accessibilityLabel("\(c) confidence")
    }

    // MARK: Actions

    private func analyze() async {
        analyzing = true
        error = nil
        defer { analyzing = false }
        do {
            let result = try await MealAnalyzer.analyze(image: image, description: details)
            included = [:]
            portions = [:]
            analysis = result
            if result.items.isEmpty { error = result.notes }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func addSelected() {
        guard let analysis else { return }
        let thumb = image?.downscaled(maxDimension: 400).jpegData(compressionQuality: 0.7)
        for item in analysis.items where included[item.id] ?? true {
            FoodLogger.log(item.foodItem, servings: portion(item), meal: meal, day: day, photo: thumb, context: context, health: health)
        }
        onAdded()
    }
}

/// Wraps the system camera.
struct CameraPicker: UIViewControllerRepresentable {
    @Binding var image: UIImage?
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            parent.image = info[.originalImage] as? UIImage
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}
