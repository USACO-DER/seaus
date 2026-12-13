import Foundation

/// No public data says whether animals are on board. SeaUs instead lists clues a
/// person can weigh, each with its source and its weakness. It never gives a verdict.
struct CargoClue: Identifiable {
    let id = UUID()
    let icon: String
    let title: String
    let detail: String
    let source: String
}

enum CargoClues {
    static func make(status: ShipStatus?, heardLive: Bool, info: LiveStatic?,
                     draughts: [DraughtReading], includeLive: Bool) -> [CargoClue] {
        var clues: [CargoClue] = []

        // Clue 1: a stop in a live-export country, which is when loading normally happens.
        if let v = status?.voyage {
            clues.append(CargoClue(
                icon: "arrow.up.bin",
                title: "Stopped \(String(format: "%.1f", v.loadingStayDays)) days in a live-export country",
                detail: "\(v.loadingPort.capitalized), \(Countries.name(v.loadingCountry)), left \(GFWDate.text(v.departure)). Animals are normally loaded on stops like this, but the data can't confirm it happened.",
                source: "Global Fishing Watch port visits"))

            // Clue 2: where it could have unloaded since.
            if v.stops.isEmpty {
                clues.append(CargoClue(
                    icon: "arrow.down.bin",
                    title: "No port stop since leaving",
                    detail: "If animals were loaded, there has been no recorded port where they could have been unloaded.",
                    source: "Global Fishing Watch port visits"))
            } else {
                let list = v.stops.map { "\($0.port.capitalized) (\(Countries.name($0.country)), \(String(format: "%.1f", $0.stayDays)) d)" }
                clues.append(CargoClue(
                    icon: "arrow.down.bin",
                    title: "\(v.stops.count) port \(v.stops.count == 1 ? "stop" : "stops") since leaving",
                    detail: "Animals could have been unloaded at: \(list.joined(separator: ", ")). Port visits don't show unloading.",
                    source: "Global Fishing Watch port visits"))
            }
        }

        guard includeLive else { return clues }

        // Clue 3: draught (how deep the ship sits). Deeper = heavier.
        if let latest = draughts.last {
            if let first = draughts.first, draughts.count > 1, first != latest {
                let change = latest.metres - first.metres
                clues.append(CargoClue(
                    icon: "water.waves",
                    title: String(format: "Draught %.1f m, %@%.1f m since %@", latest.metres, change >= 0 ? "+" : "", change, GFWDate.text(first.date)),
                    detail: change > 0 ? "The ship reports sitting deeper than before, which suggests it is carrying more weight (animals, feed, water or ballast)."
                                       : "The ship reports sitting shallower than before, which suggests it is carrying less weight.",
                    source: "Open Waters live AIS (typed in by the crew; often not updated)"))
            } else {
                clues.append(CargoClue(
                    icon: "water.waves",
                    title: String(format: "Draught %.1f m (first reading)", latest.metres),
                    detail: "Reported \(GFWDate.text(latest.date, time: true)). SeaUs saves every reading; a later change would show whether the ship got heavier or lighter.",
                    source: "Open Waters live AIS (typed in by the crew; often not updated)"))
            }
        } else {
            clues.append(CargoClue(
                icon: "water.waves",
                title: "No draught reading yet",
                detail: heardLive
                    ? "The ship has been heard live, but hasn't sent its static report (with draught) yet. Ships send it every few minutes."
                    : "The ship hasn't been heard by an Open Waters coastal receiver since SeaUs started listening.",
                source: "Open Waters live AIS"))
        }

        // Clue 4: where the crew says it is going.
        if let dest = info?.destination {
            clues.append(CargoClue(
                icon: "signpost.right",
                title: "Crew-reported destination: \(dest)",
                detail: info?.eta.map { "Expected arrival \($0)." } ?? "No arrival time given.",
                source: "Open Waters live AIS (free text typed in by the crew)"))
        }
        return clues
    }
}
