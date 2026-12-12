import SwiftUI

/// Main screen: list of tracked livestock ships with days since leaving a
/// loading port and an alert badge; selecting one shows its voyage.
struct ContentView: View {
    @State private var statuses: [String: ShipStatus] = [:]
    @State private var errors: [String: String] = [:]
    @State private var selection: LivestockShip.ID?

    var body: some View {
        NavigationSplitView {
            List(LivestockShip.all, selection: $selection) { ship in
                ShipRow(ship: ship, status: statuses[ship.id], error: errors[ship.id])
            }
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
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal)
        .padding(.vertical, 6)
    }

    private func loadAll() async {
        for ship in LivestockShip.all {
            do {
                statuses[ship.id] = try await ShipStatus.load(ship: ship)
                errors[ship.id] = nil
            } catch {
                errors[ship.id] = error.localizedDescription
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
