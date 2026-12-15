import QuickiesCore
import SwiftUI

struct AudioScreen: View {
    @ObservedObject var player: AudioPlayer
    @AppStorage("quickies_audio_favourites") private var favouriteText = ""
    @State private var section = "Radio"
    @State private var query = ""
    @State private var radio: [AudioTrack] = []
    @State private var remote: [AudioSource] = []
    @State private var selected: AudioSource?
    @State private var tracks: [AudioTrack] = []

    var body: some View {
        VStack {
            Picker("Audio collection", selection: $section) {
                ForEach(["Radio", "News Briefs", "Podcasts"], id: \.self) { Text($0) }
            }.pickerStyle(.segmented).padding(.horizontal)
            List {
                if section == "Radio" {
                    ForEach(radio) { track in Button(track.title) { player.start([track]) } }
                } else {
                    let local = AudioCatalogue.catalogue().filter { ($0.briefing == true) == (section == "News Briefs") }
                    let visible = local.filter { ReaderCore.shared.matchesSearch(query: query, title: $0.title, author: $0.publisher) }
                    let catalogue = visible + remote.filter { candidate in !visible.contains { $0.id == candidate.id } }
                    ForEach(Array(catalogue.prefix(90))) { source in
                        HStack {
                            Button {
                                if section == "News Briefs" {
                                    Task { if let item = await AudioCatalogue.episodes(source).first { player.start([item]) } }
                                } else { selected = source }
                            } label: {
                                VStack(alignment: .leading) {
                                    Text(source.title)
                                    Text(source.publisher).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Button { toggle(source) } label: {
                                Image(systemName: favourites.contains(source.feed.absoluteString) ? "heart.fill" : "heart")
                            }.buttonStyle(.borderless).accessibilityLabel("Toggle favourite")
                        }
                    }
                }
            }.searchable(text: $query, prompt: "Search audio")
            if let track = player.track {
                HStack {
                    Text(track.title).lineLimit(1)
                    Spacer()
                    Button { player.toggle() } label: { Image(systemName: player.isPlaying ? "pause.fill" : "play.fill") }
                }.padding()
            }
        }
        .task(id: section + "|" + query) {
            if section == "Radio" {
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled else { return }
                let stations = await AudioCatalogue.radio(query)
                if !Task.isCancelled { radio = stations }
            } else if section == "Podcasts", query.count > 2 {
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                let discovered = await AudioCatalogue.discover(query)
                if !Task.isCancelled { remote = discovered }
            } else { remote = [] }
        }
        .sheet(item: $selected) { source in
            NavigationStack {
                List(Array(tracks.enumerated()), id: \.element.id) { index, episode in
                    Button(episode.title) { player.start(tracks, at: index) }
                }.navigationTitle(source.title).task(id: source.id) { tracks = await AudioCatalogue.episodes(source) }
            }
        }
    }

    private var favourites: Set<String> { Set(favouriteText.split(separator: "\n").map(String.init)) }
    private func toggle(_ source: AudioSource) {
        var changed = favourites
        if !changed.insert(source.feed.absoluteString).inserted { changed.remove(source.feed.absoluteString) }
        favouriteText = changed.sorted().joined(separator: "\n")
    }
}
