import SwiftUI
import SwiftData

/// Sheet for adding food to a meal: search, recent and favorite foods, barcode, photo and quick add.
struct AddFoodView: View {
    enum StartMode: String { case search, scan, photo, quickAdd }

    enum Route: Hashable {
        case detail(FoodItem)
        case scan
        case photo
        case quickAdd
    }

    let day: Date
    @State var meal: MealType
    let startMode: StartMode

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(HealthStore.self) private var health
    @Query(sort: \SavedFood.lastUsed, order: .reverse) private var saved: [SavedFood]
    @State private var path: [Route] = []
    @State private var query = ""
    @State private var results: [FoodItem] = []
    @State private var searching = false
    @State private var searchError: String?

    init(day: Date, meal: MealType, startMode: StartMode = .search) {
        self.day = day
        self._meal = State(initialValue: meal)
        self.startMode = startMode
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    Picker("Meal", selection: $meal) {
                        ForEach(MealType.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                if query.isEmpty {
                    Section { actionGrid }
                        .listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
                    copyYesterdaySection
                    savedSections
                } else {
                    searchSections
                }
            }
            .navigationTitle("Add to \(meal.title)")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search foods")
            .task(id: query) { await search() }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .detail(let item):
                    FoodDetailView(item: item, meal: $meal, day: day, onAdded: { dismiss() })
                case .scan:
                    BarcodeScanView(onFound: { path.append(.detail($0)) }, onPhoto: { path.append(.photo) }, onManual: { path.append(.quickAdd) })
                case .photo:
                    PhotoMealView(meal: $meal, day: day, onAdded: { dismiss() })
                case .quickAdd:
                    QuickAddView(meal: $meal, day: day, onAdded: { dismiss() })
                }
            }
            .onAppear {
                guard path.isEmpty else { return }
                switch startMode {
                case .scan: path = [.scan]
                case .photo: path = [.photo]
                case .quickAdd: path = [.quickAdd]
                case .search: break
                }
            }
        }
    }

    private var actionGrid: some View {
        HStack(spacing: 10) {
            ActionTile(title: "Scan", icon: "barcode.viewfinder") { path.append(.scan) }
            ActionTile(title: "Photo", icon: "camera.fill") { path.append(.photo) }
            ActionTile(title: "Quick add", icon: "bolt.fill") { path.append(.quickAdd) }
        }
    }

    // MARK: Copy yesterday

    @ViewBuilder
    private var copyYesterdaySection: some View {
        let previous = FoodLogger.entries(on: day.adding(days: -1), meal: meal, context: context)
        if !previous.isEmpty {
            Section {
                Button {
                    for e in previous {
                        FoodLogger.log(e.item, servings: e.servings, meal: meal, day: day, photo: e.photo, context: context, health: health)
                    }
                    dismiss()
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Label("Copy yesterday's \(meal.title.lowercased())", systemImage: "doc.on.doc")
                        Text("\(previous.count) item\(previous.count == 1 ? "" : "s") · \(previous.map(\.total.calories).reduce(0, +).kcal) kcal · \(previous.map(\.name).joined(separator: ", "))")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                }
            }
        }
    }

    // MARK: Saved

    @ViewBuilder
    private var savedSections: some View {
        let favorites = saved.filter(\.isFavorite)
        if !favorites.isEmpty {
            Section("Favorites") {
                ForEach(favorites) { s in savedRow(s) }
            }
        }
        let recent = saved.filter { !$0.isFavorite }.prefix(25)
        if !recent.isEmpty {
            Section("Recent") {
                ForEach(Array(recent)) { s in savedRow(s) }
            }
        }
        if saved.isEmpty {
            Section {
                ContentUnavailableView("No foods yet", systemImage: "fork.knife",
                                       description: Text("Search, scan a barcode or snap a photo. Foods you log show up here for one-tap re-adding."))
            }
        }
    }

    private func savedRow(_ s: SavedFood) -> some View {
        HStack {
            NavigationLink(value: Route.detail(s.item)) {
                FoodRow(item: s.item)
            }
            Button {
                FoodLogger.log(s.item, servings: s.lastServings, meal: meal, day: day, context: context, health: health)
                dismiss()
            } label: {
                Image(systemName: "plus.circle.fill").font(.title2)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Quick add \(s.name)")
        }
        .swipeActions {
            Button(s.isFavorite ? "Unfavorite" : "Favorite", systemImage: s.isFavorite ? "star.slash" : "star") {
                s.isFavorite.toggle()
            }
            .tint(.yellow)
            Button("Forget", systemImage: "trash", role: .destructive) { context.delete(s) }
        }
    }

    // MARK: Search

    @ViewBuilder
    private var searchSections: some View {
        let q = query.lowercased()
        let local = saved.filter { $0.name.lowercased().contains(q) || $0.brand.lowercased().contains(q) }
        if !local.isEmpty {
            Section("Your foods") { ForEach(local) { savedRow($0) } }
        }
        Section {
            if searching && results.isEmpty {
                HStack { ProgressView(); Text("Searching Open Food Facts…").foregroundStyle(.secondary) }
            } else if let searchError {
                Text(searchError).foregroundStyle(.secondary)
            } else if results.isEmpty {
                Text("No matches. Try fewer words, scan the barcode, or take a photo.").foregroundStyle(.secondary)
            }
            ForEach(results) { item in
                NavigationLink(value: Route.detail(item)) { FoodRow(item: item) }
            }
        } header: {
            Text("Open Food Facts")
        }
        Section {
            Button {
                path.append(.photo)
            } label: {
                Label("Describe \"\(query)\" and let Claude estimate it", systemImage: "sparkles")
            }
        }
    }

    private func search() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { results = []; searching = false; return }
        searching = true
        searchError = nil
        try? await Task.sleep(for: .milliseconds(450))
        guard !Task.isCancelled else { return }
        results = []
        defer { searching = false }
        do {
            let found = try await OpenFoodFacts.search(q)
            guard !Task.isCancelled else { return }
            results = found
        } catch is CancellationError {
        } catch {
            if !Task.isCancelled { searchError = "Search failed: \(error.localizedDescription)" }
        }
    }
}

struct ActionTile: View {
    let title: String
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon).font(.title2)
                Text(title).font(.caption.weight(.medium))
            }
            .frame(maxWidth: .infinity, minHeight: 70)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.accentColor)
    }
}

struct FoodRow: View {
    let item: FoodItem

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).lineLimit(1)
                Text([item.brand, item.servingDescription].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 0) {
                Text(item.perServing.calories.kcal).monospacedDigit()
                Text("kcal").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}
