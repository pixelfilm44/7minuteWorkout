import SwiftUI
import Charts

extension StressLevel {
    var color: Color {
        switch self {
        case .restorative: Color(red: 0.20, green: 0.62, blue: 0.86)
        case .normal: Color(red: 0.25, green: 0.70, blue: 0.45)
        case .moderate: Color(red: 0.96, green: 0.62, blue: 0.15)
        case .high: Color(red: 0.88, green: 0.27, blue: 0.27)
        }
    }
}

extension EnergyLevel {
    var color: Color {
        switch self {
        case .low: Color(red: 0.88, green: 0.27, blue: 0.27)
        case .fair: Color(red: 0.96, green: 0.62, blue: 0.15)
        case .good: Color(red: 0.55, green: 0.75, blue: 0.20)
        case .high: Color(red: 0.18, green: 0.70, blue: 0.42)
        }
    }
}

/// Daily stats: a stress score you can check at any time of day, its timeline, and the heart data behind it.
struct TodayView: View {
    @Environment(HealthStore.self) private var health
    @Environment(\.scenePhase) private var scenePhase
    @State private var stress: DailyStress?
    @State private var loading = true
    @State private var needsAccess = false
    @State private var demo = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) { content }.padding()
            }
            .navigationTitle("Today")
            .refreshable { await load() }
            .task {
                // Re-score every 5 minutes while the screen is open.
                while !Task.isCancelled {
                    await load()
                    try? await Task.sleep(for: .seconds(300))
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await load() } }
            }
        }
    }

    @ViewBuilder private var content: some View {
        if !health.isAvailable && !demo {
            message("Apple Health isn't available", "heart.slash", "The stress score needs Apple Health and an Apple Watch.")
        } else if (!health.enabled || needsAccess) && !demo {
            VStack(spacing: 12) {
                message("Connect Apple Health", "heart.text.square",
                        "Your stress score uses heart rate, HRV, resting heart rate, steps, sleep and workouts from your Apple Watch.")
                Button("Allow access") {
                    Task {
                        await health.connect()
                        await load()
                    }
                }
                .buttonStyle(.borderedProminent)
            }
        } else if let stress {
            if !stress.baseline.isUsable {
                message("Building your baseline", "hourglass",
                        "Wear your Apple Watch for a few days and nights. The score compares today with your own 60-day averages.")
                EnergyCard(day: stress.day, energy: stress.energy)
            } else {
                StressSummaryCard(stress: stress)
                EnergyCard(day: stress.day, energy: stress.energy)
                StressTimelineCard(stress: stress)
                StressZonesCard(stress: stress)
            }
            DailyStatsGrid(stress: stress)
            BaselineCard(baseline: stress.baseline)
            HowItWorksCard()
        } else if loading {
            ProgressView().padding(.top, 60)
        } else {
            message("No data yet", "applewatch", "Wear your Apple Watch to see today's stress score.")
        }
    }

    private func message(_ title: String, _ icon: String, _ text: String) -> some View {
        ContentUnavailableView(title, systemImage: icon, description: Text(text))
    }

    private func load() async {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "stressDemo") {
            demo = true
            stress = .sample
            loading = false
            return
        }
        #endif
        needsAccess = await health.needsAuthorization()
        stress = await health.dailyStress()
        loading = false
    }
}

// MARK: Summary

private struct StressSummaryCard: View {
    let stress: DailyStress

    var body: some View {
        Card {
            if let now = stress.current {
                HStack(spacing: 18) {
                    StressGauge(score: now.score)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Stress now").font(.subheadline).foregroundStyle(.secondary)
                        Text(now.level.title).font(.title.bold()).foregroundStyle(now.level.color)
                        Text("As of \(now.end.formatted(date: .omitted, time: .shortened))")
                            .font(.caption).foregroundStyle(.secondary)
                        if let avg = stress.average {
                            Text("Today's average: \(Int(avg.rounded())) · \(StressLevel(score: avg).title)")
                                .font(.subheadline.weight(.medium)).padding(.top, 4)
                        }
                    }
                    Spacer(minLength: 0)
                }
                Divider()
                InputsRow(window: now, baseline: stress.baseline)
            } else {
                Label("No still moments scored yet today. The score uses times you're sitting or resting with your watch on.",
                      systemImage: "figure.stand")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }
}

private struct StressGauge: View {
    let score: Double

    var body: some View {
        let level = StressLevel(score: score)
        ZStack {
            Circle().stroke(level.color.opacity(0.15), lineWidth: 12)
            Circle().trim(from: 0, to: score / 100)
                .stroke(level.color, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(Int(score.rounded()))")
                .font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                .contentTransition(.numericText())
        }
        .frame(width: 104, height: 104)
        .animation(.spring, value: score)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Stress score \(Int(score.rounded())) of 100, \(level.title)")
    }
}

/// The heart rate and HRV behind a score, against your baseline.
private struct InputsRow: View {
    let window: StressWindow
    let baseline: StressBaseline

    var body: some View {
        HStack(alignment: .top) {
            input("Heart rate", "\(Int(window.heartRate.rounded())) bpm",
                  "baseline \(Int(baseline.rhrMean.rounded()))", z: window.zHR)
            Spacer()
            if let hrv = window.hrv, let z = window.zHRV {
                input("HRV", "\(Int(hrv.rounded())) ms", "baseline \(Int(baseline.hrvMean.rounded()))", z: z)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text("HRV").font(.caption).foregroundStyle(.secondary)
                    Text("No recent reading").font(.subheadline)
                    Text("scored on heart rate").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func input(_ title: String, _ value: String, _ base: String, z: Double) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.subheadline.weight(.semibold)).monospacedDigit()
            Text("\(base) · \(z >= 0 ? "+" : "−")\(String(format: "%.1f", abs(z))) SD stress")
                .font(.caption2).foregroundStyle(.secondary).monospacedDigit()
        }
    }
}

// MARK: Energy

private struct EnergyCard: View {
    let day: Date
    let energy: EnergyDay

    var body: some View {
        let level = EnergyLevel(value: energy.current)
        let points = [EnergyPoint(date: energy.wake, value: energy.start)] + energy.points
        Card {
            HStack(spacing: 18) {
                ZStack {
                    Circle().stroke(level.color.opacity(0.15), lineWidth: 12)
                    Circle().trim(from: 0, to: energy.current / 100)
                        .stroke(level.color, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Image(systemName: "bolt.fill").font(.caption).foregroundStyle(level.color)
                        Text("\(Int(energy.current.rounded()))")
                            .font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit()
                            .contentTransition(.numericText())
                    }
                }
                .frame(width: 104, height: 104)
                .animation(.spring, value: energy.current)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Energy \(Int(energy.current.rounded())) of 100, \(level.title)")
                VStack(alignment: .leading, spacing: 4) {
                    Text("Energy now").font(.subheadline).foregroundStyle(.secondary)
                    Text(level.title).font(.title.bold()).foregroundStyle(level.color)
                    Text("Woke at \(energy.wake.formatted(date: .omitted, time: .shortened)) with \(Int(energy.start.rounded()))")
                        .font(.caption).foregroundStyle(.secondary)
                    Text(details).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            if points.count > 1 {
                Chart(points) { p in
                    AreaMark(x: .value("Time", p.date), y: .value("Energy", p.value))
                        .foregroundStyle(LinearGradient(colors: [level.color.opacity(0.35), level.color.opacity(0.02)],
                                                        startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Time", p.date), y: .value("Energy", p.value))
                        .foregroundStyle(level.color)
                        .interpolationMethod(.monotone)
                }
                .chartXScale(domain: day...day.endOfDay)
                .chartYScale(domain: 0...100)
                .chartYAxis { AxisMarks(position: .leading, values: [0, 50, 100]) }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .hour, count: 6)) { _ in
                        AxisGridLine()
                        AxisValueLabel(format: .dateTime.hour())
                    }
                }
                .frame(height: 120)
            }
        }
    }

    private var details: String {
        var parts: [String] = []
        if let h = energy.sleepHours {
            parts.append("Slept \(Int(h))h \(Int((h * 60).rounded()) % 60)m")
        }
        if let r = energy.recovery {
            parts.append("Recovery \(Int((r * 100).rounded()))%")
        }
        return parts.isEmpty ? "No sleep data last night" : parts.joined(separator: " · ")
    }
}

// MARK: Timeline

private struct StressTimelineCard: View {
    let stress: DailyStress
    @State private var selected: Date?

    private var selectedWindow: StressWindow? {
        guard let selected else { return nil }
        return stress.windows.min { abs($0.mid.timeIntervalSince(selected)) < abs($1.mid.timeIntervalSince(selected)) }
    }

    var body: some View {
        let dayEnd = stress.day.endOfDay
        Card {
            HStack {
                Text("Stress through the day").font(.headline)
                Spacer()
                if let w = selectedWindow {
                    Text("\(w.start.formatted(date: .omitted, time: .shortened)) · \(Int(w.score.rounded())) \(w.level.title)")
                        .font(.caption.weight(.semibold)).foregroundStyle(w.level.color)
                }
            }
            Chart {
                ForEach(StressLevel.allCases, id: \.self) { level in
                    RectangleMark(xStart: .value("Start", stress.day), xEnd: .value("End", dayEnd),
                                  yStart: .value("Low", level.range.lowerBound - (level == .restorative ? 0 : 1)),
                                  yEnd: .value("High", level.range.upperBound))
                        .foregroundStyle(level.color.opacity(0.07))
                }
                ForEach(stress.windows) { w in
                    BarMark(x: .value("Time", w.mid), yStart: .value("Base", 0), yEnd: .value("Stress", max(2, w.score)), width: 3)
                        .foregroundStyle(w.level.color)
                        .opacity(selectedWindow == nil || selectedWindow?.id == w.id ? 1 : 0.35)
                }
                ForEach(stress.activeWindows, id: \.self) { start in
                    PointMark(x: .value("Time", start.addingTimeInterval(StressModel.windowLength / 2)), y: .value("Active", -6))
                        .symbolSize(10)
                        .foregroundStyle(Color.gray)
                }
                if let w = selectedWindow {
                    RuleMark(x: .value("Selected", w.mid)).foregroundStyle(.secondary.opacity(0.5))
                }
            }
            .chartXScale(domain: stress.day...dayEnd)
            .chartYScale(domain: -10...100)
            .chartYAxis {
                AxisMarks(position: .leading, values: [0, 25, 50, 75, 100])
            }
            .chartXAxis {
                AxisMarks(values: .stride(by: .hour, count: 6)) { _ in
                    AxisGridLine()
                    AxisValueLabel(format: .dateTime.hour())
                }
            }
            .chartXSelection(value: $selected)
            .frame(height: 200)
            Text("Gray dots are times you were moving or just after a workout; those count as strain, not stress. Touch the chart to see a time.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: Zones

private struct StressZonesCard: View {
    let stress: DailyStress

    var body: some View {
        let total = max(1, StressLevel.allCases.map { stress.minutes(in: $0) }.reduce(0, +))
        Card {
            HStack {
                Text("Time in each zone").font(.headline)
                Spacer()
                if let peak = stress.peak {
                    Text("Peak \(Int(peak.score.rounded())) at \(peak.start.formatted(date: .omitted, time: .shortened))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(StressLevel.allCases, id: \.self) { level in
                        let m = stress.minutes(in: level)
                        if m > 0 {
                            Rectangle().fill(level.color)
                                .frame(width: max(2, (geo.size.width - 6) * Double(m) / Double(total)))
                        }
                    }
                }
                .clipShape(Capsule())
            }
            .frame(height: 12)
            ForEach(StressLevel.allCases.reversed(), id: \.self) { level in
                HStack {
                    Circle().fill(level.color).frame(width: 10, height: 10)
                    Text(level.title).font(.subheadline)
                    Text("\(Int(level.range.lowerBound))–\(Int(level.range.upperBound))")
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                    Spacer()
                    Text(duration(stress.minutes(in: level))).font(.subheadline).monospacedDigit()
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func duration(_ minutes: Int) -> String {
        minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
    }
}

// MARK: Daily stats

private struct DailyStatsGrid: View {
    let stress: DailyStress

    var body: some View {
        let b = stress.baseline
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            tile("Resting HR", stress.restingHR.map { "\(Int($0.rounded())) bpm" } ?? "—",
                 b.rhrDays > 0 ? "avg \(Int(b.rhrMean.rounded()))" : "", "heart.fill", .red)
            tile("Overnight HRV", stress.overnightHRV.map { "\(Int($0.rounded())) ms" } ?? "—",
                 b.hasHRV ? "avg \(Int(b.hrvMean.rounded()))" : "", "waveform.path.ecg", .purple)
            tile("Steps", stress.steps.formatted(.number.precision(.fractionLength(0))), "", "figure.walk", .green)
            tile("Active energy", stress.activeEnergy.kcal, "kcal", "flame.fill", .orange)
        }
    }

    private func tile(_ title: String, _ value: String, _ sub: String, _ icon: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: icon).font(.caption.weight(.medium)).foregroundStyle(color)
            Text(value).font(.title3.bold()).monospacedDigit()
            Text(sub.isEmpty ? " " : sub).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }
}

private struct BaselineCard: View {
    let baseline: StressBaseline

    var body: some View {
        Card {
            Text("Your baseline").font(.headline)
            LabeledContent("Resting heart rate") {
                Text(baseline.rhrDays > 0 ? "\(Int(baseline.rhrMean.rounded())) ± \(String(format: "%.1f", baseline.rhrSD)) bpm" : "—")
                    .monospacedDigit()
            }
            LabeledContent("Overnight HRV") {
                Text(baseline.hasHRV ? "\(Int(baseline.hrvMean.rounded())) ms" : "Not enough nights").monospacedDigit()
            }
            Text("From \(baseline.rhrDays) days and \(baseline.hrvNights) nights of the last 60."
                 + (baseline.isBuilding ? " Scores get steadier after two weeks." : ""))
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct HowItWorksCard: View {
    var body: some View {
        Card {
            DisclosureGroup("How stress and energy work") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Every 15 minutes you're still, your average heart rate and any fresh HRV reading are compared with your 60-day resting heart rate and overnight HRV. Times you're walking, exercising, or within an hour of a workout are left out.")
                    Text("Heart rate above baseline and HRV below it both raise the score. HRV counts for 55% when there's a recent reading; otherwise heart rate alone is used. 25 is your calm baseline.")
                    ForEach(StressLevel.allCases, id: \.self) { level in
                        HStack(alignment: .top) {
                            Text("\(Int(level.range.lowerBound))–\(Int(level.range.upperBound))")
                                .font(.caption.bold()).foregroundStyle(level.color).frame(width: 52, alignment: .leading)
                            Text("\(level.title): \(level.detail)").font(.caption)
                        }
                    }
                    Text("Energy starts each morning from how long you slept (8 hours is full) and how recovered your heart was overnight: HRV and resting heart rate against your baseline. Through the day it drains a little every 15 minutes, faster when stress is higher or you're active, and recharges during calm rest and naps.")
                    Text("An estimate for awareness, not a medical measurement.").foregroundStyle(.secondary)
                }
                .font(.footnote)
                .padding(.top, 8)
            }
        }
    }
}

#Preview {
    UserDefaults.standard.set(true, forKey: "stressDemo")
    return TodayView().environment(HealthStore())
}
