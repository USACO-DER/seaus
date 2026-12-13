import Foundation

/// One news article found for a ship (title, outlet, link, date).
struct NewsArticle: Codable, Identifiable, Hashable {
    let title: String
    let source: String
    let link: String
    let date: Date?
    var id: String { link }
}

struct NewsResult: Codable {
    let checked: Date
    let articles: [NewsArticle]
}

/// Checks whether flagged ships are getting any news attention, using Google News
/// RSS search: the ship name in quotes plus a livestock word, last 12 months.
///
/// Honest limits: English-language Google News only; not an official API; ship
/// names can be common words, so headlines are shown for a person to judge.
/// "No news found" is a signal, not proof that a ship is ignored.
@Observable final class NewsWatch {
    private(set) var results: [String: NewsResult] = [:]   // by IMO
    private(set) var isChecking = false
    var log: ((String) -> Void)?

    /// Results younger than this are reused instead of asking Google News again.
    static let cacheHours = 24.0

    init() { loadFromDisk() }

    /// Checks ships one at a time, spaced out so we don't hammer the service.
    func check(_ ships: [LivestockShip]) async {
        guard !isChecking else { return }
        isChecking = true
        var fresh = 0
        for ship in ships {
            if let r = results[ship.imo], Date.now.timeIntervalSince(r.checked) < Self.cacheHours * 3600 { continue }
            do {
                let articles = try await Self.search(ship.name)
                results[ship.imo] = NewsResult(checked: .now, articles: articles)
                fresh += 1
                log?(articles.isEmpty
                     ? "News: no English-language coverage found for \(ship.name) in the last 12 months."
                     : "News: \(articles.count) article\(articles.count == 1 ? "" : "s") mention \(ship.name), latest: \"\(articles[0].title)\".")
            } catch {
                log?("News check failed for \(ship.name): \(error.localizedDescription)")
            }
            try? await Task.sleep(for: .seconds(1.5))
        }
        isChecking = false
        if fresh > 0 { save() }
    }

    private static func search(_ name: String) async throws -> [NewsArticle] {
        var comps = URLComponents(string: "https://news.google.com/rss/search")!
        comps.queryItems = [
            URLQueryItem(name: "q", value: "\"\(name)\" (livestock OR cattle OR sheep) (ship OR vessel OR carrier) when:1y"),
            URLQueryItem(name: "hl", value: "en-US"),
            URLQueryItem(name: "gl", value: "US"),
            URLQueryItem(name: "ceid", value: "US:en"),
        ]
        var req = URLRequest(url: comps.url!)
        req.setValue("Mozilla/5.0 (SeaUs research app)", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            throw NSError(domain: "News", code: code, userInfo: [NSLocalizedDescriptionKey: "HTTP \(code)"])
        }
        // Ship names are often ordinary words ("White Pearl" matched a car review), so
        // only keep headlines that are about livestock or shipping.
        return RSSParser.parse(data)
            .filter(isRelevant)
            .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }

    static let relevantWords = ["livestock", "cattle", "sheep", "goat", "animal", "ship", "vessel",
                                "carrier", "port", "stranded", "export", "maritime", "cargo", "crew", "sea"]

    private static func isRelevant(_ article: NewsArticle) -> Bool {
        let words = Set(article.title.lowercased().split { !$0.isLetter }.map(String.init))
        return relevantWords.contains { words.contains($0) || words.contains($0 + "s") }
    }

    // MARK: Persistence

    private static var fileURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appending(path: "SeaUs/news-v2.json")   // v2: relevance filter added
    }

    private func save() {
        guard let url = Self.fileURL else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(results).write(to: url, options: .atomic)
    }

    private func loadFromDisk() {
        guard let url = Self.fileURL, let data = try? Data(contentsOf: url),
              let saved = try? JSONDecoder().decode([String: NewsResult].self, from: data) else { return }
        results = saved
    }
}

/// Minimal RSS reader for Google News: <item><title>, <link>, <pubDate>, <source>.
nonisolated final class RSSParser: NSObject, XMLParserDelegate {
    private var items: [NewsArticle] = []
    private var current: [String: String] = [:]
    private var element = ""
    private var inItem = false

    static func parse(_ data: Data) -> [NewsArticle] {
        let delegate = RSSParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.items
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String] = [:]) {
        element = name
        if name == "item" { inItem = true; current = [:] }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard inItem else { return }
        current[element, default: ""] += string
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        guard name == "item" else { return }
        inItem = false
        let source = current["source"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var title = current["title"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        // Google News titles end with " - Outlet"; drop it since we show the outlet separately.
        if !source.isEmpty, title.hasSuffix(" - \(source)") { title = String(title.dropLast(source.count + 3)) }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        items.append(NewsArticle(title: title, source: source,
                                 link: current["link"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                                 date: current["pubDate"].flatMap { f.date(from: $0.trimmingCharacters(in: .whitespacesAndNewlines)) }))
    }
}
