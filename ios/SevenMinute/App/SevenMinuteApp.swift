import SwiftUI
import SwiftData

@main
struct SevenMinuteApp: App {
    @State private var profile = ProfileStore()
    @State private var health = HealthStore()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(profile)
                .environment(health)
        }
        .modelContainer(for: [
            FoodEntry.self, SavedFood.self, WaterEntry.self, WeightEntry.self, WorkoutLog.self,
        ])
    }
}

struct RootView: View {
    @AppStorage("selectedTab") private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            Tab("Workout", systemImage: "figure.run", value: 0) { WorkoutView() }
            Tab("Nutrition", systemImage: "fork.knife", value: 1) { DiaryView() }
            Tab("Today", systemImage: "waveform.path.ecg", value: 4) { TodayView() }
            Tab("Trends", systemImage: "chart.bar.xaxis", value: 2) { TrendsView() }
            Tab("Profile", systemImage: "person.crop.circle", value: 3) { ProfileView() }
        }
    }
}
