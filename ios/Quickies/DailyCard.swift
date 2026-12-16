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
    let duration: Int?
    let play: () -> Void
    let continueToNews: (() -> Void)?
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
                Text(ReaderCore.shared.greeting(hour: Int32(calendar.component(.hour, from: date)))).font(.system(.largeTitle, design: .serif).bold())
                if enabled("Weather") {
                    DailyWeatherBlock(region: region).dailyGlass(accent: .cyan)
                }
                if enabled("Audio briefing") {
                    Button(action: play) {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 7) {
                                Text("Listen to today’s news").font(.headline)
                                Text(duration.map { String(format: "Your daily audio briefing · %d:%02d", $0 / 60, $0 % 60) }
                                     ?? "Your daily audio briefing").font(.caption).foregroundStyle(.secondary)
                                DailyAudioWaveform(playing: playing)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: playing ? "pause.fill" : "play.fill")
                                .foregroundStyle(.white).frame(width: 44, height: 44)
                                .background(Color.red.gradient, in: Circle())
                                .accessibilityHidden(true)
                        }
                    }.buttonStyle(.plain).dailyGlass(accent: .red)
                        .accessibilityLabel(playing ? "Pause briefing" : "Play briefing")
                }
                if enabled("Around you") && !local.isEmpty {
                    Text("Around you").font(.title2.bold())
                    ForEach(Array(local.prefix(3))) { item in
                        Button {
                            open(item)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.title).font(.subheadline.weight(.semibold))
                                    if !item.publisher.isEmpty {
                                        Text(item.publisher).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                            }
                        }.buttonStyle(.plain).dailyGlass(accent: .gray)
                    }
                }
                if enabled("Market snapshot") { DailyMarketBlock().dailyGlass(accent: .green) }
                if enabled("Public holiday"), !region.isEmpty {
                    let holidays = upcomingHolidays(date, calendar: calendar)
                    if !holidays.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Upcoming holidays").font(.headline)
                            ForEach(holidays, id: \.date) { holiday in
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(holiday.title).font(.subheadline.weight(.semibold))
                                        Text(holiday.date.formatted(date: .abbreviated, time: .omitted))
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(holiday.days == 0 ? "Today" : "\(holiday.days) days").font(.subheadline)
                                }
                            }
                        }.dailyGlass(accent: .blue)
                    }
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
                if let continueToNews {
                    Button(action: continueToNews) {
                        VStack(spacing: 3) {
                            Image(systemName: "chevron.up").accessibilityHidden(true)
                            Text("Swipe up or tap for news").font(.caption)
                        }.frame(maxWidth: .infinity, minHeight: 44)
                    }.buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(22)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 28))
            .background(theme == .dark ? Color.indigo.opacity(0.35) : Color.cyan.opacity(0.13),
                        in: RoundedRectangle(cornerRadius: 28))
            .padding(8)
        }
    }
    private struct UpcomingHoliday {
        let date: Date
        let title: String
        let days: Int
    }

    private func upcomingHolidays(_ date: Date, calendar: Calendar) -> [UpcomingHoliday] {
        let year = calendar.component(.year, from: date)
        let start = calendar.startOfDay(for: date)
        let dates = [year, year + 1].flatMap { year in
            DailyHoliday.shared.forYear(year: Int32(year), region: region).compactMap { holiday -> UpcomingHoliday? in
                guard let day = calendar.date(from: .init(year: year, month: Int(holiday.month), day: Int(holiday.day))),
                      day >= start, let days = calendar.dateComponents([.day], from: start, to: day).day else { return nil }
                return UpcomingHoliday(date: day, title: holiday.title, days: days)
            }
        }
        return Array(dates.prefix(2))
    }
}

private extension View {
    func dailyGlass(accent: Color) -> some View {
        let shape = RoundedRectangle(cornerRadius: 21)
        return padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(.ultraThinMaterial, in: shape)
            .background(accent.opacity(0.14), in: shape)
            .overlay(shape.strokeBorder(
                LinearGradient(colors: [.white.opacity(0.32), accent.opacity(0.18), .white.opacity(0.1)],
                               startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
    }
}

private struct DailyAudioWaveform: View {
    let playing: Bool
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        let animate = playing && !reducedMotion && scenePhase == .active
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: !animate)) { moment in
            Canvas { context, size in
                let phase = animate ? moment.date.timeIntervalSinceReferenceDate * 4 : 0
                let count = 29
                let step = size.width / CGFloat(count)
                for index in 0..<count {
                    let envelope = 0.18 + 0.72 * abs(sin(Double(index) * 0.42))
                    let modulation = animate ? 0.7 + 0.3 * sin(phase + Double(index) * 0.55) : 1
                    let height = max(2, size.height * CGFloat(envelope * modulation))
                    let width = min(3, step * 0.52)
                    let bar = CGRect(x: step * CGFloat(index), y: (size.height - height) / 2,
                                     width: width, height: height)
                    context.fill(Path(roundedRect: bar, cornerRadius: width / 2), with: .color(.red.opacity(envelope)))
                }
            }.frame(height: 23).accessibilityHidden(true)
        }
    }
}
