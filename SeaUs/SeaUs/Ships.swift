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
    /// COL, SOM (Berbera), SDN (Suakin) and DJI added after a full-fleet run showed
    /// ships loading there were otherwise flagged as "held" or never got a voyage.
    /// IDN deliberately excluded: the Camara Nusantara ships run domestic Indonesian
    /// routes, so it would make every stop look like a loading port.
    static let defaultLoadingCountries: Set<String> = [
        "URY", "BRA", "ROU", "ESP", "FRA", "IRL", "PRT", "HRV", "AUS",
        "COL", "SOM", "SDN", "DJI"
    ]
}

extension LivestockShip {
    /// GFW vessel IDs we have already verified by hand (skips a search request).
    static let knownVesselIds: [String: String] = [
        "7311329": "d0143ae6c-c63e-287c-5ded-643fb9d8b476",   // Spiridon II (Togo flag, 2019-now)
    ]

    /// Every ship we track: the 159 carriers from the NGO fleet report (FleetReport2026.swift).
    /// To add a ship not in the report: append LivestockShip(name:imo:) here, using a real IMO.
    static let all: [LivestockShip] = fleetReport2026.map { ship in
        var s = ship
        s.gfwVesselId = knownVesselIds[ship.imo]
        return s
    }

    static let spiridon = all.first { $0.imo == "7311329" }!

    /// The window replayed for the 2025 Spiridon II stranding.
    static let spiridonReplay = (ship: spiridon, from: "2025-08-01", to: "2026-01-20")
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
        let imo: String?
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
        // Search is free text, so it can return other ships; keep only identities
        // that report exactly this IMO.
        let identities = try JSONDecoder().decode(VesselSearchResponse.self, from: data)
            .entries.flatMap(\.selfReportedInfo)
            .filter { $0.imo == imo }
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
