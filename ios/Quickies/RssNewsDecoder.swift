import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

final class RssNewsDecoder: NSObject, XMLParserDelegate {
    private let source: FeedSource
    private let dateFormatter: DateFormatter = {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        return parser
    }()
    private var fields: [String: String] = [:]
    private var depth = 0
    private var itemDepth: Int?
    private var field = ""
    private var content = ""
    private var image: URL?
    private(set) var stories: [NewsStory] = []

    init(_ source: FeedSource) { self.source = source }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String : String]) {
        depth += 1
        if (name == "item" || name == "entry"), itemDepth == nil {
            itemDepth = depth; fields = [:]; image = nil
        } else if let itemDepth, depth == itemDepth + 1 {
            field = name
            content = ""
            if name == "link", (attributes["rel"] ?? "alternate") == "alternate" {
                fields["link"] = attributes["href"]
            }
        }
        if itemDepth != nil && image == nil &&
            (name == "media:thumbnail" || (["media:content","enclosure"].contains(name) &&
                (attributes["type"]?.hasPrefix("image/") == true || attributes["medium"] == "image"))) {
            image = attributes["url"].flatMap(URL.init(string:))
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { if !field.isEmpty { content += string } }
    func parser(_ parser: XMLParser, foundCDATA data: Data) {
        if !field.isEmpty { content += String(decoding: data, as: UTF8.self) }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        defer { depth -= 1 }
        guard let itemDepth else { return }
        if depth == itemDepth + 1 {
            let value = content.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { fields[field] = value }
            field = ""; content = ""
        } else if depth == itemDepth {
            self.itemDepth = nil
            guard stories.count < 70, let link = fields["link"], let url = URL(string: link),
                  let canon = SharedLinks.canonical(url), let title = fields["title"], let photo = image,
                  photo.scheme == "https", photo.host?.contains(".") == true,
                  photo.path.range(of: "placeholder|no.image|spacer", options: [.regularExpression, .caseInsensitive]) == nil else { return }
            let rawSummary = fields["description"] ?? fields["summary"] ?? ""
            let summary = rawSummary.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            let date = (fields["pubDate"] ?? fields["updated"]).flatMap {
                dateFormatter.date(from: $0) ?? ISO8601DateFormatter().date(from: $0)
            }
            stories.append(NewsStory(id: SharedLinks.identity(canon), title: title, publisher: source.name,
                summary: String(summary.prefix(500)), url: url, image: photo, category: source.category,
                region: source.region, published: date))
        }
    }
}
