import SwiftUI

/// Main screen: list of tracked livestock ships with days since leaving a
/// loading port and an alert badge; selecting one shows its voyage.
struct ContentView: View {
    @State private var statuses: [String: ShipStatus] = [:]
    @State private var errors: [String: String] = [:]
    @State private var selection: LivestockShip.ID?
    @State private var search = ""

    /// Ships with alerts first (longest away at the top), then other loaded
    /// ships, then ships still loading, then ships GFW couldn't find.
    private var sortedShips: [LivestockShip] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        let filtered = q.isEmpty ? LivestockShip.all : LivestockShip.all.filter {
            $0.name.lowercased().contains(q) || $0.imo.contains(q)
        }
        func rank(_ s: LivestockShip) -> (Int, Double) {
            if errors[s.id] != nil { return (4, 0) }
            guard let st = statuses[s.id] else { return (3, 0) }
            let days = st.daysSinceLoadingDeparture ?? -1
            return (st.hasWarning ? 0 : (st.voyage != nil ? 1 : 2), -days)
        }
        return filtered.sorted { rank($0) < rank($1) || (rank($0) == rank($1) && $0.name < $1.name) }
    }

    var body: some View {
        NavigationSplitView {
            List(sortedShips, selection: $selection) { ship in
                ShipRow(ship: ship, status: statuses[ship.id], error: errors[ship.id])
            }
            .searchable(text: $search, prompt: "Ship name or IMO")
            .navigationTitle("SeaUs")
            .safeAreaInset(edge: .top) { header }
            .refreshable { await loadAll() }
            .toolbar {
                Button("Refresh", systemImage: "arrow.clockwise") { Task { await loadAll() } }
            }
            .navigationSplitViewColumnWidth(min: 280, ideal: 320)
        } detail: {
            if let id = selection, let ship = LivestockShip.all.first(where: { $0.id == id }) {
                ShipDetailView(ship: ship, current: statuses[ship.id])
                    .id(ship.id)
            } else {
                ContentUnavailableView("Select a ship", systemImage: "ferry",
                                       description: Text("Days since each livestock carrier left its loading port."))
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { FooterView() }
        .frame(minWidth: 800, minHeight: 500)
        .task { await loadAll() }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("After the Headlines").font(.headline)
            Text("Days at sea for every livestock ship").font(.caption).foregroundStyle(.secondary)
            Text(summary).font(.caption2).foregroundStyle(.secondary).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal)
        .padding(.vertical, 6)
    }

    private var summary: String {
        let alerts = statuses.values.filter(\.hasWarning).count
        return "\(statuses.count + errors.count) of \(LivestockShip.all.count) checked · \(alerts) with alerts · \(errors.count) not found in GFW or failed"
    }

    /// Loads every ship, a few at a time so 159 ships don't take minutes
    /// but we also don't flood the GFW API.
    private func loadAll() async {
        let ships = LivestockShip.all
        let maxConcurrent = 8
        await withTaskGroup(of: (String, Result<ShipStatus, Error>).self) { group in
            var next = 0
            func enqueue() {
                guard next < ships.count else { return }
                let ship = ships[next]
                next += 1
                group.addTask { @MainActor in
                    do { return (ship.id, .success(try await ShipStatus.load(ship: ship))) }
                    catch { return (ship.id, .failure(error)) }
                }
            }
            for _ in 0..<maxConcurrent { enqueue() }
            for await (id, result) in group {
                switch result {
                case .success(let status):
                    statuses[id] = status
                    errors[id] = nil
                case .failure(let error):
                    errors[id] = error.localizedDescription
                }
                enqueue()
            }
        }
    }
}

struct ShipRow: View {
    let ship: LivestockShip
    let status: ShipStatus?
    let error: String?

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(ship.name).bold()
                Text("IMO \(ship.imo) · flag \(status?.flag ?? "?")")
                    .font(.caption).foregroundStyle(.secondary)
                if let error {
                    Text(error).font(.caption).foregroundStyle(.red).lineLimit(2)
                } else if let status, let days = status.daysSinceLoadingDeparture {
                    Text("\(Int(days)) days since leaving loading port")
                        .font(.caption).monospacedDigit()
                } else if status != nil {
                    Text("No recent loading departure").font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Loading…").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let status, status.hasWarning {
                let count = status.alerts.filter(\.isWarning).count
                Text("\(count)")
                    .font(.caption.bold()).foregroundStyle(.white)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(.red, in: Capsule())
                    .accessibilityLabel(Text("^[\(count) alert](inflect: true)"))
            }
        }
    }
}

struct FooterView: View {
    var body: some View {
        Text("Powered by Global Fishing Watch. Data ~3 days behind live. Port-visit based: can't see whether animals are on board.")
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
