import Foundation

struct GFWClient {
    let base = "https://gateway.api.globalfishingwatch.org/v3"

    func get(_ path: String, _ query: [URLQueryItem]) async throws -> String {
        var comps = URLComponents(string: base + path)!
        comps.queryItems = query
        var req = URLRequest(url: comps.url!)
        req.setValue("Bearer \(Secrets.gfwToken)", forHTTPHeaderField: "Authorization")
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        return "HTTP \(code)\n" + (String(data: data, encoding: .utf8) ?? "")
    }

    func searchVessel(imo: String) async throws -> String {
        try await get("/vessels/search", [
            URLQueryItem(name: "query", value: imo),
            URLQueryItem(name: "datasets[0]", value: "public-global-vessel-identity:latest")
        ])
    }
}
