import Foundation

struct NewsStory: Identifiable, Codable {
    let id: String
    let title: String
    let publisher: String
    let summary: String
    let url: URL
    let image: URL?
    let category: String
    let region: String
    let published: Date?
}

struct FeedSource {
    let name: String
    let url: URL
    let category: String
    let region: String
    var enabled = true
}

enum BundledResources {
    static func read(_ file: String) -> Data? {
        guard let url = Bundle.main.url(forResource: file, withExtension: "json") else { return nil }
        return try? Data(contentsOf: url)
    }

    static func newsSources() -> [FeedSource] {
        guard let data = read("default-feeds"),
              let rows = (try? JSONSerialization.jsonObject(with: data)) as? [[String]] else { return [] }
        return rows.compactMap { row in
            guard row.count == 5, let url = URL(string: row[2]) else { return nil }
            return FeedSource(name: row[1], url: url, category: row[3], region: row[4])
        }
    }
}
