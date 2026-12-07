import Foundation
import UIKit

/// Estimates the foods and nutrients in a meal photo (or a text description) with the Claude API.
/// Swift has no official Anthropic SDK, so this calls the Messages API over HTTPS.
enum MealAnalyzer {
    static let model = "claude-opus-5-5"

    struct Analysis: Decodable {
        var meal_name: String
        var notes: String
        var items: [Item]

        struct Item: Decodable, Identifiable {
            var name: String
            var portion: String
            var grams: Double
            var calories: Double
            var protein_g: Double
            var carbs_g: Double
            var fat_g: Double
            var fiber_g: Double
            var sugar_g: Double
            var sodium_mg: Double
            var confidence: String

            var id: String { "\(name)|\(portion)" }

            var foodItem: FoodItem {
                FoodItem(name: name, servingDescription: portion,
                         perServing: Nutrients(calories: calories, protein: protein_g, carbs: carbs_g, fat: fat_g,
                                               fiber: fiber_g, sugar: sugar_g, sodium: sodium_mg),
                         gramsPerServing: grams > 0 ? grams : nil, source: .photo)
            }
        }
    }

    enum AnalyzerError: LocalizedError {
        case missingKey, http(Int, String), refused, empty

        var errorDescription: String? {
            switch self {
            case .missingKey: "Add your Anthropic API key in Profile › Meal photo analysis."
            case .http(let code, let msg): "The Claude API returned an error (\(code)): \(msg)"
            case .refused: "Claude declined to analyze this image. Try another photo or describe the meal instead."
            case .empty: "Claude didn't return any foods. Try a clearer photo or add a description."
            }
        }
    }

    static var hasKey: Bool { !(Keychain.get(Keychain.anthropicKey) ?? "").isEmpty }

    private static let system = """
    You are a registered dietitian estimating the nutrition of a meal from a photo and/or a short description.
    List each distinct food or drink separately. Estimate the portion in everyday units (for example "1 cup", \
    "2 slices", "1 medium") and in grams, then give nutrients for that whole portion using typical USDA values.
    Include cooking oils, butter, dressings, sauces and drinks that are visible or mentioned. Be realistic rather than \
    conservative: people usually underestimate portions. If a nutrition facts label is visible, use its values and the \
    serving shown. If the description contradicts the photo, trust the description. Confidence is "high" when the food \
    and portion are clear, "medium" when the portion is a guess, and "low" when the food itself is uncertain.
    If there is no food, return an empty items list and say so in notes. Keep notes to one or two short sentences, \
    such as assumptions you made.
    """

    private static let schema: [String: Any] = {
        let num: [String: Any] = ["type": "number"]
        let item: [String: Any] = [
            "type": "object",
            "properties": [
                "name": ["type": "string"], "portion": ["type": "string"], "grams": num, "calories": num,
                "protein_g": num, "carbs_g": num, "fat_g": num, "fiber_g": num, "sugar_g": num, "sodium_mg": num,
                "confidence": ["type": "string", "enum": ["high", "medium", "low"]],
            ],
            "required": ["name", "portion", "grams", "calories", "protein_g", "carbs_g", "fat_g", "fiber_g", "sugar_g", "sodium_mg", "confidence"],
            "additionalProperties": false,
        ]
        return [
            "type": "object",
            "properties": [
                "meal_name": ["type": "string"], "notes": ["type": "string"],
                "items": ["type": "array", "items": item],
            ],
            "required": ["meal_name", "notes", "items"],
            "additionalProperties": false,
        ]
    }()

    static func analyze(image: UIImage?, description: String) async throws -> Analysis {
        guard let key = Keychain.get(Keychain.anthropicKey), !key.isEmpty else { throw AnalyzerError.missingKey }

        var content: [[String: Any]] = []
        if let image, let jpeg = image.downscaled(maxDimension: 1280).jpegData(compressionQuality: 0.8) {
            content.append(["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": jpeg.base64EncodedString()]])
        }
        let desc = description.trimmingCharacters(in: .whitespacesAndNewlines)
        var prompt = image == nil ? "Estimate the nutrition of this meal." : "Estimate the nutrition of the meal in this photo."
        if !desc.isEmpty { prompt += "\nDescription from the person who ate it: \(desc)" }
        content.append(["type": "text", "text": prompt])

        let body: [String: Any] = [
            "model": model,
            "max_tokens": 16000,
            "system": system,
            "messages": [["role": "user", "content": content]],
            "output_config": ["effort": "low", "format": ["type": "json_schema", "schema": schema]],
            // If a safety classifier declines, the API retries on a suitable fallback model in the same call.
            "fallbacks": "default",
        ]

        var req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!, timeoutInterval: 120)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "content-type")
        req.setValue(key, forHTTPHeaderField: "x-api-key")
        req.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
        req.setValue("server-side-fallback-2026-07-01", forHTTPHeaderField: "anthropic-beta")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            let msg = (try? JSONDecoder().decode(APIError.self, from: data))?.error.message ?? String(decoding: data, as: UTF8.self)
            throw AnalyzerError.http(status, msg)
        }

        let message = try JSONDecoder().decode(Message.self, from: data)
        if message.stop_reason == "refusal" { throw AnalyzerError.refused }
        guard let text = message.content.last(where: { $0.type == "text" })?.text else { throw AnalyzerError.empty }
        let analysis = try JSONDecoder().decode(Analysis.self, from: Data(text.utf8))
        if analysis.items.isEmpty && analysis.notes.isEmpty { throw AnalyzerError.empty }
        return analysis
    }

    private struct Message: Decodable {
        struct Block: Decodable { var type: String; var text: String? }
        var content: [Block]
        var stop_reason: String?
    }

    private struct APIError: Decodable {
        struct Detail: Decodable { var message: String }
        var error: Detail
    }
}

extension UIImage {
    func downscaled(maxDimension: CGFloat) -> UIImage {
        let longest = max(size.width, size.height)
        guard longest > maxDimension else { return self }
        let scale = maxDimension / longest
        let newSize = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: newSize, format: format).image { _ in draw(in: CGRect(origin: .zero, size: newSize)) }
    }
}
