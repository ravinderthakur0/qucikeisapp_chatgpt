import QuickiesCore
import SwiftUI

struct NewsScreen: View {
    @ObservedObject var reader: NewsReader
    let region: String
    let briefingPlaying: Bool
    let briefingDuration: Int?
    let playBriefing: () -> Void
    @State private var category = "My Feed"
    @State private var selected: NewsStory?
    @State private var current: String?
    @StateObject private var demo = DemoAdLoader()

    private let categories = Array(ReaderCore.shared.categories.prefix(1)) + ["Local"] +
        Array(ReaderCore.shared.categories.dropFirst())

    private var visibleStories: [NewsStory] {
        reader.stories.filter { story in
            if category == "Local" { return !region.isEmpty && story.region == region }
            if category == "My Feed" { return story.region.isEmpty || story.region == region }
            return story.category == category && story.region.isEmpty
        }
    }

    var body: some View {
        VStack(spacing: 4) {
            categoryBar
            feed(visibleStories)
        }
        .navigationTitle("Quickies")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: reader.adsEnabled) { if reader.adsEnabled { demo.load() } }
        .sheet(item: $selected) { story in
            StoryCard(story: story, reader: reader, visible: true).padding()
        }
    }

    private var categoryBar: some View {
        ScrollView(.horizontal) {
            HStack {
                ForEach(categories, id: \.self) { title in
                    Button(title) {
                        category = title
                        current = nil
                    }
                    .buttonStyle(.bordered)
                    .tint(title == category ? Color.red : Color.secondary)
                }
            }.padding(.horizontal)
        }.scrollIndicators(.hidden)
    }

    private func feed(_ stories: [NewsStory]) -> some View {
        ScrollView(.vertical) {
            LazyVStack(spacing: 8) {
                if category == "My Feed" { dailyCard(firstStoryID: stories.first?.id).id("daily") }
                if stories.isEmpty && category != "My Feed" {
                    if reader.loading { ProgressView().padding() }
                    else { ContentUnavailableView("No stories yet", systemImage: "newspaper") }
                }
                ForEach(Array(stories.enumerated()), id: \.element.id) { index, story in
                    StoryCard(story: story, reader: reader, visible: current == story.id)
                        .containerRelativeFrame(.vertical).id(story.id)
                    if reader.adsEnabled, index + 1 == reader.adFrequency,
                       index + 1 < stories.count, let ad = demo.ad {
                        DemoNativeAdCard(ad: ad).containerRelativeFrame(.vertical).id("demo-native-ad")
                    }
                }
            }.scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $current)
        .refreshable { await reader.refresh(region: region, force: true) }
    }

    private func dailyCard(firstStoryID: String?) -> some View {
        let local = region.isEmpty ? [] : reader.stories.filter { $0.region == region }
        let advance: (() -> Void)?
        if let firstStoryID {
            advance = { withAnimation(.easeInOut(duration: 0.2)) { current = firstStoryID } }
        } else {
            advance = nil
        }
        return DailyCard(local: local, region: region, playing: briefingPlaying, duration: briefingDuration,
                         play: playBriefing, continueToNews: advance, open: { selected = $0 })
    }
}

struct StoryCard: View {
    let story: NewsStory
    @ObservedObject var reader: NewsReader
    let visible: Bool
    @EnvironmentObject var player: AudioPlayer
    @State private var showAi = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let image = story.image {
                AsyncImage(url: image) { result in
                    if let image = result.image { image.resizable().scaledToFill() }
                    else if result.error == nil { ProgressView() }
                }.frame(maxWidth: .infinity).frame(height: 200).clipped()
                 .accessibilityLabel("Article photograph")
            }
            Text(story.title).font(.title.bold())
            if !story.summary.isEmpty { Text(story.summary) }
            Link(story.publisher.isEmpty ? "Read at the publisher" : story.publisher, destination: story.url)
            HStack(spacing: 18) {
                Button { reader.toggle(story) } label: {
                    Image(systemName: reader.bookmarks.contains(where: { $0.id == story.id }) ? "bookmark.fill" : "bookmark")
                }.accessibilityLabel("Toggle bookmark")
                ShareLink(item: SharedLinks.share(story))
                Button { player.read(story) } label: { Image(systemName: "speaker.wave.2") }.accessibilityLabel("Read article aloud")
                Spacer()
                GlassOrb(visible: visible) { showAi = true }
            }
            Spacer(minLength: 0)
        }
        .padding().frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.background, in: RoundedRectangle(cornerRadius: 18))
        .confirmationDialog("AI research", isPresented: $showAi) {
            ForEach(ReaderCore.shared.researchProviders, id: \.self) { provider in
                Button(provider) { openResearch(provider) }
            }
        }
    }

    private func openResearch(_ provider: String) {
        let file = Bundle.main.url(forResource: "master-prompt", withExtension: "txt")
        let defaultPrompt = file.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        let fields = [
            "HEADLINE": story.title, "RSS_DESCRIPTION": story.summary, "PUBLISHER": story.publisher,
            "CATEGORY": story.category, "URL": story.url.absoluteString, "AUTHOR": "Unknown",
            "DATE": story.published?.formatted(date: .complete, time: .omitted) ?? "Unknown"
        ]
        let prompt = fields.reduce(defaultPrompt) { text, field in
            text.replacingOccurrences(of: "[\(field.key)]", with: field.value)
        }
        let base = ["ChatGPT": "https://chatgpt.com/", "Perplexity": "https://www.perplexity.ai/search", "Grok": "https://grok.com/"]
        guard let address = base[provider], var components = URLComponents(string: address) else { return }
        if provider == "Grok" {
            UIPasteboard.general.string = prompt
        } else {
            components.queryItems = [.init(name: "q", value: prompt)]
            if (components.url?.absoluteString.count ?? 0) > 6000 {
                UIPasteboard.general.string = prompt
                components.queryItems = nil
            }
        }
        if let url = components.url { UIApplication.shared.open(url) }
    }
}
