import SwiftUI

/// Main screen: the fleet list on the left, a ship (or "How it works") on the
/// right, and an activity feed narrating what SeaUs is doing.
struct ContentView: View {
    @State private var model = FleetModel()
    @State private var selection: LivestockShip.ID?
    @State private var search = ""
    @State private var filter: Filter = .all
    @State private var showActivity = true

    enum Filter: String, CaseIterable, Identifiable {
        case all = "All", alerts = "Alerts", noNews = "Flagged, no news", live = "Heard live"
        var id: Self { self }
    }

    /// Ships with alerts first (longest away at the top), then other loaded
    /// ships, then ships still loading, then ships GFW couldn't find.
    private var shownShips: [LivestockShip] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        let filtered = LivestockShip.all.filter { ship in
            let matchesSearch = q.isEmpty || ship.name.lowercased().contains(q) || ship.imo.contains(q)
            switch filter {
            case .all: return matchesSearch
            case .alerts: return matchesSearch && (model.statuses[ship.id]?.hasWarning ?? false)
            case .noNews: return matchesSearch && model.isFlaggedWithoutNews(ship.id)
            case .live: return matchesSearch && model.live.positions[ship.id] != nil
            }
        }
        func rank(_ s: LivestockShip) -> (Int, Double) {
            if model.errors[s.id] != nil { return (4, 0) }
            guard let st = model.statuses[s.id] else { return (3, 0) }
            let days = st.daysSinceLoadingDeparture ?? -1
            return (st.hasWarning ? 0 : (st.voyage != nil ? 1 : 2), -days)
        }
        return filtered.sorted { rank($0) < rank($1) || (rank($0) == rank($1) && $0.name < $1.name) }
    }

    var body: some View {
        NavigationSplitView {
            List(shownShips, selection: $selection) { ship in
                ShipRow(ship: ship, status: model.statuses[ship.id], error: model.errors[ship.id],
                        heardLive: model.live.positions[ship.id]?.heard,
                        noNews: model.isFlaggedWithoutNews(ship.id))
            }
            .searchable(text: $search, prompt: "Ship name or IMO")
            .navigationTitle("SeaUs")
            .safeAreaInset(edge: .top) { header }
            .safeAreaInset(edge: .bottom, spacing: 0) { FooterView() }
            .toolbar {
                ToolbarItem {
                    Button("How it works", systemImage: "questionmark.circle") { selection = nil }
                }
                ToolbarItem {
                    Button("Refresh", systemImage: "arrow.clockwise") { Task { await model.loadAll() } }
                        .disabled(model.isLoading)
                }
            }
            .navigationSplitViewColumnWidth(min: 300, ideal: 340)
        } detail: {
            // The activity feed is a fixed-width panel inside the detail area rather than
            // an .inspector: on macOS the inspector column kept renegotiating its size with
            // the split view as content streamed in, which crashed AppKit with a
            // constraint loop ("more Update Constraints in Window passes than there are views").
            HStack(spacing: 0) {
                Group {
                    if let id = selection, let ship = LivestockShip.all.first(where: { $0.id == id }) {
                        ShipDetailView(ship: ship, model: model)
                            .id(ship.id)
                    } else {
                        HowItWorksView(model: model)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                if showActivity {
                    Divider()
                    ActivityLogView(model: model)
                        .frame(width: 300)
                        .frame(maxHeight: .infinity)
                }
            }
            .toolbar {
                ToolbarItem {
                    Button(showActivity ? "Hide activity" : "Show activity", systemImage: "list.bullet.rectangle.portrait") {
                        showActivity.toggle()
                    }
                }
            }
        }
        .frame(minWidth: 1100, minHeight: 620)
        .task { await model.loadAll() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                Text("After the Headlines").font(.headline)
                Text("Days at sea for every livestock ship").font(.caption).foregroundStyle(.secondary)
            }
            // Same two lines while loading and after, so the header keeps a stable height.
            Text(model.isLoading
                 ? "Checking \(model.checked) of \(model.total) ships…"
                 : "\(model.statuses.count) ships checked · \(model.alertCount) with alerts · \(model.errors.count) not in GFW")
                .font(.caption).monospacedDigit()
            FleetProgressBar(fraction: model.isLoading ? Double(model.checked) / Double(max(model.total, 1)) : 1)
                .opacity(model.isLoading ? 1 : 0)
            LiveStatusLabel(live: model.live).font(.caption)
            Picker("Show", selection: $filter) {
                ForEach(Filter.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal)
        .padding(.vertical, 6)
        .background(.bar)   // keeps scrolling rows from drawing over the header
    }
}

struct ShipRow: View {
    let ship: LivestockShip
    let status: ShipStatus?
    let error: String?
    let heardLive: Date?
    let noNews: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .trailing, spacing: 0) {
                if let days = status?.daysSinceLoadingDeparture {
                    Text("\(Int(days))").font(.title3.bold()).monospacedDigit()
                        .foregroundStyle(status?.hasWarning == true ? .red : .primary)
                    Text("days").font(.caption2).foregroundStyle(.secondary)
                } else {
                    Text("–").font(.title3).foregroundStyle(.secondary)
                }
            }
            .frame(width: 44)

            VStack(alignment: .leading, spacing: 2) {
                Text(ship.name).bold()
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                if let flag = status?.flag {
                    Text("Flag: \(Countries.name(flag))").font(.caption2).foregroundStyle(.tertiary)
                }
                HStack(spacing: 6) {
                    if let held = status?.voyage?.stops.filter(\.heldTooLong).max(by: { $0.stayDays < $1.stayDays }) {
                        Chip(text: "Held \(Int(held.stayDays)) d", icon: "exclamationmark.triangle.fill", color: .red)
                    } else if status?.alerts.contains(where: { $0.kind == .longVoyage }) == true {
                        Chip(text: "Long voyage", icon: "clock.fill", color: .orange)
                    }
                    if noNews {
                        Chip(text: "No news", icon: "newspaper", color: .purple)
                    }
                    if let heardLive {
                        // Re-render every 30 s so "Live 2 minutes ago" stays true.
                        TimelineView(.periodic(from: .now, by: 30)) { _ in
                            Chip(text: "Live \(heardLive.formatted(.relative(presentation: .named)))",
                                 icon: "dot.radiowaves.left.and.right", color: .green)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }

    private var subtitle: String {
        if let error { return error.contains("No GFW vessel") ? "Not found in Global Fishing Watch" : error }
        guard let status else { return "Checking…" }
        if let v = status.voyage {
            return "since leaving \(v.loadingPort.capitalized), \(Countries.name(v.loadingCountry))"
        }
        return "No live-export departure in \(Int(ShipStatus.lookbackDays)) days"
    }
}

struct Chip: View {
    let text: String
    let icon: String
    let color: Color

    var body: some View {
        Label(text, systemImage: icon)
            .font(.caption2.bold())
            .lineLimit(1)
            .foregroundStyle(color)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(color.opacity(0.12), in: Capsule())
    }
}

struct FooterView: View {
    var body: some View {
        Text("Powered by Global Fishing Watch. Data ~3 days behind live. Port-visit based: can't see whether animals are on board. Live positions from Open Waters AIS (coastal receivers only).")
            .font(.caption2)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
            .background(.bar)
    }
}

#Preview {
    ContentView()
}
