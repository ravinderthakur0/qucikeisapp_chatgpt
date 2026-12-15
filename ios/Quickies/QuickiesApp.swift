import GoogleMobileAds
import QuickiesCore
import SwiftUI

@main
struct QuickiesApp: App {
    @StateObject private var reader = NewsReader()
    @StateObject private var player = AudioPlayer()
    @State private var shared: NewsStory?
    @AppStorage("quickies_dark_theme") private var theme = false
    @AppStorage("quickies_region") private var region = ""
    @AppStorage("quickies_audio_favourites") private var audioFavourites = ""

    var body: some Scene {
        WindowGroup {
            TabView {
                NavigationStack {
                    NewsScreen(reader: reader, region: region, playBriefing: playDaily)
                }.tabItem { Label("News", systemImage: "newspaper") }
                NavigationStack {
                    AudioScreen(player: player)
                }.tabItem { Label("Audio", systemImage: "waveform") }
                NavigationStack {
                    Form {
                        Toggle("Dark theme", isOn: $theme)
                        Picker("Local region", selection: $region) {
                            Text("Choose a region").tag("")
                            ForEach(IosDailyWeather.provinces.keys.sorted(), id: \.self) { code in
                                Text(IosDailyWeather.provinces[code] ?? code).tag(code)
                            }
                        }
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
        Task {
            let language = Locale.current.language.languageCode?.identifier ?? "en"
            let country = region.isEmpty ? Locale.current.region?.identifier ?? "" : "CA"
            let favourites = Set(audioFavourites.split(separator: "\n").map(String.init))
            let list = await AudioCatalogue.latest(language: language, country: country, favourites: favourites)
            if !list.isEmpty { player.start(list) }
        }
    }
}
