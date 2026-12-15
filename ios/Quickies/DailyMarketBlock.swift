import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif
import QuickiesCore
import SwiftUI

private struct MarketReading: Codable {
    let day: String
    let rate: Double
}

private final class EcbDecoder: NSObject, XMLParserDelegate {
    private var date: String?
    private var cad = 0.0
    private var usd = 0.0
    private(set) var rows: [MarketReading] = []

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String : String]) {
        guard name == "Cube", rows.count < 2 else { return }
        if let date = attributes["time"] { self.date = date; cad = 0; usd = 0 }
        else if let code = attributes["currency"], let rate = attributes["rate"].flatMap(Double.init) {
            if code == "CAD" { cad = rate }
            if code == "USD" { usd = rate }
            if let date, cad > 0, usd > 0, let cross = DailyMarket.shared.crossRate(usdPerEuro: usd, cadPerEuro: cad) {
                rows.append(MarketReading(day: date, rate: cross.doubleValue))
                self.date = nil
            }
        }
    }
}

struct DailyMarketBlock: View {
    @State private var rates: [MarketReading] = []

    var body: some View {
        Group {
            if let current = rates.first {
                Divider()
                HStack {
                    Text("CAD/USD").font(.headline)
                    Text(current.rate.formatted(.number.precision(.fractionLength(4))))
                    if rates.count > 1, let movement = DailyMarket.shared.change(current: current.rate, previous: rates[1].rate) {
                        let change = movement.doubleValue
                        Text(String(format: "%+.2f%%", change)).foregroundStyle(change >= 0 ? Color.green : Color.red)
                    }
                }
                Text(current.day + " · " + DailyMarket.shared.attribution).font(.caption).foregroundStyle(.secondary)
            }
        }.task { await refresh() }
    }

    private func refresh() async {
        let prefs = UserDefaults.standard
        let key = "quickies_market_ecb"
        let previous = prefs.data(forKey: key).flatMap { try? JSONDecoder().decode([MarketReading].self, from: $0) }
        rates = previous ?? []
        guard Date().timeIntervalSince1970 - prefs.double(forKey: key + "_attempt") > 28800,
              let url = URL(string: DailyMarket.shared.referenceUrl) else { return }
        prefs.set(Date().timeIntervalSince1970, forKey: key + "_attempt")
        guard let (data, response) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 10)),
              (response as? HTTPURLResponse)?.statusCode == 200, data.count < 180_000 else { return }
        let decoder = EcbDecoder()
        let parser = XMLParser(data: data)
        parser.externalEntityResolvingPolicy = .never
        parser.delegate = decoder
        if parser.parse(), !decoder.rows.isEmpty {
            rates = decoder.rows
            if let value = try? JSONEncoder().encode(rates) { prefs.set(value, forKey: key) }
        }
    }
}
