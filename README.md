# SeaUs: After the Headlines

**Days at sea for every livestock ship.** Built for the Blind Spot hackathon.

Strandings make the news for a week. The ships keep sailing after the headlines. SeaUs keeps counting.

SeaUs is a SwiftUI app (macOS + iOS) that follows livestock carriers. These are often old converted cargo ships that carry live cattle and sheep across oceans. Using Global Fishing Watch port-visit data, it shows how many days each ship has been away from its loading port, lists every stop since, and flags ships held for a long time outside port.

## Why it matters

When a livestock ship is turned away or held offshore, thousands of animals can be stuck on board for weeks. That happened with the Spiridon II off Turkey in 2025, the Karim Allah and Elbeik in 2020–21, and the MV Bahijah in 2024. Most of these cases come to light only after journalists or NGOs notice. Nobody publicly counts the days for the whole fleet once the story fades. SeaUs is a rough first attempt at that.

## What it does

- **Ship list:** all 159 livestock carriers from the NGO fleet report. Each row shows the ship's flag, days since it left a loading port, and a red badge if any alert is active. Ships with alerts come first, and you can search by name or IMO.
- **Voyage detail:** shows the timeline of stops since the last loading departure (day of arrival, days stayed) and a map. Stops of 7 days or more are red, and the loading port is green.
- **Alerts:**
  - **Held:** a stop of 7 days or more outside the ship's loading countries.
  - **Long voyage:** 21 days or more since the ship left a loading country.
  - **Data note:** the date the latest port visit in the data ended.
- **"After the Headlines" replay:** re-runs the same logic on the 2025 Spiridon II voyage. The ship left Montevideo on 20 Sep 2025 and arrived off Bandirma, Turkey on 22 Oct. SeaUs would have flagged it on **29 Oct 2025**, after 7 days held. It stayed 23.7 days. A later 51-day stop at Beirut is shown too; SeaUs does not claim to know why it was so long.
- **Debug menu:** shows the raw GFW JSON for port visits, vessel search and AIS gaps, so fields can be checked instead of guessed.

## How to run

1. Get a free API token from [Global Fishing Watch](https://globalfishingwatch.org/our-apis/).
2. Create `SeaUs/Secrets.swift` (it is gitignored, so never commit it):

   ```swift
   enum Secrets {
       static let gfwToken = "YOUR_GFW_TOKEN"
       static let openWatersToken = "YOUR_OPEN_WATERS_TOKEN" // not used yet
   }
   ```

   Add it to the SeaUs target if Xcode doesn't do so automatically. Don't add a second `enum Secrets` anywhere else, or the build breaks.
3. Open the SeaUs Xcode project, choose **My Mac** (or an iOS simulator) and run. The app needs App Sandbox > Outgoing Connections (Client), which is already enabled.

### Adding ships

The 159 report ships live in `SeaUs/SeaUs/FleetReport2026.swift`, which is generated from the report's Appendix 1. To add a ship that isn't in the report, add a `LivestockShip(name:imo:)` entry in `Ships.swift`, using a real IMO number. You can leave `gfwVesselId` empty: the app looks up the ship's current GFW identity from its IMO, accepting only identities whose IMO matches exactly. You can also set `loadingCountries` (ISO3 codes) for each ship. The default is URY, BRA, ROU, ESP, FRA, IRL, PRT, HRV, AUS, COL, SOM, SDN, DJI.

## Data sources and attribution

- **Powered by [Global Fishing Watch](https://globalfishingwatch.org/).** The app uses the GFW API v3: vessel identity search and `public-global-port-visits-events`. GFW data is used under GFW's terms and attribution requirements.
- **Ship list:** the 159 maritime livestock carriers in Appendix 1 of [The Global Livestock Fleet (2026)](https://www.animal-welfare-foundation.org/files/user_upload/GlobalLivestockFleetReport2026-EN.pdf) by Robin des Bois, Animal Welfare Foundation and Tierschutzbund Zürich. Every IMO was checked: valid check digit, matches the ship's profile in the report, and cross-checked with GFW. 150 are found in GFW and 9 are not. Details are in [docs/FLEET_VERIFICATION.md](docs/FLEET_VERIFICATION.md).

## Limitations (what it can't do yet)

- **No cargo data.** SeaUs counts days since the ship *left a loading port*, not days animals have been on board. It can't see loading or discharge, or whether the ship is empty.
- **About 3 days behind live.** GFW events lag real time, so a ship that left port yesterday may still show as in port.
- **Port visits only.** Between port visits, "at sea" may also mean the ship's AIS wasn't received. Live AIS from coastal receivers doesn't cover the open ocean.
- **AIS gaps ("went dark")** aren't decoded yet. The dataset name works, but it returned no events for our test ship, so its fields are unverified.
- **The ship list depends on an NGO report.** Ships missing from it are invisible to SeaUs. 9 of its 159 IMOs aren't in GFW at all. Several more haven't sent AIS under their IMO for years, so they show no recent data.
- **"Held" doesn't mean stranded.** Many long stops are at discharge ports, where the animals may already be off the ship.
- **The thresholds are guesses.** 7 days held and 21 days voyage are rough, informed by past strandings, not official standards.
- **Loading countries are a default guess for each ship.** If a ship loads somewhere outside its set, the voyage clock starts at the wrong place.
- **Not checked independently.** The Spiridon II timeline matches news reports roughly but not exactly: a vet quoted on 12 Nov 2025 said "day 56", and our clock gives about 52–55.

## Next steps

- Per-ship loading countries, starting with the Indonesian domestic carriers that have no voyage clock today.
- Backtest the thresholds on past strandings (Karim Allah, Elbeik, MV Bahijah) and on normal voyages.
- Live positions via Open Waters AIS (aisstream-compatible, 50-MMSI limit) to close the 3-day lag.
- Decode AIS gap events once their fields are verified.
- Heat-stress risk from weather along the route.
- Notifications when a ship crosses a threshold.

## AI assistance

This project was built with help from Claude (Anthropic) running in Xcode. Claude wrote most of the Swift code: paging, vessel resolver, status logic, UI and map. It also verified results against live GFW responses and drafted this README. The idea, ship selection, thresholds, test case and every factual claim about ships were set and checked by the human author. Ship identifiers come only from GFW responses or the author, never from the AI.

## License

MIT, see [LICENSE](LICENSE).
