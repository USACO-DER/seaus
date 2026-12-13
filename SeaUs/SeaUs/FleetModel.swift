import Foundation

/// Everything the app knows about the fleet, plus a plain-English activity feed
/// that narrates each step (useful for seeing what SeaUs is doing as it runs).
@Observable final class FleetModel {
    struct LogEntry: Identifiable {
        enum Kind { case step, ship, alert, live, news, error }
        let id = UUID()
        let date: Date
        let kind: Kind
        let text: String
    }

    private(set) var statuses: [String: ShipStatus] = [:]   // by IMO
    private(set) var errors: [String: String] = [:]          // by IMO
    private(set) var isLoading = false
    private(set) var checked = 0
    private(set) var log: [LogEntry] = []
    let live = LiveAIS()
    let news = NewsWatch()

    private var mmsiByIMO: [String: Int] = [:]

    init() {
        live.log = { [weak self] text in self?.add(.live, text) }
        news.log = { [weak self] text in self?.add(.news, text) }
    }

    /// Flagged ships with a completed news check that found nothing.
    func isFlaggedWithoutNews(_ imo: String) -> Bool {
        (statuses[imo]?.hasWarning ?? false) && (news.results[imo]?.articles.isEmpty ?? false)
    }

    var total: Int { LivestockShip.all.count }
    var alertCount: Int { statuses.values.filter(\.hasWarning).count }

    func add(_ kind: LogEntry.Kind, _ text: String) {
        log.insert(LogEntry(date: .now, kind: kind, text: text), at: 0)
        if log.count > 400 { log.removeLast(log.count - 400) }
    }

    /// Step 1-3: check every ship against Global Fishing Watch, a few at a time.
    /// Step 4: start listening for live AIS for the ships we could identify.
    func loadAll() async {
        guard !isLoading else { return }
        isLoading = true
        checked = 0
        add(.step, "Step 1: Taking the \(total) livestock carriers listed in the NGO Global Livestock Fleet Report 2026.")
        add(.step, "Step 2: For each ship, asking Global Fishing Watch for its identity (IMO → GFW ID, MMSI) and its port visits in the last \(Int(ShipStatus.lookbackDays)) days.")
        add(.step, "Step 3: Finding the last departure from a live-export country, counting days since, and flagging stops of \(Int(VoyageStop.heldThresholdDays))+ days or voyages of \(Int(ShipStatus.longVoyageDays))+ days.")

        let ships = LivestockShip.all
        await withTaskGroup(of: (LivestockShip, Int?, Result<ShipStatus, Error>).self) { group in
            var next = 0
            func enqueue() {
                guard next < ships.count else { return }
                let ship = ships[next]
                next += 1
                group.addTask { @MainActor in
                    // Identity first (gives the MMSI needed for live AIS); cached after the first call.
                    let mmsi = (try? await VesselResolver.shared.currentIdentity(imo: ship.imo))?.ssvid.flatMap(Int.init)
                    do { return (ship, mmsi, .success(try await ShipStatus.load(ship: ship))) }
                    catch { return (ship, mmsi, .failure(error)) }
                }
            }
            for _ in 0..<8 { enqueue() }
            for await (ship, mmsi, result) in group {
                if let mmsi { mmsiByIMO[ship.imo] = mmsi }
                switch result {
                case .success(let status):
                    statuses[ship.imo] = status
                    errors[ship.imo] = nil
                    narrate(status)
                case .failure(let error):
                    errors[ship.imo] = error.localizedDescription
                    add(.error, "\(ship.name) (IMO \(ship.imo)): \(error.localizedDescription)")
                }
                checked += 1
                enqueue()
            }
        }
        isLoading = false
        add(.step, "Done: \(statuses.count) ships found in Global Fishing Watch, \(alertCount) with alerts, \(errors.count) not found.")

        var watch: [Int: LivestockShip] = [:]
        for ship in ships { if let m = mmsiByIMO[ship.imo] { watch[m] = ship } }
        // Listen around each ship's last known port (from GFW), plus anywhere we heard it live before.
        var spots = statuses.values.compactMap { $0.lastEvent?.position }.map { (lat: $0.lat, lon: $0.lon) }
        spots += live.positions.values.map { (lat: $0.lat, lon: $0.lon) }
        let boxes = LiveAIS.boxes(around: spots)
        add(.step, "Step 4: Listening for live AIS from \(watch.count) ships via Open Waters, in \(boxes.count) areas around their last known ports. Ships away from a coastal receiver won't be heard.")
        live.start(watching: watch, boxes: boxes)

        let flagged = ships.filter { statuses[$0.imo]?.hasWarning ?? false }
        add(.step, "Step 5: Checking news attention for the \(flagged.count) flagged ships (Google News, English, last 12 months). A flagged ship with no news may be in a blind spot.")
        await news.check(flagged)
        let silent = flagged.filter { isFlaggedWithoutNews($0.imo) }.count
        add(.step, "News check done: \(silent) of \(flagged.count) flagged ships have no English-language news coverage found.")
    }

    private func narrate(_ s: ShipStatus) {
        guard let v = s.voyage, let days = s.daysSinceLoadingDeparture else {
            add(.ship, "\(s.ship.name): no departure from a live-export country in the last \(Int(ShipStatus.lookbackDays)) days.")
            return
        }
        var text = "\(s.ship.name): \(Int(days)) days since leaving \(v.loadingPort.capitalized) (\(Countries.name(v.loadingCountry)))."
        if let held = v.stops.filter(\.heldTooLong).max(by: { $0.stayDays < $1.stayDays }) {
            text += " Held \(Int(held.stayDays)) days at \(held.port.capitalized) (\(Countries.name(held.country)))."
        }
        add(s.hasWarning ? .alert : .ship, text)
    }
}
