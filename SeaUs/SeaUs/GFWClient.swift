import Foundation

struct GFWClient {
    let base = "https://gateway.api.globalfishingwatch.org/v3"

    func getData(_ path: String, _ query: [URLQueryItem]) async throws -> Data {
        var comps = URLComponents(string: base + path)!
        comps.queryItems = query
        var req = URLRequest(url: comps.url!)
        req.setValue("Bearer \(Secrets.gfwToken)", forHTTPHeaderField: "Authorization")
        var (data, resp) = try await URLSession.shared.data(for: req)
        var code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        // Retry once on errors that have proven transient when loading the whole
        // fleet (a 422 for Darla succeeded on retry), rate limits and server errors.
        if code == 422 || code == 429 || code >= 500 {
            try await Task.sleep(for: .seconds(2))
            (data, resp) = try await URLSession.shared.data(for: req)
            code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        }
        guard code == 200 else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw NSError(domain: "GFW", code: code,
                          userInfo: [NSLocalizedDescriptionKey: "HTTP \(code): \(body.prefix(300))"])
        }
        return data
    }

    static let portVisitsDataset = "public-global-port-visits-events:latest"

    func eventsQuery(dataset: String, vesselId: String, from start: String, to end: String, offset: Int) -> [URLQueryItem] {
        [
            URLQueryItem(name: "vessels[0]", value: vesselId),
            URLQueryItem(name: "datasets[0]", value: dataset),
            URLQueryItem(name: "start-date", value: start),
            URLQueryItem(name: "end-date", value: end),
            URLQueryItem(name: "limit", value: "50"),
            URLQueryItem(name: "offset", value: String(offset))
        ]
    }

    /// Fetches every port visit in the window, following `nextOffset` until it is null.
    func portVisits(vesselId: String, from start: String, to end: String) async throws -> [PortVisitEvent] {
        var all: [PortVisitEvent] = []
        var offset: Int? = 0
        while let current = offset {
            let data = try await getData("/events", eventsQuery(dataset: Self.portVisitsDataset,
                                                                vesselId: vesselId, from: start, to: end, offset: current))
            let page = try JSONDecoder().decode(EventsResponse.self, from: data)
            all += page.entries
            // Guard against a server that echoes the same offset back forever.
            offset = (page.nextOffset ?? 0) > current ? page.nextOffset : nil
        }
        return all
    }
}
