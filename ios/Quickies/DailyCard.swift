import QuickiesCore
import SwiftUI

struct DailyCard: View {
    struct Entry: Decodable {
        struct Fact: Decodable { let year: Int; let text: String; let attribution: URL }
        let history: Fact
        let word: [String]
        let motivation: String
    }

    let local: [NewsStory]
    let region: String
    let playing: Bool
    let play: () -> Void
    let open: (NewsStory) -> Void
    @Environment(\.colorScheme) private var theme
    @AppStorage("quickies_daily_disabled") private var disabled = ""
    private func enabled(_ name: String) -> Bool { !disabled.split(separator: "|").contains(Substring(name)) }

    private static let content: [String: Entry] = {
        guard let data = BundledResources.read("daily") else { return [:] }
        return (try? JSONDecoder().decode([String: Entry].self, from: data)) ?? [:]
    }()

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { moment in
            let date = moment.date
            let calendar = Calendar.current
            let key = ReaderCore.shared.dayKey(month: Int32(calendar.component(.month, from: date)),
                                               day: Int32(calendar.component(.day, from: date)))
            let word = Self.content[key]?.word ?? []
            VStack(alignment: .leading, spacing: 14) {
                Text(date.formatted(date: .complete, time: .omitted)).font(.caption).foregroundStyle(.secondary)
                Text(ReaderCore.shared.greeting(hour: Int32(calendar.component(.hour, from: date)))).font(.largeTitle)
                if enabled("Weather") { DailyWeatherBlock(region: region) }
                if enabled("Audio briefing") {
                    Button(action: play) {
                        Label(playing ? "Pause today’s news" : "Listen to today’s news", systemImage: playing ? "pause.circle.fill" : "play.circle.fill").font(.headline)
                    }.tint(.red)
                }
                if enabled("Around you") && !local.isEmpty {
                    Divider()
                    Text("Around you").font(.title2)
                    ForEach(Array(local.prefix(3))) { item in Button(item.title) { open(item) }.buttonStyle(.plain) }
                }
                if enabled("Market snapshot") { DailyMarketBlock() }
                if enabled("Public holiday"), !region.isEmpty, let holiday = DailyHoliday.shared.forYear(year: Int32(calendar.component(.year, from: date)),
                    region: region).first(where: {
                        calendar.date(from: .init(year: calendar.component(.year, from: date), month: Int($0.month), day: Int($0.day)))
                            .map { $0 >= calendar.startOfDay(for: date) } ?? false
                    }) {
                    Divider()
                    Text(holiday.title).font(.headline)
                }
                if let entry = Self.content[key] {
                    if enabled("Today in history") {
                        Divider()
                        Text("Today in history").font(.caption).foregroundStyle(.secondary)
                        Text("\(entry.history.year) — \(entry.history.text)")
                        Link("Wikipedia contributors · CC BY-SA", destination: entry.history.attribution).font(.caption)
                    }
                    if enabled("Word of the day") && word.count == 4 {
                        Divider()
                        Text("Word of the day").font(.caption).foregroundStyle(.secondary)
                        Text(word[0] + " · " + word[1]).font(.title2)
                        Text(word[2])
                        Text(word[3]).italic().foregroundStyle(.secondary)
                    }
                    if enabled("Daily motivation") {
                        Divider()
                        Text(entry.motivation).italic().foregroundStyle(.secondary)
                    }
                }
                Text("⌃  Swipe up to explore your news").font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(22)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28))
            .background(theme == .dark ? Color.indigo.opacity(0.35) : Color.cyan.opacity(0.13),
                        in: RoundedRectangle(cornerRadius: 28))
            .padding(8)
        }
    }
}
