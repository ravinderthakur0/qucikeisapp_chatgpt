import Foundation

struct PublicQuickiesConfig {
    private static let base = "https://firestore.googleapis.com/v1/projects/quickiesnewsapp/databases/ai-studio-android-quickies-bfc94563-431e-4789-b1a4-e04417eac82a/documents/public_config"
    let session: URLSession

    private func fields(_ document: String) async -> [String: [String: Any]] {
        guard let url = URL(string: Self.base + "/" + document),
              let (data, response) = try? await session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { return [:] }
        return json["fields"] as? [String: [String: Any]] ?? [:]
    }

    func editorial() async -> (Bool, Int)? {
        let config = await fields("editorial")
        guard !config.isEmpty else { return nil }
        let interval = (config["adFrequency"]?["integerValue"] as? String).flatMap(Int.init) ?? 6
        return (config["adsEnabled"]?["booleanValue"] as? Bool ?? true, max(3, min(30, interval)))
    }

    func sources(region: String) async -> [FeedSource] {
        async let general = fields("rss")
        async let local = region.isEmpty ? [:] : fields("local-" + region)
        let values = await (general, local)
        return [("", values.0), (region, values.1)].flatMap { code, fields -> [FeedSource] in
            let array = fields["sources"]?["arrayValue"] as? [String: [[String: Any]]]
            return (array?["values"] ?? []).compactMap { row -> FeedSource? in
                guard let entry = row["mapValue"] as? [String: [String: [String: Any]]],
                    let fields = entry["fields"],
                    let text = fields["url"]?["stringValue"] as? String, let url = URL(string: text),
                    url.scheme == "https", url.host?.contains(".") == true else { return nil }
                return FeedSource(name: fields["publisher"]?["stringValue"] as? String ?? url.host ?? "",
                                  url: url, category: fields["category"]?["stringValue"] as? String ?? "World", region: code,
                                  enabled: fields["enabled"]?["booleanValue"] as? Bool ?? true)
            }
        }
    }
}
