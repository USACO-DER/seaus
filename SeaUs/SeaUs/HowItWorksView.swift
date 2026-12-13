import SwiftUI

/// The start screen: what SeaUs is, where each piece of data comes from, what it
/// is doing right now, and what it can't see.
struct HowItWorksView: View {
    let model: FleetModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("SeaUs").font(.largeTitle.bold())
                    Text("After the Headlines: days at sea for every livestock ship")
                        .font(.title3).foregroundStyle(.secondary)
                }
                Text("When a livestock ship is refused entry or held offshore, thousands of animals can be stuck on board for weeks. These cases usually become public only when someone notices. SeaUs counts the days for the whole fleet from public data, and flags ships that may be stuck.")

                Text("How it works").font(.title2.bold())
                StepCard(number: 1, icon: "list.bullet.rectangle",
                         title: "The ships",
                         text: "The \(LivestockShip.all.count) livestock carriers in the Global Livestock Fleet Report 2026, identified by IMO number. Every IMO was verified; 150 are found in Global Fishing Watch.",
                         source: "Robin des Bois, Animal Welfare Foundation, Tierschutzbund Zürich")
                StepCard(number: 2, icon: "building.columns",
                         title: "Where they have been",
                         text: "Every port visit in the last \(Int(ShipStatus.lookbackDays)) days, built from AIS ship signals. About 3 days behind live.",
                         source: "Global Fishing Watch")
                StepCard(number: 3, icon: "clock.badge.exclamationmark",
                         title: "The count and the flags",
                         text: "Day 0 is when the ship last left a live-export country. SeaUs flags a stop of \(Int(VoyageStop.heldThresholdDays))+ days outside those countries (\"held\") and \(Int(ShipStatus.longVoyageDays))+ days since leaving (\"long voyage\").",
                         source: "SeaUs (thresholds are rough guesses from past strandings)")
                StepCard(number: 4, icon: "dot.radiowaves.left.and.right",
                         title: "Right now",
                         text: "Live position, speed, crew-reported destination and draught, heard by coastal receivers around each ship's last known port. Coverage found in: \(LiveAIS.coveredAreas.joined(separator: ", ")).",
                         source: "Open Waters live AIS")
                StepCard(number: 5, icon: "newspaper",
                         title: "Who is paying attention",
                         text: "For every flagged ship, SeaUs searches the news for the ship's name with a livestock word. A ship that looks stuck but has no news coverage may be in a blind spot.",
                         source: "Google News search (English, last 12 months)")

                GroupBox {
                    VStack(alignment: .leading, spacing: 6) {
                        if model.isLoading {
                            Text("Checking ship \(model.checked) of \(model.total) with Global Fishing Watch…")
                            FleetProgressBar(fraction: Double(model.checked) / Double(max(model.total, 1)))
                        } else {
                            Label("\(model.statuses.count) ships checked, \(model.alertCount) with alerts, \(model.errors.count) not found in GFW.",
                                  systemImage: "checkmark.circle")
                        }
                        LiveStatusLabel(live: model.live)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } label: {
                    Text("What SeaUs is doing right now")
                }

                GroupBox("What SeaUs can't see") {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("• Whether animals are on board. No public data shows cargo; SeaUs shows clues instead.")
                        Text("• The last ~3 days of port visits (Global Fishing Watch delay).")
                        Text("• Live positions far from coastal receivers. No coverage found in the \(LiveAIS.noCoverage.joined(separator: ", ")).")
                        Text("• Ships not in the NGO report, or the 9 report ships missing from Global Fishing Watch.")
                        Text("• News in other languages, NGO alerts or authority action. \"No news found\" means no English Google News results, not proof nobody is acting.")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                Label("Pick a ship on the left. Ships with alerts are at the top.", systemImage: "arrow.left")
                    .font(.headline)
            }
            .padding(24)
            .frame(maxWidth: 760, alignment: .leading)
        }
    }
}

struct StepCard: View {
    let number: Int
    let icon: String
    let title: String
    let text: String
    let source: String

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Text("\(number)")
                .font(.title2.bold()).foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(.tint, in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Label(title, systemImage: icon).font(.headline)
                Text(text)
                Text("Source: \(source)").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// A progress bar drawn purely in SwiftUI. On macOS, ProgressView is backed by a
/// native NSProgressIndicator; updating it ~159 times in a few seconds while it
/// was swapped in and out of the layout triggered an AppKit constraint-loop crash
/// ("more Update Constraints in Window passes than there are views").
struct FleetProgressBar: View {
    let fraction: Double

    var body: some View {
        Capsule()
            .fill(.quaternary)
            .overlay(alignment: .leading) {
                Capsule()
                    .fill(.tint)
                    .scaleEffect(x: min(max(fraction, 0), 1), y: 1, anchor: .leading)
            }
            .frame(height: 6)
            .accessibilityElement()
            .accessibilityLabel("Fleet check progress")
            .accessibilityValue("\(Int(fraction * 100)) percent")
    }
}

/// One-line description of the live AIS connection.
struct LiveStatusLabel: View {
    let live: LiveAIS

    var body: some View {
        switch live.connection {
        case .off:
            Label("Live AIS: starts after the fleet check", systemImage: "antenna.radiowaves.left.and.right.slash")
                .foregroundStyle(.secondary)
        case .connecting:
            Label("Live AIS: connecting to Open Waters…", systemImage: "antenna.radiowaves.left.and.right")
        case .listening:
            Label("Live AIS: listening · \(live.messagesHeard.formatted()) ship messages heard · \(live.fleetShipsHeard) livestock ships heard",
                  systemImage: "dot.radiowaves.left.and.right")
                .foregroundStyle(.green)
        case .failed(let reason):
            Label("Live AIS: connection problem (\(reason)), retrying", systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange)
        }
    }
}

/// The activity feed: a plain-English log of each step, newest first.
struct ActivityLogView: View {
    let model: FleetModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("What SeaUs is doing").font(.headline).padding([.horizontal, .top]).padding(.bottom, 6)
            // Plain SwiftUI (not List): on macOS a List here is an NSTableView whose
            // minimum width changed with every new entry, which made the inspector
            // column resize in a loop and crashed AppKit during the fleet check.
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(model.log) { entry in
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: icon(entry.kind)).foregroundStyle(color(entry.kind)).frame(width: 16)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(entry.text).font(.callout)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(entry.date.formatted(date: .omitted, time: .standard))
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal)
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func icon(_ kind: FleetModel.LogEntry.Kind) -> String {
        switch kind {
        case .step: "list.number"
        case .ship: "ferry"
        case .alert: "exclamationmark.triangle.fill"
        case .live: "dot.radiowaves.left.and.right"
        case .news: "newspaper"
        case .error: "questionmark.circle"
        }
    }

    private func color(_ kind: FleetModel.LogEntry.Kind) -> Color {
        switch kind {
        case .step: .accentColor
        case .ship: .secondary
        case .alert: .red
        case .live: .green
        case .news: .purple
        case .error: .orange
        }
    }
}
