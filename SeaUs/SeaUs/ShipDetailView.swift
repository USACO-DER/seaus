import SwiftUI
import MapKit

/// One ship: status, alerts, a map of stops and the voyage timeline.
/// For Spiridon II a "2025 replay" mode re-runs the logic on the stranding window.
struct ShipDetailView: View {
    let ship: LivestockShip
    let current: ShipStatus?

    enum Mode: String, CaseIterable, Identifiable {
        case now = "Now"
        case replay = "After the Headlines: 2025 replay"
        var id: String { rawValue }
    }

    @State private var mode: Mode = .now
    @State private var replay: ShipStatus?
    @State private var replayError: String?
    @State private var debugJSON: DebugJSON?

    private var hasReplay: Bool { ship.id == LivestockShip.spiridonReplay.ship.id }
    private var shown: ShipStatus? { mode == .now ? current : replay }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if hasReplay {
                Picker("View", selection: $mode) {
                    ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            if let status = shown {
                StatusHeader(status: status, isReplay: mode == .replay)
                StopsMap(voyage: status.voyage)
                    .frame(minHeight: 220)
                TimelineList(voyage: status.voyage)
            } else if mode == .replay, let replayError {
                Text("Error: \(replayError)").foregroundStyle(.red)
            } else {
                ProgressView("Loading port visits…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding()
        .navigationTitle(ship.name)
        .toolbar {
            Menu("Debug", systemImage: "curlybraces") {
                Button("Raw port-visit JSON") { Task { await showRaw(dataset: GFWClient.portVisitsDataset) } }
                // TODO: AIS gap ("went dark") events. The dataset name is accepted but
                // returned 0 events for Spiridon II, so fields are unverified. Inspect
                // the raw JSON on a ship that has gaps before decoding anything.
                Button("Raw AIS-gap JSON (unverified)") { Task { await showRaw(dataset: "public-global-gaps-events:latest") } }
                Button("Raw vessel search JSON") { Task { await showRawSearch() } }
            }
        }
        .sheet(item: $debugJSON) { DebugJSONView(item: $0) }
        .task(id: mode) {
            guard mode == .replay, replay == nil else { return }
            let r = LivestockShip.spiridonReplay
            do {
                replay = try await ShipStatus.load(ship: ship,
                                                   from: GFWDate.parse(r.from + "T00:00:00.000Z"),
                                                   to: GFWDate.parse(r.to + "T00:00:00.000Z"))
            } catch {
                replayError = error.localizedDescription
            }
        }
    }

    // MARK: Debug

    private var window: (from: String, to: String) {
        if mode == .replay { return (LivestockShip.spiridonReplay.from, LivestockShip.spiridonReplay.to) }
        let now = Date.now
        return (GFWDate.day(now.addingTimeInterval(-ShipStatus.lookbackDays * 86400)),
                GFWDate.day(now.addingTimeInterval(86400)))
    }

    private func showRaw(dataset: String) async {
        do {
            guard let id = try await VesselResolver.shared.vesselId(for: ship) else { return }
            let c = GFWClient()
            let data = try await c.getData("/events", c.eventsQuery(dataset: dataset, vesselId: id,
                                                                    from: window.from, to: window.to, offset: 0))
            debugJSON = DebugJSON(title: dataset, data: data)
        } catch {
            debugJSON = DebugJSON(title: dataset, text: "Error: \(error.localizedDescription)")
        }
    }

    private func showRawSearch() async {
        do {
            let data = try await GFWClient().getData("/vessels/search", [
                URLQueryItem(name: "query", value: ship.imo),
                URLQueryItem(name: "datasets[0]", value: "public-global-vessel-identity:latest")
            ])
            debugJSON = DebugJSON(title: "Vessel search \(ship.imo)", data: data)
        } catch {
            debugJSON = DebugJSON(title: "Vessel search", text: "Error: \(error.localizedDescription)")
        }
    }
}

// MARK: - Status header

struct StatusHeader: View {
    let status: ShipStatus
    let isReplay: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let v = status.voyage {
                Text("Left \(v.loadingPort) (\(v.loadingCountry)) on \(GFWDate.text(v.departure, time: true))")
                if let days = status.daysSinceLoadingDeparture {
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(days, specifier: "%.1f") days since leaving loading port")
                            .font(.title3).bold().monospacedDigit()
                        if isReplay {
                            Text("(as of \(GFWDate.text(status.asOf)))")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Text(stateText).foregroundStyle(.secondary)

            if isReplay, let flagged = status.voyage?.firstHeldAlert {
                Label("SeaUs would have flagged this on \(GFWDate.text(flagged, time: true))",
                      systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.red).bold()
            }

            ForEach(status.alerts) { alert in
                Label(alert.message, systemImage: alert.isWarning ? "exclamationmark.circle.fill" : "info.circle")
                    .foregroundStyle(alert.isWarning ? .red : .secondary)
                    .font(.callout)
            }
        }
    }

    private var stateText: String {
        switch status.state {
        case .inPort(let port, let country, let since):
            return "In port at \(port) (\(country)) since \(GFWDate.text(since)), as far as GFW data shows"
        case .noVisitSince(let port, let country, let left):
            return "No port visit recorded since leaving \(port) (\(country)) on \(GFWDate.text(left)): at sea, or AIS not received"
        case .noData:
            return "No port visits in the data window"
        }
    }
}

// MARK: - Map

struct StopsMap: View {
    let voyage: Voyage?
    private var stops: [VoyageStop] { voyage?.stops ?? [] }

    var body: some View {
        Map {
            if let v = voyage, let lat = v.loadingLat, let lon = v.loadingLon {
                Marker("Loaded: \(v.loadingPort)", systemImage: "arrow.up.right",
                       coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon))
                    .tint(.green)
            }
            ForEach(stops) { stop in
                if let lat = stop.lat, let lon = stop.lon {
                    Marker("\(stop.port) · \(stop.stayDays, specifier: "%.1f")d",
                           systemImage: stop.heldTooLong ? "exclamationmark" : "ferry",
                           coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon))
                        .tint(stop.heldTooLong ? .red : .blue)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay {
            if stops.isEmpty {
                Text("No stops since leaving the loading port").padding(6).background(.thinMaterial, in: Capsule())
            }
        }
    }
}

// MARK: - Timeline

struct TimelineList: View {
    let voyage: Voyage?

    var body: some View {
        List(voyage?.stops ?? []) { stop in
            HStack {
                Text("Day \(stop.arrivedDay, specifier: "%.1f")")
                    .monospacedDigit()
                    .frame(width: 80, alignment: .leading)
                Text("\(stop.port) (\(stop.country))")
                Spacer()
                Text("stayed \(stop.stayDays, specifier: "%.1f") days")
                    .foregroundStyle(stop.heldTooLong ? .red : .secondary)
                    .bold(stop.heldTooLong)
            }
        }
        .frame(minHeight: 150)
    }
}

// MARK: - Raw JSON debug sheet

struct DebugJSON: Identifiable {
    let id = UUID()
    let title: String
    let text: String

    init(title: String, text: String) {
        self.title = title
        self.text = text
    }

    /// Pretty-prints a GFW response body (never contains our token).
    init(title: String, data: Data) {
        let pretty = (try? JSONSerialization.jsonObject(with: data))
            .flatMap { try? JSONSerialization.data(withJSONObject: $0, options: [.prettyPrinted, .sortedKeys]) }
        self.init(title: title, text: String(data: pretty ?? data, encoding: .utf8) ?? "<not UTF-8>")
    }
}

struct DebugJSONView: View {
    let item: DebugJSON
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(item.text)
                    .font(.system(.caption, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle(item.title)
            .toolbar { Button("Done") { dismiss() } }
        }
        .frame(minWidth: 600, minHeight: 500)
    }
}
