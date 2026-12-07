import Foundation

/// The four stress bands of the 0–100 score.
enum StressLevel: Int, CaseIterable, Sendable {
    case restorative, normal, moderate, high

    init(score: Double) {
        switch score.rounded() {
        case ..<26: self = .restorative
        case ..<51: self = .normal
        case ..<76: self = .moderate
        default: self = .high
        }
    }

    var title: String {
        switch self {
        case .restorative: "Low"
        case .normal: "Normal"
        case .moderate: "Moderate"
        case .high: "High"
        }
    }

    var range: ClosedRange<Double> {
        switch self {
        case .restorative: 0...25
        case .normal: 26...50
        case .moderate: 51...75
        case .high: 76...100
        }
    }

    var detail: String {
        switch self {
        case .restorative: "Restorative. Heart rate at or below your baseline, HRV at or above it."
        case .normal: "Normal waking alertness, digestion or light focus."
        case .moderate: "Heart rate about 10–15 bpm over baseline or HRV 1–2 SD below it."
        case .high: "Strong fight-or-flight load: acute stress, a heavy meal or alcohol, heat or early illness."
        }
    }
}

/// The four bands of the 0–100 energy level.
enum EnergyLevel: Int, CaseIterable, Sendable {
    case low, fair, good, high

    init(value: Double) {
        switch value.rounded() {
        case ..<26: self = .low
        case ..<51: self = .fair
        case ..<76: self = .good
        default: self = .high
        }
    }

    var title: String {
        switch self {
        case .low: "Low"
        case .fair: "Fair"
        case .good: "Good"
        case .high: "High"
        }
    }
}

struct EnergyPoint: Identifiable, Sendable {
    var date: Date
    var value: Double
    var id: Date { date }
}

/// Your rolling 60-day resting heart rate and overnight HRV.
struct StressBaseline: Sendable {
    var rhrMean: Double
    var rhrSD: Double
    var rhrDays: Int
    var lnHRVMean: Double
    var lnHRVSD: Double
    var hrvNights: Int

    var hrvMean: Double { exp(lnHRVMean) }
    var isUsable: Bool { rhrDays >= 3 }
    var hasHRV: Bool { hrvNights >= 3 }
    var isBuilding: Bool { rhrDays < 14 }
}

/// One scored sedentary window.
struct StressWindow: Identifiable, Sendable {
    var start: Date
    var end: Date
    var heartRate: Double
    var hrv: Double?
    var zHR: Double
    var zHRV: Double?
    var score: Double

    var id: Date { start }
    var mid: Date { start.addingTimeInterval(end.timeIntervalSince(start) / 2) }
    var level: StressLevel { StressLevel(score: score) }
}

/// A day of stress scores and the stats behind them.
struct DailyStress: Sendable {
    var day: Date
    var baseline: StressBaseline
    var windows: [StressWindow]
    /// Starts of windows with heart rate data that were left out because you were moving or had just worked out.
    var activeWindows: [Date]
    var steps: Double
    var activeEnergy: Double
    var restingHR: Double?
    var overnightHRV: Double?
    var energy: EnergyDay

    var current: StressWindow? { windows.last }
    var peak: StressWindow? { windows.max { $0.score < $1.score } }

    /// The average score across every scored window of the day.
    var average: Double? {
        windows.isEmpty ? nil : windows.map(\.score).reduce(0, +) / Double(windows.count)
    }

    func minutes(in level: StressLevel) -> Int {
        windows.filter { $0.level == level }.count * Int(StressModel.windowLength / 60)
    }
}

/// Energy through one day: a morning charge from sleep and recovery, drained by stress and activity.
struct EnergyDay: Sendable {
    var wake: Date
    /// Energy on waking, 0–100.
    var start: Double
    var sleepHours: Double?
    /// How recovered your heart was overnight, 0–1, from HRV and resting heart rate against baseline.
    var recovery: Double?
    /// Energy at the end of each 15-minute window since waking.
    var points: [EnergyPoint]

    var current: Double { points.last?.value ?? start }
    var lowest: Double { points.map(\.value).min() ?? start }
}

/// The stress math: personal baselines, a movement filter, z-scores, and the 0–100 mapping.
enum StressModel {
    struct Sample: Sendable { var date: Date; var value: Double }
    struct Interval: Sendable { var start: Date; var end: Date }

    static let windowLength: TimeInterval = 15 * 60
    static let baselineDays = 60
    /// HRV readings this long before a window still count as fresh.
    static let hrvFreshness: TimeInterval = 15 * 60
    static let postWorkoutBuffer: TimeInterval = 60 * 60
    // Sedentary thresholds, per 15-minute window.
    static let maxSteps = 120.0
    static let maxActiveKcal = 15.0
    /// Steps in the previous window above which heart rate is still settling.
    static let maxPriorSteps = 600.0
    // Floors so a very steady baseline can't turn tiny changes into huge z-scores.
    static let minRHRSD = 2.5
    static let minLnHRVSD = 0.10

    static func score(zHR: Double, zHRV: Double?) -> Double {
        let raw = zHRV.map { 0.45 * zHR + 0.55 * $0 } ?? zHR
        return min(100, max(0, 25 + 20 * raw))
    }

    /// Nights are keyed by the day they end on: anything from noon yesterday to noon today belongs to last night.
    static func nightKey(_ date: Date, calendar: Calendar = .current) -> Date {
        calendar.startOfDay(for: date.addingTimeInterval(12 * 3600))
    }

    /// Joins overlapping sleep records (a watch and a phone often log the same night).
    static func merge(_ intervals: [Interval]) -> [Interval] {
        var merged: [Interval] = []
        for i in intervals.sorted(by: { $0.start < $1.start }) {
            if let last = merged.last, i.start <= last.end {
                merged[merged.count - 1].end = max(last.end, i.end)
            } else {
                merged.append(i)
            }
        }
        return merged
    }

    /// HRV readings taken while asleep, or between midnight and 7 am when there is no sleep data.
    /// `sleep` must be merged and sorted.
    static func overnightHRV(_ hrv: [Sample], sleep: [Interval], calendar: Calendar = .current) -> [Sample] {
        if sleep.isEmpty {
            return hrv.filter { calendar.component(.hour, from: $0.date) < 7 }
        }
        return hrv.filter { s in
            // Last interval starting at or before the sample.
            var lo = 0, hi = sleep.count - 1, found = -1
            while lo <= hi {
                let mid = (lo + hi) / 2
                if sleep[mid].start <= s.date { found = mid; lo = mid + 1 } else { hi = mid - 1 }
            }
            return found >= 0 && s.date <= sleep[found].end
        }
    }

    /// Mean of ln(HRV) for each night.
    static func nightlyLnHRV(_ overnight: [Sample], calendar: Calendar = .current) -> [Date: Double] {
        Dictionary(grouping: overnight.filter { $0.value > 0 }, by: { nightKey($0.date, calendar: calendar) })
            .mapValues { $0.map { log($0.value) }.mean }
    }

    /// Baseline for `today` from the 60 days before it. `nights` comes from `nightlyLnHRV`.
    static func baseline(restingHR: [Sample], nights allNights: [Date: Double], today: Date,
                         calendar: Calendar = .current) -> StressBaseline {
        let todayStart = calendar.startOfDay(for: today)
        let from = calendar.date(byAdding: .day, value: -baselineDays, to: todayStart)!
        let rhrDaily = Dictionary(grouping: restingHR.filter { $0.date >= from && $0.date < todayStart },
                                  by: { calendar.startOfDay(for: $0.date) })
            .values.map { $0.map(\.value).mean }
        let nights = allNights.filter { $0.key >= from && $0.key < todayStart }.map(\.value)
        return StressBaseline(
            rhrMean: rhrDaily.mean, rhrSD: max(minRHRSD, rhrDaily.sd), rhrDays: rhrDaily.count,
            lnHRVMean: nights.mean, lnHRVSD: max(minLnHRVSD, nights.sd), hrvNights: nights.count)
    }

    /// Splits the day into 15-minute windows and scores the sedentary ones.
    /// `steps` and `energy` are sums keyed by window start.
    static func windows(dayStart: Date, now: Date, heartRate: [Sample], hrv: [Sample],
                        steps: [Date: Double], energy: [Date: Double], workouts: [Interval],
                        baseline: StressBaseline) -> (scored: [StressWindow], active: [Date]) {
        guard baseline.isUsable else { return ([], []) }
        let hrByWindow = Dictionary(grouping: heartRate.filter { $0.date >= dayStart && $0.date <= now }) {
            Int($0.date.timeIntervalSince(dayStart) / windowLength)
        }
        var scored: [StressWindow] = []
        var active: [Date] = []
        for index in hrByWindow.keys.sorted() {
            let start = dayStart.addingTimeInterval(Double(index) * windowLength)
            let end = min(now, start.addingTimeInterval(windowLength))
            let prior = start.addingTimeInterval(-windowLength)
            let moving = (steps[start] ?? 0) > maxSteps
                || (energy[start] ?? 0) > maxActiveKcal
                || (steps[prior] ?? 0) > maxPriorSteps
                || workouts.contains { $0.start < end && start < $0.end.addingTimeInterval(postWorkoutBuffer) }
            if moving {
                active.append(start)
                continue
            }
            let hr = hrByWindow[index]!.map(\.value).mean
            let zHR = (hr - baseline.rhrMean) / baseline.rhrSD
            let fresh = hrv.filter { $0.value > 0 && $0.date >= start.addingTimeInterval(-hrvFreshness) && $0.date <= end }
            var hrvValue: Double?
            var zHRV: Double?
            if baseline.hasHRV, !fresh.isEmpty {
                let lnNow = fresh.map { log($0.value) }.mean
                hrvValue = exp(lnNow)
                zHRV = (baseline.lnHRVMean - lnNow) / baseline.lnHRVSD
            }
            scored.append(StressWindow(start: start, end: end, heartRate: hr, hrv: hrvValue, zHR: zHR, zHRV: zHRV,
                                       score: score(zHR: zHR, zHRV: zHRV)))
        }
        return (scored, active)
    }
}

extension StressModel {
    static let defaultWake: TimeInterval = 7 * 3600
    static let sleepNeed = 8.0
    // Energy change per 15-minute window.
    static let napRecharge = 1.5
    static let calmRecharge = 0.25
    static let baseDrain = 0.35
    static let stressDrainPerPoint = 0.02
    static let activeDrain = 0.6
    static let maxActivityDrain = 3.0

    /// Morning charge from sleep and recovery, then each window since waking adds or drains energy.
    /// `sleep` must be merged; `kcal` is active energy keyed by window start.
    static func energy(dayStart: Date, now: Date, windows: [StressWindow], active: [Date], kcal: [Date: Double],
                       sleep: [Interval], restingHR: Double?, lastNightLnHRV: Double?,
                       baseline: StressBaseline) -> EnergyDay {
        let noon = dayStart.addingTimeInterval(12 * 3600)
        let lastNight = sleep.filter { $0.end > dayStart.addingTimeInterval(-6 * 3600) && $0.end <= noon && $0.start < noon }
        let sleepHours = lastNight.isEmpty ? nil : lastNight.reduce(0) { $0 + $1.end.timeIntervalSince($1.start) } / 3600
        let wake = lastNight.last.map { max(dayStart, $0.end) } ?? dayStart.addingTimeInterval(defaultWake)

        var zs: [(Double, Double)] = []
        if baseline.hasHRV, let ln = lastNightLnHRV { zs.append(((ln - baseline.lnHRVMean) / baseline.lnHRVSD, 0.55)) }
        if baseline.isUsable, let rhr = restingHR { zs.append(((baseline.rhrMean - rhr) / baseline.rhrSD, 0.45)) }
        let recovery: Double? = zs.isEmpty ? nil : {
            let z = zs.reduce(0) { $0 + $1.0 * $1.1 } / zs.reduce(0) { $0 + $1.1 }
            return min(1, max(0, 0.5 + 0.2 * z))
        }()
        let parts = [sleepHours.map { min(1, $0 / sleepNeed) }, recovery].compactMap { $0 }
        let start = 20 + 80 * (parts.isEmpty ? 0.7 : parts.mean)

        let byStart = Dictionary(uniqueKeysWithValues: windows.map { ($0.start, $0) })
        let activeSet = Set(active)
        let naps = sleep.filter { $0.start >= wake && $0.start < now }
        var value = start
        var points: [EnergyPoint] = []
        guard now > wake else { return EnergyDay(wake: wake, start: start, sleepHours: sleepHours, recovery: recovery, points: []) }
        var index = Int(wake.timeIntervalSince(dayStart) / windowLength)
        while true {
            let wStart = dayStart.addingTimeInterval(Double(index) * windowLength)
            guard wStart < now else { break }
            let from = max(wStart, wake)
            let to = min(now, wStart.addingTimeInterval(windowLength))
            let fraction = to.timeIntervalSince(from) / windowLength
            let delta: Double
            if naps.contains(where: { $0.start < to && from < $0.end }) {
                delta = napRecharge
            } else if let w = byStart[wStart] {
                delta = w.score <= 25 ? calmRecharge : -(baseDrain + stressDrainPerPoint * (w.score - 25))
            } else if activeSet.contains(wStart) {
                delta = -(activeDrain + min(maxActivityDrain, (kcal[wStart] ?? 0) / 10))
            } else {
                delta = -baseDrain
            }
            value = min(100, max(0, value + delta * fraction))
            points.append(EnergyPoint(date: to, value: value))
            index += 1
        }
        return EnergyDay(wake: wake, start: start, sleepHours: sleepHours, recovery: recovery, points: points)
    }

    /// Everything Apple Health gave for a span of days, ready to score day by day.
    struct HealthData: Sendable {
        var restingHR: [Sample]
        var hrv: [Sample]
        /// Merged asleep intervals.
        var sleep: [Interval]
        var heartRate: [Sample]
        var steps: [Date: Double]
        var kcal: [Date: Double]
        var workouts: [Interval]
    }

    /// Stress and energy for each day from `firstDay` through the day containing `now`.
    static func days(from firstDay: Date, now: Date, data: HealthData, calendar: Calendar = .current) -> [DailyStress] {
        let nights = nightlyLnHRV(overnightHRV(data.hrv, sleep: data.sleep, calendar: calendar), calendar: calendar)
        let hrByDay = Dictionary(grouping: data.heartRate) { calendar.startOfDay(for: $0.date) }
        let hrvByDay = Dictionary(grouping: data.hrv) { calendar.startOfDay(for: $0.date) }
        var result: [DailyStress] = []
        var day = calendar.startOfDay(for: firstDay)
        while day <= now {
            let next = calendar.date(byAdding: .day, value: 1, to: day)!
            let end = min(now, next)
            let base = baseline(restingHR: data.restingHR, nights: nights, today: day, calendar: calendar)
            let (scored, active) = windows(dayStart: day, now: end, heartRate: hrByDay[day] ?? [],
                                           hrv: hrvByDay[day] ?? [], steps: data.steps, energy: data.kcal,
                                           workouts: data.workouts, baseline: base)
            let rhr = data.restingHR.last { $0.date >= day && $0.date < next }?.value
            let energyDay = energy(dayStart: day, now: end, windows: scored, active: active, kcal: data.kcal,
                                   sleep: data.sleep, restingHR: rhr, lastNightLnHRV: nights[day], baseline: base)
            result.append(DailyStress(
                day: day, baseline: base, windows: scored, activeWindows: active,
                steps: data.steps.filter { $0.key >= day && $0.key < next }.values.reduce(0, +),
                activeEnergy: data.kcal.filter { $0.key >= day && $0.key < next }.values.reduce(0, +),
                restingHR: rhr, overnightHRV: nights[day].map { exp($0) }, energy: energyDay))
            day = next
        }
        return result
    }
}

extension Array where Element == Double {
    var mean: Double { isEmpty ? 0 : reduce(0, +) / Double(count) }
    /// Sample standard deviation; 0 for fewer than two values.
    var sd: Double {
        guard count > 1 else { return 0 }
        let m = mean
        return (map { ($0 - m) * ($0 - m) }.reduce(0, +) / Double(count - 1)).squareRoot()
    }
}

#if DEBUG
extension DailyStress {
    /// Today, made up, for previews and the Simulator.
    static var sample: DailyStress { sampleDays(7).last! }

    /// Made-up days ending today, for previews and the Simulator.
    static func sampleDays(_ count: Int) -> [DailyStress] {
        let cal = Calendar.current
        let today = Date.now.startOfDay
        var rng = SystemRandomNumberGenerator()
        var data = StressModel.HealthData(restingHR: [], hrv: [], sleep: [], heartRate: [], steps: [:], kcal: [:], workouts: [])
        let first = today.adding(days: -(count - 1))
        var day = first.adding(days: -StressModel.baselineDays)
        while day <= today {
            let dayIndex = cal.dateComponents([.day], from: first, to: day).day!
            let strain = Double((dayIndex * 7 + 3) % 5) // 0...4, varies day to day
            data.restingHR.append(.init(date: day.addingTimeInterval(8 * 3600), value: 55 + strain * 0.8 + .random(in: -2...2, using: &rng)))
            let sleepEnd = day.addingTimeInterval(6.25 * 3600 + strain * 600)
            data.sleep.append(.init(start: day.addingTimeInterval(-(1 + strain * 0.3) * 3600), end: sleepEnd))
            for h in stride(from: 0.5, to: 6, by: 1.5) {
                data.hrv.append(.init(date: day.addingTimeInterval(h * 3600), value: 50 - strain * 3 + .random(in: -6...6, using: &rng)))
            }
            if day >= first {
                let end = day == today ? Date.now : day.endOfDay
                var t = day
                while t < end {
                    let hour = t.timeIntervalSince(day) / 3600
                    let asleep = t < sleepEnd
                    var hr = asleep ? 51 + .random(in: -2...2, using: &rng)
                        : 62 + strain * 2.5 + 5 * sin(hour / 2.3) + .random(in: -3...3, using: &rng)
                    if hour > 13.5 && hour < 15 && strain >= 2 { hr += 9 }
                    data.heartRate.append(.init(date: t.addingTimeInterval(120), value: hr))
                    let walking = [7.5, 12.25, 17.5].contains { abs(hour - $0) < 0.3 }
                    if walking { data.steps[t] = 900; data.kcal[t] = 45 }
                    if !asleep && Int(hour * 4) % 9 == 0 {
                        data.hrv.append(.init(date: t.addingTimeInterval(300), value: 38 - strain * 2 + .random(in: -5...5, using: &rng)))
                    }
                    t = t.addingTimeInterval(StressModel.windowLength)
                }
            }
            day = day.adding(days: 1)
        }
        data.sleep = StressModel.merge(data.sleep)
        return StressModel.days(from: first, now: .now, data: data)
    }
}
#endif
