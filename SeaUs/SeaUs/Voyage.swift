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
    let port_visit: PortVisitInfo

    struct Position: Decodable {
        let lat: Double
        let lon: Double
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
    static func parse(_ s: String) -> Date {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s) ?? .distantPast
    }
}

struct VoyageStop: Identifiable {
    let id: String
    let port: String
    let country: String
    let arrivedDay: Double
    let stayDays: Double
    var heldTooLong: Bool { stayDays >= 7 }
}

struct Voyage {
    let shipName: String
    let loadingPort: String
    let departure: Date
    let stops: [VoyageStop]

    // Starts the clock when the ship last left the loading country.
    static func build(shipName: String, events: [PortVisitEvent], loadingCountry: String) -> Voyage? {
        let sorted = events.sorted { $0.startDate < $1.startDate }
        guard let loadIndex = sorted.lastIndex(where: { $0.country == loadingCountry }) else { return nil }
        let load = sorted[loadIndex]
        let departure = load.endDate
        let stops = sorted[(loadIndex + 1)...].map { e in
            VoyageStop(id: e.id, port: e.placeName, country: e.country,
                       arrivedDay: e.startDate.timeIntervalSince(departure) / 86400,
                       stayDays: e.stayDays)
        }
        return Voyage(shipName: shipName, loadingPort: load.placeName, departure: departure, stops: Array(stops))
    }
}
