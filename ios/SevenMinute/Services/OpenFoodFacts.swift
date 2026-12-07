import Foundation

/// Barcode lookup and text search against the free Open Food Facts database.
enum OpenFoodFacts {
    private static let fields = "code,product_name,brands,serving_size,serving_quantity,nutriments"
    private static let userAgent = "SevenMinute-iOS/1.0"

    enum LookupError: LocalizedError {
        case notFound
        var errorDescription: String? { "That barcode isn't in Open Food Facts yet." }
    }

    static func product(barcode: String) async throws -> FoodItem {
        let url = URL(string: "https://world.openfoodfacts.org/api/v2/product/\(barcode).json?fields=\(fields)")!
        let json = try await get(url)
        guard (json["status"] as? Int) == 1, let p = json["product"] as? [String: Any], let item = parse(p, barcode: barcode)
        else { throw LookupError.notFound }
        return item
    }

    static func search(_ query: String) async throws -> [FoodItem] {
        do {
            return try await quickSearch(query)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return try await legacySearch(query)
        }
    }

    /// The newer, faster search service.
    private static func quickSearch(_ query: String) async throws -> [FoodItem] {
        var c = URLComponents(string: "https://search.openfoodfacts.org/search")!
        c.queryItems = [.init(name: "q", value: query), .init(name: "page_size", value: "30"), .init(name: "fields", value: fields)]
        let json = try await get(c.url!)
        guard let hits = json["hits"] as? [[String: Any]] else { throw LookupError.notFound }
        return hits.compactMap { parse($0, barcode: $0["code"] as? String) }
    }

    private static func legacySearch(_ query: String) async throws -> [FoodItem] {
        var c = URLComponents(string: "https://world.openfoodfacts.org/cgi/search.pl")!
        c.queryItems = [
            .init(name: "search_terms", value: query), .init(name: "search_simple", value: "1"),
            .init(name: "action", value: "process"), .init(name: "json", value: "1"),
            .init(name: "page_size", value: "30"), .init(name: "fields", value: fields),
        ]
        let json = try await get(c.url!)
        let products = json["products"] as? [[String: Any]] ?? []
        return products.compactMap { parse($0, barcode: $0["code"] as? String) }
    }

    private static func get(_ url: URL) async throws -> [String: Any] {
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: req)
        return (try JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    private static func number(_ v: Any?) -> Double? {
        switch v {
        case let d as Double: d
        case let i as Int: Double(i)
        case let s as String: Double(s)
        default: nil
        }
    }

    /// Builds a food from a product record. Uses per-serving values when the product has a serving size,
    /// otherwise 100 g.
    static func parse(_ p: [String: Any], barcode: String?) -> FoodItem? {
        guard let name = (p["product_name"] as? String)?.trimmingCharacters(in: .whitespaces), !name.isEmpty,
              let n = p["nutriments"] as? [String: Any] else { return nil }

        func per100(_ key: String) -> Double { number(n["\(key)_100g"]) ?? 0 }
        var kcal100 = number(n["energy-kcal_100g"])
        if kcal100 == nil, let kj = number(n["energy_100g"]) { kcal100 = kj / 4.184 }
        guard let kcal100 else { return nil }

        let per100g = Nutrients(calories: kcal100, protein: per100("proteins"), carbs: per100("carbohydrates"),
                                fat: per100("fat"), fiber: per100("fiber"), sugar: per100("sugars"),
                                sodium: per100("sodium") * 1000)
        // The legacy API returns brands as "A, B"; the search service as ["xx:A", ...].
        let firstBrand = (p["brands"] as? String)?.split(separator: ",").first.map(String.init) ?? (p["brands"] as? [String])?.first
        let brand = (firstBrand ?? "").replacingOccurrences(of: #"^[a-z]{2}:"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)

        if let grams = number(p["serving_quantity"]), grams > 0 {
            let label = (p["serving_size"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "\(Units.oneDecimal(grams)) g"
            return FoodItem(name: name, brand: brand, servingDescription: label, perServing: per100g.scaled(grams / 100),
                            barcode: barcode, gramsPerServing: grams, source: .search)
        }
        return FoodItem(name: name, brand: brand, servingDescription: "100 g", perServing: per100g,
                        barcode: barcode, gramsPerServing: 100, source: .search)
    }
}
