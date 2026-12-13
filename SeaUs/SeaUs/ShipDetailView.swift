import SwiftUI
import MapKit

/// One ship, top to bottom as a story: the count, the alerts and why they
/// matter, what we hear live, cargo clues, the map and the full timeline.
/// For Spiridon II a "2025 replay" mode re-runs the logic on the stranding window.
struct ShipDetailView: View {
    let ship: LivestockShip
    let model: FleetModel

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
    private var isReplay: Bool { mode == .replay }
    private var shown: ShipStatus? { isReplay ? replay : model.statuses[ship.id] }
    private var livePosition: LivePosition? { isReplay ? nil : model.live.positions[ship.id] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                titleBlock

                if hasReplay {
                    Picker("View", selection: $mode) {
                        ForEach(Mode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                if let error = model.errors[ship.id], !isReplay {
                    Card(title: "Not found", icon: "questionmark.circle", source: "Global Fishing Watch vessel search") {
                        Text("\(error). The IMO is valid and matches the NGO report, but Global Fishing Watch has no ship with it, so SeaUs can't track this one.")
                    }
                } else if let status = shown {
                    if isReplay { replayBanner(status) }
                    countBlock(status)
                    alertsCard(status)
                    if !isReplay { newsCard(status) }
                    if !isReplay { liveCard }
                    cargoCard(status)
                    Card(title: "Where it has been", icon: "map", source: "Global Fishing Watch port visits; live dot: Open Waters") {
                        StopsMap(voyage: status.voyage, live: livePosition)
                            .frame(height: 320)
                    }
                    timelineCard(status)
                } else if isReplay, let replayError {
                    Text("Error: \(replayError)").foregroundStyle(.red)
                } else {
                    ProgressView("Asking Global Fishing Watch for port visits…")
                        .frame(maxWidth: .infinity, minHeight: 200)
                }
            }
            .padding(20)
            .frame(maxWidth: 900, alignment: .leading)
        }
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
            guard isReplay, replay == nil else { return }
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

    // MARK: Sections

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(ship.name).font(.largeTitle.bold())
            Text("IMO \(ship.imo) · flag \(Countries.name(shown?.flag)) · listed in the Global Livestock Fleet Report 2026")
                .foregroundStyle(.secondary)
        }
    }

    private func replayBanner(_ status: ShipStatus) -> some View {
        Card(title: "Replay of a real stranding", icon: "clock.arrow.circlepath", source: "Global Fishing Watch, Aug 2025 – Jan 2026") {
            VStack(alignment: .leading, spacing: 6) {
                Text("In 2025 the Spiridon II carried about 2,900 cattle from Uruguay to Türkiye and was held off the Turkish coast for weeks. This runs today's SeaUs logic on the data from that time.")
                if let flagged = status.voyage?.firstHeldAlert {
                    Label("SeaUs would have flagged this on \(GFWDate.text(flagged, time: true))",
                          systemImage: "exclamationmark.triangle.fill")
                        .font(.headline).foregroundStyle(.red)
                }
            }
        }
    }

    private func countBlock(_ status: ShipStatus) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let v = status.voyage, let days = status.daysSinceLoadingDeparture {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(Int(days))").font(.system(size: 56, weight: .bold)).monospacedDigit()
                        .foregroundStyle(status.hasWarning ? .red : .primary)
                    Text("days since it left \(v.loadingPort.capitalized), \(Countries.name(v.loadingCountry))")
                        .font(.title2)
                }
                Text("Day 0 = \(GFWDate.text(v.departure, time: true)), the end of its last port visit in a live-export country\(isReplay ? " (counted to \(GFWDate.text(status.asOf)))" : ""). This is NOT proof animals are on board.")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                Text("No departure from a live-export country in this window")
                    .font(.title2)
                Text("SeaUs only starts the clock when a ship leaves one of: \(ship.loadingCountries.sorted().map(Countries.name).joined(separator: ", ")).")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Text(stateText(status)).font(.callout)
        }
    }

    private func alertsCard(_ status: ShipStatus) -> some View {
        Card(title: "Alerts", icon: "exclamationmark.triangle", source: "SeaUs rules applied to Global Fishing Watch data") {
            VStack(alignment: .leading, spacing: 8) {
                let warnings = status.alerts.filter(\.isWarning)
                if warnings.isEmpty {
                    Label("No alerts", systemImage: "checkmark.circle").foregroundStyle(.green)
                }
                ForEach(warnings) { alert in
                    VStack(alignment: .leading, spacing: 2) {
                        Label(alert.message, systemImage: "exclamationmark.circle.fill")
                            .foregroundStyle(.red).bold()
                        Text(why(alert.kind)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                ForEach(status.alerts.filter { !$0.isWarning }) { note in
                    Label(note.message, systemImage: "info.circle").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func newsCard(_ status: ShipStatus) -> some View {
        Card(title: "News attention", icon: "newspaper",
             source: "Google News search: \"\(ship.name)\" + livestock/cattle/sheep, English, last 12 months. Names can be common words, so check the headlines.") {
            if let result = model.news.results[ship.id] {
                VStack(alignment: .leading, spacing: 6) {
                    if result.articles.isEmpty {
                        Text(status.hasWarning
                             ? "No news coverage found while SeaUs flags this ship. It may be in a blind spot."
                             : "No news coverage found.")
                            .bold().foregroundStyle(status.hasWarning ? .purple : .primary)
                        Text("No English Google News results. Local-language coverage, NGO alerts or authority action may still exist.")
                            .font(.callout).foregroundStyle(.secondary)
                    } else {
                        Text("\(result.articles.count) article\(result.articles.count == 1 ? "" : "s") found").bold()
                        ForEach(result.articles.prefix(3)) { article in
                            VStack(alignment: .leading, spacing: 1) {
                                if let url = URL(string: article.link) {
                                    Link(article.title, destination: url)
                                } else {
                                    Text(article.title)
                                }
                                Text("\(article.source)\(article.date.map { " · " + GFWDate.text($0) } ?? "")")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Text("Checked \(result.checked.formatted(.relative(presentation: .named))).")
                        .font(.caption2).foregroundStyle(.tertiary)
                }
            } else if status.hasWarning {
                Text(model.news.isChecking ? "Checking the news…" : "Not checked yet (runs after the fleet check).")
                    .foregroundStyle(.secondary)
            } else {
                Text("SeaUs only checks the news for flagged ships.").foregroundStyle(.secondary)
            }
        }
    }

    private var liveCard: some View {
        Card(title: "Right now: live AIS", icon: "dot.radiowaves.left.and.right", source: "Open Waters coastal AIS receivers") {
            if let p = livePosition {
                VStack(alignment: .leading, spacing: 4) {
                    TimelineView(.periodic(from: .now, by: 30)) { _ in
                        Text("Heard \(p.heard.formatted(.relative(presentation: .named))) at \(String(format: "%.3f, %.3f", p.lat, p.lon))")
                            .bold()
                    }
                    Text("\(String(format: "%.1f", p.speedKnots ?? 0)) knots · \(p.navStatusText)")
                    if let info = model.live.statics[ship.id] {
                        Text("Crew-reported destination: \(info.destination ?? "–")\(info.eta.map { ", ETA \($0)" } ?? "")")
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Not heard live yet.").bold()
                    Text("Open Waters only hears ships near its coastal receivers. SeaUs listens around each ship's last known port; coverage found in \(LiveAIS.coveredAreas.joined(separator: ", ")), none in \(LiveAIS.noCoverage.joined(separator: ", ")). Not heard does not mean at sea.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func cargoCard(_ status: ShipStatus) -> some View {
        let clues = CargoClues.make(status: status, heardLive: livePosition != nil, info: model.live.statics[ship.id],
                                    draughts: model.live.draughts[ship.id] ?? [], includeLive: !isReplay)
        return Card(title: "Cargo clues", icon: "magnifyingglass", source: "No public data shows cargo. These are clues, not proof.") {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(clues) { clue in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: clue.icon).frame(width: 20).foregroundStyle(.tint)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(clue.title).bold()
                            Text(clue.detail).font(.callout)
                            Text(clue.source).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func timelineCard(_ status: ShipStatus) -> some View {
        Card(title: "Voyage timeline", icon: "list.bullet", source: "Global Fishing Watch port visits") {
            VStack(alignment: .leading, spacing: 6) {
                if let v = status.voyage {
                    TimelineRow(day: "Day 0", place: "Left \(v.loadingPort.capitalized) (\(Countries.name(v.loadingCountry)))",
                                stay: String(format: "loaded? stayed %.1f days", v.loadingStayDays), highlight: false)
                    ForEach(v.stops) { stop in
                        Divider()
                        TimelineRow(day: String(format: "Day %.1f", stop.arrivedDay),
                                    place: "\(stop.port.capitalized) (\(Countries.name(stop.country)))",
                                    stay: String(format: "stayed %.1f days", stop.stayDays),
                                    highlight: stop.heldTooLong)
                    }
                    if v.stops.isEmpty {
                        Text("No port stops since leaving.").foregroundStyle(.secondary)
                    }
                } else {
                    Text("No voyage to show.").foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: Helpers

    private func why(_ kind: ShipAlert.Kind) -> String {
        switch kind {
        case .held: "A stop of \(Int(VoyageStop.heldThresholdDays))+ days outside live-export countries. Stranded ships, like the Spiridon II in 2025, sat outside ports for weeks. It can also be normal unloading or repairs."
        case .longVoyage: "\(Int(ShipStatus.longVoyageDays))+ days since leaving a live-export country. Most livestock voyages are shorter; every extra day is more time animals may be on board."
        case .note: ""
        }
    }

    private func stateText(_ status: ShipStatus) -> String {
        switch status.state {
        case .inPort(let port, let country, let since):
            "Latest data: in port at \(port.capitalized) (\(Countries.name(country))) since \(GFWDate.text(since))."
        case .noVisitSince(let port, let country, let left):
            "Latest data: left \(port.capitalized) (\(Countries.name(country))) on \(GFWDate.text(left)); no port visit since (at sea, or not received)."
        case .noData:
            "No port visits in the data window."
        }
    }

    // MARK: Debug

    private var window: (from: String, to: String) {
        if isReplay { return (LivestockShip.spiridonReplay.from, LivestockShip.spiridonReplay.to) }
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

// MARK: - Building blocks

/// A titled section that always names where its data comes from.
struct Card<Content: View>: View {
    let title: String
    let icon: String
    let source: String
    @ViewBuilder let content: Content

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                content
                Text(source).font(.caption2).foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Label(title, systemImage: icon).font(.headline)
        }
    }
}

struct TimelineRow: View {
    let day: String
    let place: String
    let stay: String
    let highlight: Bool

    var body: some View {
        HStack {
            Text(day).monospacedDigit().frame(width: 80, alignment: .leading)
            Text(place)
            Spacer()
            Text(stay)
                .foregroundStyle(highlight ? .red : .secondary)
                .bold(highlight)
        }
    }
}

// MARK: - Map

struct StopsMap: View {
    let voyage: Voyage?
    let live: LivePosition?
    private var stops: [VoyageStop] { voyage?.stops ?? [] }

    var body: some View {
        Map {
            if let v = voyage, let lat = v.loadingLat, let lon = v.loadingLon {
                Marker("Left: \(v.loadingPort.capitalized)", systemImage: "arrow.up.right",
                       coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon))
                    .tint(.green)
            }
            ForEach(stops) { stop in
                if let lat = stop.lat, let lon = stop.lon {
                    Marker("\(stop.port.capitalized) · \(stop.stayDays, specifier: "%.1f")d",
                           systemImage: stop.heldTooLong ? "exclamationmark" : "ferry",
                           coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lon))
                        .tint(stop.heldTooLong ? .red : .blue)
                }
            }
            if let live {
                Marker("Live now", systemImage: "dot.radiowaves.left.and.right",
                       coordinate: CLLocationCoordinate2D(latitude: live.lat, longitude: live.lon))
                    .tint(.purple)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(alignment: .top) {
            if stops.isEmpty && live == nil {
                Text("No stops since leaving the loading port").padding(6).background(.thinMaterial, in: Capsule()).padding(8)
            }
        }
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
