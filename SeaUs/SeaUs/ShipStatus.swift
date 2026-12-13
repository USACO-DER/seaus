import Foundation

// TODO: Live positions via Open Waters (wss://ais.openwaters.io/v0/stream,
// aisstream-compatible, max 50 MMSIs per subscription) to close GFW's ~3-day
// lag. Token would be Secrets.openWatersToken. Coastal receivers only.
// TODO: Heat-stress risk from weather along the route (e.g. Red Sea / Gulf in summer).

struct ShipAlert: Identifiable, Hashable {
    enum Kind { case held, longVoyage, note }
    let kind: Kind
    let message: String
    var id: String { message }
    /// Notes (e.g. data freshness) are shown but don't turn the badge red.
    var isWarning: Bool { kind != .note }
}

/// What we can say about a ship "now" from GFW port visits alone.
/// Wording is deliberate: we measure days since the ship left a loading
/// country, NOT days animals have been on board (discharge isn't in the data).
struct ShipStatus {
    enum State {
        case inPort(port: String, country: String, since: Date)
        case noVisitSince(port: String, country: String, left: Date)
        case noData
    }

    /// GFW events lag live AIS by roughly this much.
    static let dataLagDays = 3.0
    /// Days since leaving a loading country after which we raise "long voyage". A guess.
    static let longVoyageDays = 21.0
    /// How far back "status now" looks.
    static let lookbackDays = 150.0

    let ship: LivestockShip
    let flag: String?
    let asOf: Date
    let voyage: Voyage?
    let lastEvent: PortVisitEvent?
    let state: State
    let alerts: [ShipAlert]

    var daysSinceLoadingDeparture: Double? {
        voyage.map { asOf.timeIntervalSince($0.departure) / 86400 }
    }
    var hasWarning: Bool { alerts.contains(where: \.isWarning) }

    static func compute(ship: LivestockShip, events: [PortVisitEvent], asOf: Date = .now) -> ShipStatus {
        let sorted = events.filter { $0.startDate <= asOf }.sorted { $0.startDate < $1.startDate }
        let last = sorted.last
        let voyage = Voyage.build(shipName: ship.name, events: sorted, loadingCountries: ship.loadingCountries)

        // If the latest visit ends within the data lag of "now", the ship is
        // probably still there (GFW can't yet see it leave).
        let dataHorizon = asOf.addingTimeInterval(-dataLagDays * 86400)
        let state: State
        if let last {
            if last.endDate >= dataHorizon {
                state = .inPort(port: last.placeName, country: last.country, since: last.startDate)
            } else {
                state = .noVisitSince(port: last.placeName, country: last.country, left: last.endDate)
            }
        } else {
            state = .noData
        }

        var alerts: [ShipAlert] = []
        if let voyage {
            for stop in voyage.stops where stop.heldTooLong {
                alerts.append(ShipAlert(kind: .held, message:
                    "Held \(fmt(stop.stayDays)) days at \(stop.port) (\(stop.country)), arrived \(dateText(stop.arrival))"))
            }
            let days = asOf.timeIntervalSince(voyage.departure) / 86400
            if days >= longVoyageDays {
                alerts.append(ShipAlert(kind: .longVoyage, message:
                    "\(Int(days)) days since leaving \(voyage.loadingPort) (\(voyage.loadingCountry))"))
            }
        } else {
            alerts.append(ShipAlert(kind: .note, message:
                "No departure from a loading country (\(ship.loadingCountries.sorted().joined(separator: ", "))) in the data window"))
        }
        if let last {
            alerts.append(ShipAlert(kind: .note, message:
                "Latest port visit in GFW data ends \(dateText(last.endDate)); GFW is ~3 days behind live"))
        } else {
            alerts.append(ShipAlert(kind: .note, message: "No port visits in GFW data for this window"))
        }

        return ShipStatus(ship: ship, flag: last?.vessel?.flag, asOf: asOf, voyage: voyage,
                          lastEvent: last, state: state, alerts: alerts)
    }

    /// Resolves the vessel ID, fetches the last ~150 days (or an explicit window) and computes status.
    static func load(ship: LivestockShip, from: Date? = nil, to: Date? = nil) async throws -> ShipStatus {
        guard let vesselId = try await VesselResolver.shared.vesselId(for: ship) else {
            throw NSError(domain: "SeaUs", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "No GFW vessel found for IMO \(ship.imo)"])
        }
        let end = to ?? .now
        let start = from ?? end.addingTimeInterval(-lookbackDays * 86400)
        // end-date is padded by a day so visits starting "today" are included.
        let events = try await GFWClient().portVisits(vesselId: vesselId,
                                                      from: GFWDate.day(start),
                                                      to: GFWDate.day(end.addingTimeInterval(86400)))
        return compute(ship: ship, events: events, asOf: end)
    }

    private static func fmt(_ d: Double) -> String { String(format: "%.1f", d) }
    private static func dateText(_ d: Date) -> String { GFWDate.text(d) }
}
