import Foundation

// MARK: - Open Waters message shapes

/// A message from the Open Waters AIS stream (aisstream-compatible). Only fields
/// seen in real messages on 2026-12-13 are decoded; everything else is ignored.
nonisolated struct AISEnvelope: Decodable {
    let MessageType: String
    let MetaData: Meta?
    let Message: Body?

    struct Meta: Decodable {
        let MMSI: Int
        let ShipName: String?
        let latitude: Double?
        let longitude: Double?
    }
    struct Body: Decodable {
        let PositionReport: Position?
        let ShipStaticData: Static?
    }
    struct Position: Decodable {
        let Sog: Double?                 // speed over ground, knots
        let NavigationalStatus: Int?
        let Latitude: Double
        let Longitude: Double
    }
    struct Static: Decodable {
        let MaximumStaticDraught: Double? // metres, typed in by the crew
        let Destination: String?          // free text, typed in by the crew
        let ImoNumber: Int?
        let Eta: ETA?
    }
    struct ETA: Decodable {
        let Month: Int?
        let Day: Int?
        let Hour: Int?
        let Minute: Int?
    }
}

// MARK: - What we keep

struct LivePosition: Codable {
    let lat: Double
    let lon: Double
    let speedKnots: Double?
    let navStatus: Int?
    let heard: Date

    /// AIS navigational status codes (ITU-R M.1371).
    var navStatusText: String {
        switch navStatus {
        case 0: "under way (engine)"
        case 1: "at anchor"
        case 2: "not under command"
        case 3: "restricted manoeuvrability"
        case 5: "moored"
        case 8: "under way (sailing)"
        default: "status not reported"
        }
    }
}

struct LiveStatic: Codable {
    let draughtMetres: Double?
    let destination: String?
    let eta: String?
    let heard: Date
}

struct DraughtReading: Codable, Hashable {
    let date: Date
    let metres: Double
}

// MARK: - Live stream

/// Listens to Open Waters live AIS in coastal regions where livestock ships trade
/// and keeps the latest position, destination and draught for ships in our fleet.
///
/// How we subscribe (all found by testing on 2026-12-13):
/// - A filter of 50 MMSIs delivered nothing, even for a ship that was transmitting.
/// - Large region boxes delivered messages but rarely our ships (1 in 3 minutes).
/// - Small boxes around each fleet ship's last known port (from GFW) heard 10
///   fleet ships in 3 minutes. So we listen there and match MMSIs ourselves.
@Observable final class LiveAIS {
    enum Connection: Equatable {
        case off, connecting, listening, failed(String)
    }

    /// Areas where fleet or other ships were heard in testing.
    static let coveredAreas = ["Eastern Mediterranean", "Sea of Marmara", "Spain", "Canary Islands", "southern Brazil", "Uruguay"]
    /// Areas tested where Open Waters heard no ships at all.
    static let noCoverage = ["Red Sea", "northern Brazil", "Romania / Black Sea", "Libya"]

    /// One box per 1°×1° grid cell containing a last known port, padded by 0.5°.
    static func boxes(around positions: [(lat: Double, lon: Double)]) -> [[[Double]]] {
        let cells = Set(positions.map { "\(Int(floor($0.lat))),\(Int(floor($0.lon)))" })
        return cells.sorted().map { cell in
            let p = cell.split(separator: ",").map { Double($0)! }
            return [[p[0] - 0.5, p[1] - 0.5], [p[0] + 1.5, p[1] + 1.5]]
        }
    }

    private var boxes: [[[Double]]] = []
    private(set) var areaCount = 0

    private static let endpoint = URL(string: "wss://ais.openwaters.io/v0/stream")!

    private(set) var connection: Connection = .off
    private(set) var listeningSince: Date?
    /// All messages received in the regions (any ship), updated about once a second.
    private(set) var messagesHeard = 0
    // Keyed by IMO, the stable ship ID used everywhere else in SeaUs.
    private(set) var positions: [String: LivePosition] = [:]
    private(set) var statics: [String: LiveStatic] = [:]
    private(set) var draughts: [String: [DraughtReading]] = [:]

    /// Plain-English activity messages for the activity feed.
    var log: ((String) -> Void)?

    private var watch: [Int: LivestockShip] = [:]       // MMSI -> ship
    private var socket: URLSessionWebSocketTask?
    private var reader: Task<Void, Never>?
    private var wanted = false
    private var pendingCount = 0
    private var lastCountFlush = Date.distantPast
    private var lastLogged: [String: Date] = [:]
    private var lastSave = Date.distantPast

    init() { loadFromDisk() }

    var fleetShipsHeard: Int { positions.count }

    func start(watching: [Int: LivestockShip], boxes: [[[Double]]]) {
        stop(saving: false)
        watch = watching
        self.boxes = boxes
        areaCount = boxes.count
        wanted = true
        connect()
    }

    func stop(saving: Bool = true) {
        wanted = false
        reader?.cancel()
        socket?.cancel(with: .goingAway, reason: nil)
        socket = nil
        connection = .off
        listeningSince = nil
        if saving { save() }
    }

    private func connect() {
        connection = .connecting
        let task = URLSession.shared.webSocketTask(with: Self.endpoint)
        socket = task
        task.resume()
        reader = Task { [weak self] in
            do {
                // The subscription carries the API key; it is sent, never logged.
                guard let self else { return }
                try await task.send(.string(try Self.subscriptionMessage(boxes: self.boxes)))
                self.connection = .listening
                self.listeningSince = .now
                self.log?("Connected to Open Waters live AIS. Listening around the last known ports of the fleet (\(self.areaCount) areas). Only ships near a coastal receiver are heard.")
                while !Task.isCancelled {
                    let message = try await task.receive()
                    if case .string(let text) = message { self.handle(text) }
                }
            } catch {
                guard let self, self.wanted, !Task.isCancelled else { return }
                self.connection = .failed(error.localizedDescription)
                self.log?("Live AIS connection dropped (\(error.localizedDescription)). Retrying in 5 seconds.")
                try? await Task.sleep(for: .seconds(5))
                if self.wanted && !Task.isCancelled { self.connect() }
            }
        }
    }

    private static func subscriptionMessage(boxes: [[[Double]]]) throws -> String {
        let sub: [String: Any] = [
            "APIKey": Secrets.openWatersToken,
            "BoundingBoxes": boxes,
            "FilterMessageTypes": ["PositionReport", "ShipStaticData"],
        ]
        return String(decoding: try JSONSerialization.data(withJSONObject: sub), as: UTF8.self)
    }

    private func handle(_ text: String) {
        pendingCount += 1
        if Date.now.timeIntervalSince(lastCountFlush) > 1 {
            messagesHeard += pendingCount
            pendingCount = 0
            lastCountFlush = .now
        }
        guard let env = try? JSONDecoder().decode(AISEnvelope.self, from: Data(text.utf8)),
              let mmsi = env.MetaData?.MMSI, let ship = watch[mmsi] else { return }

        if let p = env.Message?.PositionReport {
            let pos = LivePosition(lat: p.Latitude, lon: p.Longitude, speedKnots: p.Sog,
                                   navStatus: p.NavigationalStatus, heard: .now)
            positions[ship.imo] = pos
            logOncePer(minutes: 10, key: "pos-\(ship.imo)",
                       "LIVE: heard \(ship.name) at \(String(format: "%.2f, %.2f", pos.lat, pos.lon)), \(String(format: "%.1f", pos.speedKnots ?? 0)) knots, \(pos.navStatusText).")
            if Date.now.timeIntervalSince(lastSave) > 60 { save() }
        }
        if let s = env.Message?.ShipStaticData {
            // AIS uses 0 for "draught not available".
            let draught = (s.MaximumStaticDraught ?? 0) > 0 ? s.MaximumStaticDraught : nil
            let dest = s.Destination?.trimmingCharacters(in: .whitespaces)
            statics[ship.imo] = LiveStatic(draughtMetres: draught, destination: (dest?.isEmpty ?? true) ? nil : dest,
                                           eta: Self.etaText(s.Eta), heard: .now)
            if let draught { recordDraught(draught, for: ship) }
            logOncePer(minutes: 30, key: "static-\(ship.imo)",
                       "LIVE: \(ship.name) reports destination \(dest ?? "–") and draught \(draught.map { String(format: "%.1f m", $0) } ?? "not given").")
            save()
        }
    }

    /// Keeps a draught history per ship (saved on disk) so a change, e.g. sitting
    /// deeper after loading, becomes visible over days.
    private func recordDraught(_ metres: Double, for ship: LivestockShip) {
        var history = draughts[ship.imo] ?? []
        if let last = history.last {
            let changed = abs(last.metres - metres) >= 0.1
            let stale = Date.now.timeIntervalSince(last.date) > 12 * 3600
            guard changed || stale else { return }
            if changed {
                log?("Draught change for \(ship.name): \(String(format: "%.1f", last.metres)) m → \(String(format: "%.1f", metres)) m.")
            }
        }
        history.append(DraughtReading(date: .now, metres: metres))
        draughts[ship.imo] = history
    }

    private func logOncePer(minutes: Double, key: String, _ text: String) {
        if let last = lastLogged[key], Date.now.timeIntervalSince(last) < minutes * 60 { return }
        lastLogged[key] = .now
        log?(text)
    }

    private static func etaText(_ eta: AISEnvelope.ETA?) -> String? {
        guard let eta, let month = eta.Month, let day = eta.Day, (1...12).contains(month), day > 0 else { return nil }
        let monthName = DateFormatter().shortMonthSymbols[month - 1]
        if let h = eta.Hour, let m = eta.Minute, h < 24, m < 60 {
            return "\(day) \(monthName) \(String(format: "%02d:%02d", h, m)) UTC"
        }
        return "\(day) \(monthName)"
    }

    // MARK: Persistence (so draught history and last-heard positions survive restarts)

    private struct Saved: Codable {
        var positions: [String: LivePosition]
        var statics: [String: LiveStatic]
        var draughts: [String: [DraughtReading]]
    }

    private static var fileURL: URL? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        return dir.appending(path: "SeaUs/live-ais.json")
    }

    private func save() {
        lastSave = .now
        guard let url = Self.fileURL else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let saved = Saved(positions: positions, statics: statics, draughts: draughts)
        try? JSONEncoder().encode(saved).write(to: url, options: .atomic)
    }

    private func loadFromDisk() {
        guard let url = Self.fileURL, let data = try? Data(contentsOf: url),
              let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        positions = saved.positions
        statics = saved.statics
        draughts = saved.draughts
    }
}
