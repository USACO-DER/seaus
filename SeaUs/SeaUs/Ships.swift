import Foundation

/// A livestock carrier we track. `gfwVesselId` can be left nil: it is then
/// resolved from the IMO number via GFW vessel search (see `VesselResolver`).
struct LivestockShip: Identifiable, Hashable {
    let name: String
    let imo: String
    var gfwVesselId: String?
    /// ISO3 country codes of ports where this ship loads animals. The voyage
    /// clock starts when the ship last left any of these countries.
    var loadingCountries: Set<String> = LivestockShip.defaultLoadingCountries

    var id: String { imo }

    /// Common live-export countries. A guess: tune per ship when you know its trade.
    static let defaultLoadingCountries: Set<String> = [
        "URY", "BRA", "ROU", "ESP", "FRA", "IRL", "PRT", "HRV", "AUS"
    ]
}

extension LivestockShip {
    static let all: [LivestockShip] = [
        LivestockShip(name: "SPIRIDON II", imo: "7311329",
                      gfwVesselId: "d0143ae6c-c63e-287c-5ded-643fb9d8b476"),

        // PLACEHOLDER: add ships from the Global Livestock Fleet Report 2026.
        // Use only IMO numbers copied from the report. Leave gfwVesselId nil and
        // the app looks it up by IMO. Example shape (not a real entry):
        // LivestockShip(name: "<SHIP NAME FROM REPORT>", imo: "<IMO FROM REPORT>"),
        // LivestockShip(name: "<SHIP NAME>", imo: "<IMO>", loadingCountries: ["AUS"]),
    ]

    /// The window replayed for the 2025 Spiridon II stranding.
    static let spiridonReplay = (ship: all[0], from: "2025-08-01", to: "2026-01-20")
}

// MARK: - Vessel search (IMO -> GFW vessel ID)

// nonisolated so the VesselResolver actor can decode it off the main actor.
nonisolated struct VesselSearchResponse: Decodable {
    let entries: [Entry]

    struct Entry: Decodable {
        let selfReportedInfo: [Identity]
    }

    struct Identity: Decodable {
        let id: String
        let ssvid: String?
        let shipname: String?
        let flag: String?
        let transmissionDateFrom: String?
        let transmissionDateTo: String?
    }
}

/// Resolves IMO numbers to the ship's *current* GFW identity (the one with the
/// latest transmissionDateTo). Results are cached in memory for the app session.
actor VesselResolver {
    static let shared = VesselResolver()
    private var cache: [String: VesselSearchResponse.Identity] = [:]

    func currentIdentity(imo: String) async throws -> VesselSearchResponse.Identity? {
        if let hit = cache[imo] { return hit }
        let data = try await GFWClient().getData("/vessels/search", [
            URLQueryItem(name: "query", value: imo),
            URLQueryItem(name: "datasets[0]", value: "public-global-vessel-identity:latest")
        ])
        let identities = try JSONDecoder().decode(VesselSearchResponse.self, from: data)
            .entries.flatMap(\.selfReportedInfo)
        // ISO8601 strings in the same format sort chronologically.
        let current = identities.max { ($0.transmissionDateTo ?? "") < ($1.transmissionDateTo ?? "") }
        if let current { cache[imo] = current }
        return current
    }

    /// The GFW vessel ID to query events with: the hard-coded one if present,
    /// otherwise the current identity from vessel search.
    func vesselId(for ship: LivestockShip) async throws -> String? {
        if let id = ship.gfwVesselId { return id }
        return try await currentIdentity(imo: ship.imo)?.id
    }
}
