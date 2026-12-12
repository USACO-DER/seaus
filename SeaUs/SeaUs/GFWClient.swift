import Foundation

struct GFWClient {
    let base = "https://gateway.api.globalfishingwatch.org/v3"

    func getData(_ path: String, _ query: [URLQueryItem]) async throws -> Data {
        var comps = URLComponents(string: base + path)!
        comps.queryItems = query
        var req = URLRequest(url: comps.url!)
        req.setValue("Bearer \(Secrets.gfwToken)", forHTTPHeaderField: "Authorization")
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw NSError(domain: "GFW", code: code,
                          userInfo: [NSLocalizedDescriptionKey: "HTTP \(code): \(body.prefix(300))"])
        }
        return data
    }

    func portVisits(vesselId: String, from start: String, to end: String) async throws -> [PortVisitEvent] {
        let data = try await getData("/events", [
            URLQueryItem(name: "vessels[0]", value: vesselId),
            URLQueryItem(name: "datasets[0]", value: "public-global-port-visits-events:latest"),
            URLQueryItem(name: "start-date", value: start),
            URLQueryItem(name: "end-date", value: end),
            URLQueryItem(name: "limit", value: "50"),
            URLQueryItem(name: "offset", value: "0")
        ])
        return try JSONDecoder().decode(EventsResponse.self, from: data).entries
    }
}
