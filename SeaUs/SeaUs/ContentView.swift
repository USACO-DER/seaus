import SwiftUI

struct ContentView: View {
    @State private var voyage: Voyage?
    @State private var status = "Tap to load the voyage"

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button("Load Spiridon II voyage") {
                Task { await load() }
            }
            if let v = voyage {
                Text(v.shipName).font(.title2).bold()
                Text("Left \(v.loadingPort) on \(v.departure.formatted(date: .abbreviated, time: .shortened))")
                    .foregroundStyle(.secondary)
                List(v.stops) { stop in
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
            } else {
                Text(status)
            }
        }
        .padding()
        .frame(minWidth: 600, minHeight: 400)
    }

    func load() async {
        status = "Loading…"
        do {
            let events = try await GFWClient().portVisits(
                vesselId: "d0143ae6c-c63e-287c-5ded-643fb9d8b476",
                from: "2025-08-01", to: "2026-01-20")
            voyage = Voyage.build(shipName: "SPIRIDON II", events: events, loadingCountries: ["URY"])
            if voyage == nil { status = "No loading-port visit found" }
        } catch {
            status = "Error: \(error.localizedDescription)"
        }
    }
}
