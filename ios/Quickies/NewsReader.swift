import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import SwiftUI

@MainActor
final class NewsReader: ObservableObject {
    @Published private(set) var stories: [NewsStory] = []
    @Published private(set) var loading = false
    @Published private(set) var adsEnabled = true
    @Published private(set) var adFrequency = 6
    @Published private(set) var bookmarks: [NewsStory] = []
    private let session = URLSession(configuration: {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 19
        return config
    }())
    private let cache = URL.cachesDirectory.appending(path: "quickies-news.json")
    private var loadedRegion: String?
    private var refreshTime = Date.distantPast

    init() {
        if let saved = UserDefaults.standard.data(forKey: "quickies_bookmarks") {
            bookmarks = (try? JSONDecoder().decode([NewsStory].self, from: saved)) ?? []
        }
        if let disk = try? Data(contentsOf: cache) {
            stories = (try? JSONDecoder().decode([NewsStory].self, from: disk)) ?? []
        }
    }

    func toggle(_ story: NewsStory) {
        if bookmarks.contains(where: { $0.id == story.id }) { bookmarks.removeAll { $0.id == story.id } }
        else { bookmarks.insert(story, at: 0) }
        if let data = try? JSONEncoder().encode(bookmarks) { UserDefaults.standard.set(data, forKey: "quickies_bookmarks") }
    }

    func refresh(region: String, force: Bool = false) async {
        guard !loading, force || loadedRegion != region || Date().timeIntervalSince(refreshTime) > 900 else { return }
        loading = true
        defer { loading = false }
        let backend = PublicQuickiesConfig(session: session)
        async let editorial = backend.editorial()
        async let configured = backend.sources(region: region)
        let allowed = BundledResources.newsSources().filter { $0.region.isEmpty || $0.region == region }
        let remote = await configured
        let disabled = Set(remote.filter { !$0.enabled }.map(\.url))
        let enabled = (remote + allowed).filter { $0.enabled && !disabled.contains($0.url) }.reduce(into: [FeedSource]()) { list, source in
            if !list.contains(where: { $0.url == source.url }) { list.append(source) }
        }
        let settings = await editorial
        if let settings {
            adsEnabled = settings.0
            adFrequency = settings.1
        }
        var downloaded: [NewsStory] = []
        for offset in stride(from: 0, to: min(enabled.count, 45), by: 4) {
            if Task.isCancelled { return }
            let batch = enabled.dropFirst(offset).prefix(4)
            let page = await withTaskGroup(of: [NewsStory].self) { group in
                for feed in batch { group.addTask { [session] in await Self.fetch(feed, session: session) } }
                return await group.reduce(into: [NewsStory]()) { $0 += $1 }
            }
            downloaded += page
            if !page.isEmpty { update(downloaded + stories) }
        }
        if !downloaded.isEmpty {
            loadedRegion = region
            refreshTime = Date()
            if let result = try? JSONEncoder().encode(stories) { try? result.write(to: cache, options: .atomic) }
        }
    }

    private func update(_ input: [NewsStory]) {
        let sorted = input.sorted { ($0.published ?? .distantPast) > ($1.published ?? .distantPast) }
        var identities = Set<String>()
        var headlines = Set<String>()
        stories = Array(sorted.filter {
            identities.insert("\($0.region):\($0.id)").inserted &&
                headlines.insert("\($0.region):" + $0.title.lowercased().filter(\.isLetter)).inserted
        }.prefix(750))
    }

    nonisolated private static func fetch(_ source: FeedSource, session: URLSession) async -> [NewsStory] {
        guard let (data, response) = try? await session.data(from: source.url),
              (response as? HTTPURLResponse)?.statusCode == 200, data.count < 4_000_000 else { return [] }
        let delegate = RssNewsDecoder(source)
        let parser = XMLParser(data: data)
        parser.externalEntityResolvingPolicy = .never
        parser.delegate = delegate
        return parser.parse() ? delegate.stories : []
    }
}
