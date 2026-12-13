import Foundation

struct EventsResponse: Decodable {
    let entries: [PortVisitEvent]
    let nextOffset: Int?   // null when there are no more pages
    let total: Int?
}

struct PortVisitEvent: Decodable, Identifiable {
    let id: String
    let start: String
    let end: String
    let position: Position?
    let vessel: Vessel?
    let port_visit: PortVisitInfo

    struct Position: Decodable {
        let lat: Double
        let lon: Double
    }

    struct Vessel: Decodable {
        let name: String?
        let flag: String?
    }

    struct PortVisitInfo: Decodable {
        let durationHrs: Double
        let startAnchorage: Anchorage
    }
    struct Anchorage: Decodable {
        let flag: String?
        let name: String?
        let topDestination: String?
    }

    var startDate: Date { GFWDate.parse(start) }
    var endDate: Date { GFWDate.parse(end) }
    var placeName: String { port_visit.startAnchorage.name ?? port_visit.startAnchorage.topDestination ?? "Unknown port" }
    var country: String { port_visit.startAnchorage.flag ?? "?" }
    var stayDays: Double { port_visit.durationHrs / 24 }
}

enum GFWDate {
    // Formatters are expensive to create; with 159 ships we parse thousands of dates.
    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    static func parse(_ s: String) -> Date {
        iso.date(from: s) ?? .distantPast
    }

    /// "YYYY-MM-DD" in UTC, the format GFW expects for start-date / end-date.
    static func day(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }

    /// Human-readable date in UTC (GFW timestamps are UTC), e.g. "Oct 22, 2025".
    static func text(_ d: Date, time: Bool = false) -> String {
        var style = Date.FormatStyle(date: .abbreviated, time: time ? .shortened : .omitted)
        style.timeZone = TimeZone(identifier: "UTC")!
        return d.formatted(style) + (time ? " UTC" : "")
    }
}

struct VoyageStop: Identifiable {
    /// A stop this long outside the loading countries is flagged as "held".
    /// A guess based on past strandings, not an official threshold.
    static let heldThresholdDays = 7.0

    let id: String
    let port: String
    let country: String
    let arrival: Date
    let arrivedDay: Double
    let stayDays: Double
    let lat: Double?
    let lon: Double?
    var heldTooLong: Bool { stayDays >= Self.heldThresholdDays }
    /// When this stop crossed the held threshold (nil if it never did).
    var heldSince: Date? { heldTooLong ? arrival.addingTimeInterval(Self.heldThresholdDays * 86400) : nil }
}

struct Voyage {
    let shipName: String
    let loadingPort: String
    let loadingCountry: String
    let departure: Date
    /// How long the ship stayed at the loading port (when animals are normally loaded).
    let loadingStayDays: Double
    let loadingLat: Double?
    let loadingLon: Double?
    let stops: [VoyageStop]

    /// First moment SeaUs would have raised a "held" alert on this voyage.
    var firstHeldAlert: Date? { stops.compactMap(\.heldSince).min() }

    // Starts the clock when the ship last left any of the loading countries.
    static func build(shipName: String, events: [PortVisitEvent], loadingCountries: Set<String>) -> Voyage? {
        let sorted = events.sorted { $0.startDate < $1.startDate }
        guard let loadIndex = sorted.lastIndex(where: { loadingCountries.contains($0.country) }) else { return nil }
        let load = sorted[loadIndex]
        let departure = load.endDate
        let stops = sorted[(loadIndex + 1)...].map { e in
            VoyageStop(id: e.id, port: e.placeName, country: e.country,
                       arrival: e.startDate,
                       arrivedDay: e.startDate.timeIntervalSince(departure) / 86400,
                       stayDays: e.stayDays,
                       lat: e.position?.lat, lon: e.position?.lon)
        }
        return Voyage(shipName: shipName, loadingPort: load.placeName, loadingCountry: load.country,
                      departure: departure, loadingStayDays: load.stayDays, loadingLat: load.position?.lat, loadingLon: load.position?.lon,
                      stops: Array(stops))
    }
}
