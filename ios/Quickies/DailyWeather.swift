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

    struct Reading: Codable {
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
        let temperature = ((current["temperature"] as? [String: Any])?["value"] as? [String: Double])?["en"]
        let riseSet = matching["riseSet"] as? [String: Any]
        let reading = Reading(time: time, temperature: temperature, condition: (current["condition"] as? [String: String])?["en"],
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

    var body: some View {
        if !region.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                if let place {
                    Text(place.city + ", " + (IosDailyWeather.provinces[place.region] ?? place.region)).foregroundStyle(.secondary)
                    if let weather, let temperature = weather.temperature {
                        Text(temperature.formatted(.number.precision(.fractionLength(0))) + "°C").font(.system(size: 56, weight: .light))
                        if let condition = weather.condition { Text(condition) }
                        HStack {
                            if let sunrise = weather.sunrise { Label(sunrise.formatted(date: .omitted, time: .shortened), systemImage: "sunrise") }
                            if let sunset = weather.sunset { Label(sunset.formatted(date: .omitted, time: .shortened), systemImage: "sunset") }
                        }.font(.caption)
                        if Date().timeIntervalSince(weather.time) > 10800 { Text("Stale weather").font(.caption) }
                        Link("Environment and Climate Change Canada",
                             destination: URL(string: "https://eccc-msc.github.io/open-data/licence/readme_en/")!).font(.caption)
                    } else { Text("Weather unavailable").foregroundStyle(.secondary) }
                }
                Button(place == nil ? "Choose a weather city" : "Change weather city") { selecting = true }
            }
            .task(id: region) { place = IosDailyWeather.choices(region: region).first { $0.id == UserDefaults.standard.string(forKey: "quickies_weather_city_" + region) } }
            .task(id: place?.id) { weather = nil; if let place { weather = await IosDailyWeather.forecast(place) } }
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
}
