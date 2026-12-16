import Foundation
import SwiftUI

struct ForecastPlace: Identifiable, Equatable {
    let city: String
    let region: String
    let latitude: Double
    let longitude: Double
    var id: String { "\(region):\(city)" }
}

enum IosDailyWeather {
    static let provinces = ["AB": "Alberta", "BC": "British Columbia", "MB": "Manitoba", "NB": "New Brunswick",
        "NL": "Newfoundland and Labrador", "NS": "Nova Scotia", "NT": "Northwest Territories", "NU": "Nunavut",
        "ON": "Ontario", "PE": "Prince Edward Island", "QC": "Quebec", "SK": "Saskatchewan", "YT": "Yukon"]

    private static let places: [ForecastPlace] = {
        guard let data = BundledResources.read("weather-cities"),
              let rows = (try? JSONSerialization.jsonObject(with: data)) as? [[Any]] else { return [] }
        return rows.compactMap { row in
            guard row.count == 4, let city = row[0] as? String, let province = row[1] as? String,
                let lat = row[2] as? Double, let lon = row[3] as? Double else { return nil }
            return ForecastPlace(city: city, region: province, latitude: lat, longitude: lon)
        }
    }()

    struct Hour: Codable, Identifiable {
        let time: Date
        let temperature: Double
        let precipitation: Int?
        var id: Date { time }
    }

    struct Alert: Codable, Identifiable {
        let title: String
        let expiry: Date
        let url: URL
        var id: URL { url }
    }

    struct Reading: Codable {
        let feelsLike: Double?
        let high: Double?
        let low: Double?
        let hours: [Hour]?
        let alerts: [Alert]?
        let time: Date
        let temperature: Double?
        let condition: String?
        let sunrise: Date?
        let sunset: Date?
    }

    static func choices(region: String) -> [ForecastPlace] { places.filter { $0.region == region } }

    static func forecast(_ place: ForecastPlace) async -> Reading? {
        let key = "quickies_weather_" + place.id
        let disk = UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(Reading.self, from: $0) }
        let attempted = UserDefaults.standard.double(forKey: key + "_attempt")
        let now = Date()
        let retained = disk.flatMap { now.timeIntervalSince($0.time) < 172800 ? $0 : nil }
        if now.timeIntervalSince1970 - attempted < 1800 { return retained }
        UserDefaults.standard.set(now.timeIntervalSince1970, forKey: key + "_attempt")
        let bbox = [place.longitude - 0.022, place.latitude - 0.022, place.longitude + 0.022, place.latitude + 0.022]
            .map { String($0) }.joined(separator: ",")
        var parts = URLComponents(string: "https://api.weather.gc.ca/collections/citypageweather-realtime/items")
        parts?.queryItems = [.init(name: "bbox", value: bbox), .init(name: "limit", value: "12")]
        guard let url = parts?.url, let (data, response) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 10)),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let features = root["features"] as? [[String: Any]],
              let matching = features.compactMap({ $0["properties"] as? [String: Any] }).first(where: {
                  ($0["name"] as? [String: String])?["en"]?.caseInsensitiveCompare(place.city) == .orderedSame
              }), let current = matching["currentConditions"] as? [String: Any] else { return retained }
        let parser = ISO8601DateFormatter()
        guard let time = (current["timestamp"] as? [String: String])?["en"].flatMap({ parser.date(from: $0) }),
            now.timeIntervalSince(time) < 172800 else { return retained }
        func value(_ row: [String: Any]?, _ key: String) -> Double? {
            let field = row?[key] as? [String: Any]
            return (field?["value"] as? [String: Double])?["en"]
        }
        let temperature = value(current, "temperature")
        let forecastGroup = matching["forecastGroup"] as? [String: Any]
        let forecast = forecastGroup?["forecasts"] as? [[String: Any]] ?? []
        let forecasts = forecast.filter { row in
            let period = row["period"] as? [String: Any]
            let day = (period?["textForecastName"] as? [String: String])?["en"]
            return day == "Today" || day == "Tonight"
        }
        let extremes = forecasts.flatMap { row in
            (row["temperatures"] as? [String: Any])?["temperature"] as? [[String: Any]] ?? []
        }
        func extreme(_ type: String) -> Double? {
            let day = (forecastGroup?["timestamp"] as? [String: String])?["en"].flatMap { parser.date(from: $0) }
            guard let day, Calendar.current.isDate(day, inSameDayAs: now),
                  let item = extremes.first(where: { ($0["class"] as? [String: String])?["en"] == type }) else { return nil }
            return (item["value"] as? [String: Double])?["en"]
        }
        let hourly = (matching["hourlyForecastGroup"] as? [String: Any])?["hourlyForecasts"] as? [[String: Any]] ?? []
        let hours = hourly.compactMap { row -> Hour? in
            guard let timestamp = row["timestamp"] as? String, let hour = parser.date(from: timestamp),
                  hour >= now, let temperature = value(row, "temperature") else { return nil }
            let precipitation = value(row, "lop").flatMap { (0...100).contains($0) ? Int($0) : nil }
            return Hour(time: hour, temperature: temperature, precipitation: precipitation)
        }
        let warnings = matching["warnings"] as? [[String: Any]] ?? []
        var seen = Set<URL>()
        let alerts = warnings.compactMap { row -> Alert? in
            guard let title = (row["description"] as? [String: String])?["en"],
                  let link = (row["url"] as? [String: String])?["en"], let url = URL(string: link),
                  url.scheme == "https", url.host == "weather.gc.ca", seen.insert(url).inserted,
                  let expiryString = (row["expiryTime"] as? [String: String])?["en"],
                  let expiry = parser.date(from: expiryString), expiry > now else { return nil }
            return Alert(title: title, expiry: expiry, url: url)
        }
        let riseSet = matching["riseSet"] as? [String: Any]
        let reading = Reading(feelsLike: value(current, "humidex") ?? value(current, "windChill"),
            high: extreme("high"), low: extreme("low"), hours: hours, alerts: alerts,
            time: time, temperature: temperature, condition: (current["condition"] as? [String: String])?["en"],
            sunrise: (riseSet?["sunrise"] as? [String: String])?["en"].flatMap { parser.date(from: $0) },
            sunset: (riseSet?["sunset"] as? [String: String])?["en"].flatMap { parser.date(from: $0) })
        if let bytes = try? JSONEncoder().encode(reading) { UserDefaults.standard.set(bytes, forKey: key) }
        return reading
    }
}

struct DailyWeatherBlock: View {
    let region: String
    @State private var place: ForecastPlace?
    @State private var weather: IosDailyWeather.Reading?
    @State private var selecting = false
    @State private var filter = ""
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reducedMotion

    private func degrees(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0))) + "°" }

    var body: some View {
        if !region.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                if let place {
                    Text(place.city + ", " + (IosDailyWeather.provinces[place.region] ?? place.region)).foregroundStyle(.secondary)
                    if let weather, let temperature = weather.temperature {
                        HStack {
                            Text(degrees(temperature) + "C").font(.system(size: 53, weight: .bold))
                            Spacer()
                            if let symbol = Self.weatherSymbol(weather.condition) {
                                let animate = !reducedMotion && scenePhase == .active
                                TimelineView(.animation(minimumInterval: 1.0 / 16, paused: !animate)) { time in
                                    let offset = animate ? sin(time.date.timeIntervalSinceReferenceDate * 2) * 3 : 0
                                    Image(systemName: symbol).symbolRenderingMode(.multicolor)
                                        .font(.system(size: 49)).offset(y: offset).accessibilityHidden(true)
                                }.frame(width: 76, height: 63)
                            }
                        }
                        if let condition = weather.condition { Text(condition).font(.headline) }
                        if let feels = weather.feelsLike { Text("Feels like " + degrees(feels) + "C").font(.subheadline) }
                        HStack {
                            if let high = weather.high { Text("↑ " + degrees(high)) }
                            if let low = weather.low { Text("↓ " + degrees(low)) }
                        }.foregroundStyle(.secondary)
                        let hours = (weather.hours ?? []).filter { $0.time > Date() }.prefix(4)
                        if !hours.isEmpty {
                            ScrollView(.horizontal) {
                                HStack(spacing: 14) {
                                    ForEach(hours) { hour in
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(hour.time.formatted(date: .omitted, time: .shortened)).foregroundStyle(.secondary)
                                            Text(degrees(hour.temperature)).fontWeight(.semibold)
                                            if let chance = hour.precipitation { Text("\(chance)% precip.").foregroundStyle(.blue) }
                                        }.font(.caption)
                                    }
                                }
                            }.scrollIndicators(.hidden).padding(.vertical, 5)
                        }
                        HStack {
                            if let sunrise = weather.sunrise { Label(sunrise.formatted(date: .omitted, time: .shortened), systemImage: "sunrise") }
                            if let sunset = weather.sunset { Label(sunset.formatted(date: .omitted, time: .shortened), systemImage: "sunset") }
                        }.font(.caption)
                        ForEach((weather.alerts ?? []).filter { $0.expiry > Date() }) { alert in
                            Link(destination: alert.url) {
                                Label(alert.title, systemImage: "exclamationmark.triangle.fill")
                                    .font(.caption.weight(.semibold)).padding(.vertical, 6).padding(.horizontal, 10)
                                    .background(.orange.opacity(0.12), in: Capsule())
                            }
                        }
                        let update = weather.time.formatted(date: .omitted, time: .shortened)
                        Text((Date().timeIntervalSince(weather.time) > 10800 ? "Cached · " : "Updated · ") + update)
                            .font(.caption).foregroundStyle(.secondary)
                        Link("Environment and Climate Change Canada",
                             destination: URL(string: "https://eccc-msc.github.io/open-data/licence/readme_en/")!).font(.caption)
                    } else { Text("Weather unavailable").foregroundStyle(.secondary) }
                }
                Button(place == nil ? "Choose a weather city" : "Change weather city") { selecting = true }
            }
            .task(id: region) { place = IosDailyWeather.choices(region: region).first { $0.id == UserDefaults.standard.string(forKey: "quickies_weather_city_" + region) } }
            .task(id: place?.id) {
                weather = nil
                if let place {
                    let reading = await IosDailyWeather.forecast(place)
                    if !Task.isCancelled { weather = reading }
                }
            }
            .sheet(isPresented: $selecting) {
                NavigationStack {
                    List(IosDailyWeather.choices(region: region).filter { filter.isEmpty || $0.city.localizedCaseInsensitiveContains(filter) }) { candidate in
                        Button(candidate.city) {
                            UserDefaults.standard.set(candidate.id, forKey: "quickies_weather_city_" + region)
                            place = candidate; selecting = false
                        }
                    }.searchable(text: $filter).navigationTitle("Weather city")
                     .toolbar { Button("Done") { selecting = false } }
                }
            }
        }
    }
    private static func weatherSymbol(_ condition: String?) -> String? {
        guard let value = condition?.lowercased() else { return nil }
        if value.contains("thunder") { return "cloud.bolt.rain.fill" }
        if value.contains("snow") || value.contains("flurr") { return "cloud.snow.fill" }
        if value.contains("rain") || value.contains("drizzle") || value.contains("shower") { return "cloud.rain.fill" }
        if value.contains("fog") || value.contains("mist") { return "cloud.fog.fill" }
        if value.contains("partly") || value.contains("mix of sun") { return "cloud.sun.fill" }
        if value.contains("cloud") || value.contains("overcast") { return "cloud.fill" }
        if value.contains("sunny") { return "sun.max.fill" }
        if value.contains("clear") { return "sparkles" }
        return nil
    }
}
