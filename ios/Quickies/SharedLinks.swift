import CryptoKit
import Foundation
import QuickiesCore

enum SharedLinks {
    static func canonical(_ url: URL) -> String? {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = parts.host?.lowercased(), parts.user == nil, parts.password == nil,
              parts.port == nil, host.contains("."),
              ![".local", ".internal", ".localhost"].contains(where: { host.hasSuffix($0) })
        else { return nil }
        let restricted = ["token","access_token","auth","authorization","signature","key","api_key","api-key","password","session","sessionid"]
        guard !((parts.queryItems ?? []).contains { item in
            let key = item.name.lowercased()
            return restricted.contains(key) || key.hasPrefix("x-amz-") || key.hasPrefix("x-goog-")
        }) else { return nil }
        parts.scheme = scheme
        parts.host = host
        parts.fragment = nil
        if parts.percentEncodedPath.isEmpty { parts.percentEncodedPath = "/" }
        let known = ["fbclid","gclid","dclid","msclkid","mc_cid","mc_eid","igshid","srsltid","vero_id","_hsenc","_hsmi","twclid","gbraid","wbraid"]
        let query = parts.percentEncodedQuery?.split(separator: "&").filter { field in
            let key = field.split(separator: "=").first.map(String.init) ?? ""
            let decoded = (key.removingPercentEncoding ?? key).lowercased()
            return !decoded.hasPrefix("utm_") && !known.contains(decoded)
        }.joined(separator: "&")
        parts.percentEncodedQuery = query?.isEmpty == false ? query : nil
        guard let result = parts.string, result.count <= 1600 else { return nil }
        return result
    }

    static func identity(_ canonical: String) -> String {
        Data(SHA256.hash(data: Data(canonical.utf8))).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func share(_ story: NewsStory) -> String {
        guard let origin = canonical(story.url) else { return "\(story.title)\n\(story.publisher)" }
        var link = URLComponents()
        link.scheme = "https"
        link.host = ArticleLink.shared.host
        link.path = ArticleLink.shared.path(id: identity(origin))
        link.queryItems = [.init(name: "url", value: origin), .init(name: "title", value: String(story.title.prefix(180))),
                           .init(name: "publisher", value: String(story.publisher.prefix(95)))]
        return "\(story.title)\n\(story.publisher)\n\(link.string ?? origin)\nOriginal: \(origin)"
    }

    static func open(_ url: URL) -> NewsStory? {
        guard url.scheme == "https", url.host == ArticleLink.shared.host, url.port == nil, url.user == nil,
              url.absoluteString.count <= 6000, url.path.hasPrefix(ArticleLink.shared.pathPrefix),
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let raw = items.first(where: { $0.name == "url" })?.value, let original = URL(string: raw),
              let origin = canonical(original), let publisherURL = URL(string: origin) else { return nil }
        let id = String(url.path.dropFirst(Int(ArticleLink.shared.pathPrefix.count)))
        guard ArticleLink.shared.acceptsIdentity(value: id), identity(origin) == id else { return nil }
        let title = items.first(where: { $0.name == "title" })?.value ?? (publisherURL.host ?? "Shared article")
        let publisher = items.first(where: { $0.name == "publisher" })?.value ?? (publisherURL.host ?? "")
        return NewsStory(id: id, title: String(title.prefix(180)), publisher: String(publisher.prefix(95)),
                         summary: "", url: publisherURL, image: nil, category: "My Feed", region: "", published: nil)
    }
}
