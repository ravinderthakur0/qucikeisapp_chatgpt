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
        guard name == "Cube", rows.count < 12 else { return }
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
        VStack(alignment: .leading, spacing: 8) {
            Text("Financial markets").font(.headline)
            if let current = rates.first {
                let change = rates.dropFirst().first.flatMap {
                    DailyMarket.shared.change(current: current.rate, previous: $0.rate)?.doubleValue
                }
                let trend: Color = (change ?? 0) == 0 ? .secondary : ((change ?? 0) > 0 ? .green : .red)
                HStack {
                    Text("CAD/USD").font(.subheadline.weight(.semibold))
                    Text(current.rate.formatted(.number.precision(.fractionLength(4)))).monospacedDigit()
                    if let change { Text(String(format: "%+.2f%%", change)).foregroundStyle(trend) }
                    if rates.count > 1 { marketTrend(trend).frame(width: 54, height: 22).accessibilityHidden(true) }
                }
                Text("Daily reference rate · " + current.day + " · " + DailyMarket.shared.attribution)
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 14) {
                Link("TSX index", destination: URL(string: "https://money.tmx.com/en/quote/%5ETSX")!)
                Link("S&P 500", destination: URL(string: "https://fred.stlouisfed.org/series/SP500")!)
            }.font(.caption)
        }.task { await refresh() }
    }

    private func marketTrend(_ color: Color) -> some View {
        Canvas { context, size in
            let points = rates.reversed().map(\.rate)
            guard let low = points.min(), let high = points.max(), points.count > 1 else { return }
            var line = Path()
            for (index, point) in points.enumerated() {
                let x = size.width * CGFloat(index) / CGFloat(points.count - 1)
                let relative = high > low ? (point - low) / (high - low) : 0.5
                let coordinate = CGPoint(x: x, y: size.height * CGFloat(0.9 - relative * 0.8))
                if index == 0 { line.move(to: coordinate) } else { line.addLine(to: coordinate) }
            }
            context.stroke(line, with: .color(color.opacity(0.22)), style: StrokeStyle(lineWidth: 4, lineCap: .round))
            context.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
        }
    }

    private func refresh() async {
        let prefs = UserDefaults.standard
        let key = "quickies_market_ecb"
        let previous = prefs.data(forKey: key).flatMap { try? JSONDecoder().decode([MarketReading].self, from: $0) }
        let formatter = ISO8601DateFormatter()
        rates = (previous ?? []).filter { reading in
            guard let date = formatter.date(from: reading.day + "T00:00:00Z") else { return false }
            return Date().timeIntervalSince(date) < 864_000
        }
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
