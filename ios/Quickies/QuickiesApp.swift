import GoogleMobileAds
import QuickiesCore
import SwiftUI

@main
struct QuickiesApp: App {
    @StateObject private var reader = NewsReader()
    @StateObject private var player = AudioPlayer()
    @State private var shared: NewsStory?
    @State private var dailyTracks: Set<URL> = []
    @State private var startingDaily = false
    @AppStorage("quickies_dark_theme") private var theme = false
    @AppStorage("quickies_region") private var region = ""
    @AppStorage("quickies_audio_favourites") private var audioFavourites = ""

    var body: some Scene {
        WindowGroup {
            TabView {
                NavigationStack {
                    let briefing = player.track.flatMap { dailyTracks.contains($0.id) ? $0 : nil }
                    NewsScreen(reader: reader, region: region, briefingPlaying: player.isPlaying && briefing != nil,
                               briefingDuration: briefing?.durationSeconds, playBriefing: playDaily)
                }.tabItem { Label("News", systemImage: "newspaper") }
                NavigationStack {
                    AudioScreen(player: player)
                }.tabItem { Label("Audio", systemImage: "waveform") }
                NavigationStack {
                    Form {
                        Toggle("Dark theme", isOn: $theme)
                        Picker("Local region", selection: $region) {
                            Text("Choose a region").tag("")
                            ForEach(ReaderRegion.available) { region in
                                Text(region.label).tag(region.id)
                            }
                        }
                        DailyPreferences()
                        Section("Bookmarks") {
                            ForEach(reader.bookmarks) { story in Button(story.title) { shared = story } }
                        }
                    }.navigationTitle("Profile")
                }.tabItem { Label("Profile", systemImage: "person.crop.circle") }
            }
            .environmentObject(player)
            .preferredColorScheme(theme ? .dark : .light)
            .onOpenURL { if let item = SharedLinks.open($0) { shared = reader.stories.first { $0.id == item.id } ?? item } }
            .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
                if let url = activity.webpageURL, let item = SharedLinks.open(url) {
                    shared = reader.stories.first { $0.id == item.id } ?? item
                }
            }
            .sheet(item: $shared) { StoryCard(story: $0, reader: reader, visible: true).padding() }
            .task(id: region) { await reader.refresh(region: region) }
            .task {
                #if DEBUG
                _ = await MobileAds.shared.start()
                #endif
            }
        }
    }

    private func playDaily() {
        if let track = player.track, dailyTracks.contains(track.id) { player.toggle(); return }
        guard !startingDaily else { return }
        startingDaily = true
        Task {
            defer { startingDaily = false }
            let language = Locale.current.language.languageCode?.identifier ?? "en"
            let country = ReaderRegion.available.first(where: { $0.id == region })?.country ?? Locale.current.region?.identifier ?? ""
            let favourites = Set(audioFavourites.split(separator: "\n").map(String.init))
            let list = await AudioCatalogue.latest(language: language, country: country, favourites: favourites)
            if !list.isEmpty { dailyTracks = Set(list.map(\.id)); player.start(list) }
        }
    }
}
