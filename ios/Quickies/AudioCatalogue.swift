import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import QuickiesCore

struct AudioSource: Decodable, Identifiable {
    let feed: URL
    let title: String
    let publisher: String
    let language: String?
    let country: String?
    let briefing: Bool?
    let featured: Bool?
    var id: URL { feed }
}

enum AudioCatalogue {
    struct Catalogue: Decodable { let sources: [AudioSource] }
    struct BrowserStation: Decodable { let name: String; let url_resolved: URL; let country: String }
    struct ApplePage: Decodable { let results: [Show] }
    struct Show: Decodable {
        let collectionName: String?
        let artistName: String?
        let feedUrl: URL?
    }

    static func catalogue() -> [AudioSource] {
        guard let data = BundledResources.read("catalogue-v1") else { return [] }
        return (try? JSONDecoder().decode(Catalogue.self, from: data).sources) ?? []
    }

    static func discover(_ query: String) async -> [AudioSource] {
        var url = URLComponents(string: "https://itunes.apple.com/search")
        url?.queryItems = [.init(name: "media", value: "podcast"), .init(name: "limit", value: "24"), .init(name: "term", value: query)]
        guard let endpoint = url?.url, let data = await read(endpoint),
              let result = try? JSONDecoder().decode(ApplePage.self, from: data) else { return [] }
        return result.results.compactMap { item in
            guard let url = item.feedUrl, let name = item.collectionName, url.scheme == "https" else { return nil }
            return AudioSource(feed: url, title: name, publisher: item.artistName ?? "", language: nil, country: nil,
                               briefing: false, featured: false)
        }
    }

    static func radio(_ query: String) async -> [AudioTrack] {
        var url = URLComponents(string: "https://de1.api.radio-browser.info/json/stations/search")
        url?.queryItems = [.init(name: "limit", value: "35"), .init(name: "hidebroken", value: "true"),
                           .init(name: "order", value: "clickcount"), .init(name: "reverse", value: "true"),
                           .init(name: "name", value: query)]
        guard let endpoint = url?.url, let data = await read(endpoint),
              let rows = try? JSONDecoder().decode([BrowserStation].self, from: data) else { return [] }
        var seen = Set<URL>()
        return rows.compactMap {
            guard $0.url_resolved.scheme == "https", seen.insert($0.url_resolved).inserted else { return nil }
            return AudioTrack(title: $0.name, publisher: $0.country, url: $0.url_resolved)
        }
    }

    static func episodes(_ source: AudioSource) async -> [AudioTrack] {
        guard let data = await read(source.feed) else { return [] }
        let delegate = EpisodeDecoder(publisher: source.publisher, brief: source.briefing == true)
        let parser = XMLParser(data: data)
        parser.externalEntityResolvingPolicy = .never
        parser.delegate = delegate
        return parser.parse() ? delegate.rows : []
    }

    static func latest(language: String, country: String, favourites: Set<String>) async -> [AudioTrack] {
        let sources = catalogue().filter {
            $0.briefing == true && $0.language?.split(separator: "-").first.map(String.init) == language &&
                ($0.country?.isEmpty != false || country.isEmpty || $0.country == country)
        }
        let preferred = sources.filter { favourites.contains($0.feed.absoluteString) }
        let candidates = preferred.isEmpty ? sources.filter { $0.featured == true } : preferred
        var tracks: [AudioTrack] = []
        for source in candidates.prefix(6) {
            if Task.isCancelled { return [] }
            if let track = await episodes(source).first, !tracks.contains(where: { $0.id == track.id }) { tracks.append(track) }
        }
        return tracks
    }

    private static func read(_ url: URL) async -> Data? {
        guard url.scheme == "https" else { return nil }
        var request = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 12)
        request.setValue("Quickies/2.1", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200, data.count < 4_000_000 else { return nil }
        return data
    }
}

private final class EpisodeDecoder: NSObject, XMLParserDelegate {
    let publisher: String
    let brief: Bool
    private var title = ""
    private var date = ""
    private var duration = ""
    private var url: URL?
    private var field = ""
    private var item = false
    private var seen = Set<URL>()
    private(set) var rows: [AudioTrack] = []

    init(publisher: String, brief: Bool) { self.publisher = publisher; self.brief = brief }
    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String : String]) {
        if name == "item" { item = true; title = ""; date = ""; duration = ""; url = nil }
        guard item else { return }
        field = name
        if name == "enclosure", attributes["type"]?.hasPrefix("audio") != false,
           let value = attributes["url"], let audio = URL(string: value), audio.scheme == "https" { url = audio }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        switch field { case "title": title += string; case "pubDate": date += string; case "itunes:duration": duration += string; default: break }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        field = ""
        guard item, name == "item" else { return }
        item = false
        guard let url, !title.isEmpty, rows.count < 80, seen.insert(url).inserted else { return }
        let seconds = audioDurationSeconds(duration)
        if brief {
            let parser = DateFormatter()
            parser.locale = Locale(identifier: "en_US_POSIX")
            parser.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
            guard let seconds, (16...1200).contains(seconds), let published = parser.date(from: date.trimmingCharacters(in: .whitespacesAndNewlines)),
                  (-300...259200).contains(Date().timeIntervalSince(published)) else { return }
        }
        rows.append(AudioTrack(title: title, publisher: publisher, url: url, durationSeconds: seconds))
    }
}

func audioDurationSeconds(_ source: String) -> Int? {
    let parts = source.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":", omittingEmptySubsequences: false)
    guard (1...3).contains(parts.count) else { return nil }
    let values = parts.compactMap { part -> Int? in
        guard part.utf8.count <= 5, let value = Int(part), value >= 0 else { return nil }
        return value
    }
    guard values.count == parts.count, !values.dropFirst().contains(where: { $0 > 59 }) else { return nil }
    let seconds = values.reduce(0) { $0 * 60 + $1 }
    return (1...604_800).contains(seconds) ? seconds : nil
}