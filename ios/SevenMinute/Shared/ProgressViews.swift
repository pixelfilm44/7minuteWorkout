import SwiftUI

extension Color {
    static let protein = Color(red: 0.85, green: 0.30, blue: 0.45)
    static let carbs = Color(red: 0.20, green: 0.55, blue: 0.90)
    static let fat = Color(red: 0.95, green: 0.65, blue: 0.15)
    static let water = Color(red: 0.15, green: 0.65, blue: 0.85)
}

/// The calorie ring: fills as you eat and turns red once you pass your budget.
struct CalorieRing: View {
    let eaten: Double
    let budget: Double

    private var fraction: Double { budget > 0 ? eaten / budget : 0 }
    private var over: Bool { eaten > budget }

    var body: some View {
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.15), lineWidth: 14)
            Circle()
                .trim(from: 0, to: min(1, fraction))
                .stroke(over ? Color.red : Color.accentColor, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text(abs(budget - eaten).kcal)
                    .font(.system(size: 34, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text(over ? "Over" : "Remaining").font(.caption).foregroundStyle(over ? .red : .secondary)
            }
        }
        .animation(.spring, value: eaten)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(over ? "\(Int(eaten - budget)) calories over budget" : "\(Int(budget - eaten)) calories remaining")
    }
}

/// A labelled progress bar for one nutrient.
struct NutrientBar: View {
    let title: String
    let value: Double
    let goal: Double
    var unit = "g"
    var color: Color = .accentColor

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.subheadline.weight(.medium))
                Spacer()
                Text("\(Text("\(Int(value.rounded()))").font(.subheadline.weight(.semibold)).monospacedDigit()) \(Text("/ \(Int(goal))\(unit)").font(.caption).foregroundStyle(.secondary))")
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(color.opacity(0.15))
                    Capsule().fill(value > goal * 1.05 ? Color.red.opacity(0.8) : color)
                        .frame(width: geo.size.width * min(1, goal > 0 ? value / goal : 0))
                }
            }
            .frame(height: 8)
            .animation(.spring, value: value)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(Int(value)) of \(Int(goal)) \(unit == "g" ? "grams" : unit)")
    }
}

/// Small ring used for the macro summary row.
struct MacroRing: View {
    let title: String
    let value: Double
    let goal: Double
    let color: Color

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().stroke(color.opacity(0.15), lineWidth: 7)
                Circle().trim(from: 0, to: min(1, goal > 0 ? value / goal : 0))
                    .stroke(color, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(Int(value.rounded()))").font(.callout.bold()).monospacedDigit()
            }
            .frame(width: 58, height: 58)
            .animation(.spring, value: value)
            Text(title).font(.caption.weight(.medium))
            Text("\(Int(max(0, goal - value)))g left").font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title): \(Int(value)) of \(Int(goal)) grams")
    }
}

/// Nutrition facts rows for a food.
struct NutritionTable: View {
    let n: Nutrients

    var body: some View {
        Group {
            row("Calories", n.calories.kcal, bold: true)
            row("Protein", n.protein.grams)
            row("Carbohydrates", n.carbs.grams)
            row("   Fiber", n.fiber.grams)
            row("   Sugar", n.sugar.grams)
            row("Fat", n.fat.grams)
            row("Sodium", "\(Int(n.sodium.rounded())) mg")
        }
    }

    private func row(_ label: String, _ value: String, bold: Bool = false) -> some View {
        LabeledContent(label) { Text(value).monospacedDigit() }
            .fontWeight(bold ? .semibold : .regular)
    }
}

struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) { content }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 18))
    }
}
