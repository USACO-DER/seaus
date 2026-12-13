# SeaUs: After the Headlines

**Days at sea for every livestock ship.** Built for the Blind Spot hackathon.

Strandings make the news for a week. The ships keep sailing after the headlines. SeaUs keeps counting.

SeaUs is a SwiftUI app (macOS + iOS) that follows all 159 livestock carriers in the NGO Global Livestock Fleet Report 2026. These are often old converted cargo ships that carry live cattle and sheep across oceans. For each ship it:
- counts the days since it left a live-export country;
- lists every port stop since;
- flags ships held a long time outside port;
- adds live AIS position, destination and draught where a coastal receiver can hear the ship.

## Why it matters

When a livestock ship is turned away or held offshore, thousands of animals can be stuck on board for weeks. That happened with the Spiridon II off Turkey in 2025, the Karim Allah and Elbeik in 2020–21, and the MV Bahijah in 2024. Most of these cases come to light only after journalists or NGOs notice. Nobody publicly counts the days for the whole fleet once the story fades. SeaUs is a rough first attempt at that: an independent, early signal from public data.

## How it works (what you see when it runs)

The app opens on a **How it works** screen, and an **activity feed** narrates each step in plain English as it happens.

1. **The ships:** 159 IMO numbers from the NGO fleet report, each one verified ([docs/FLEET_VERIFICATION.md](docs/FLEET_VERIFICATION.md)).
2. **Where they've been:** for each ship, SeaUs asks Global Fishing Watch for its identity (IMO → GFW vessel ID and MMSI) and its port visits over the last 150 days. Eight ships are checked at a time.
3. **The count and the flags:**
   - **Day 0** is the end of the ship's last port visit in a live-export country.
   - **Held:** a stop of 7 days or more outside those countries.
   - **Long voyage:** 21 days or more since leaving.
4. **Right now:** SeaUs connects to Open Waters live AIS and listens in small areas around each ship's last known port. When a fleet ship is heard, SeaUs shows its position, speed, navigation status, crew-reported destination and draught.
5. **Who is paying attention:** for every flagged ship, SeaUs searches Google News for the ship's name plus a livestock word and a ship word (English, last 12 months). Headlines without a livestock or shipping word are dropped. Ships that look stuck but have no coverage get a purple **"No news"** chip and their own filter, **"Flagged, no news"**. In the first run, about two-thirds of flagged ships had no coverage found.

## What you can do in the app

- **Fleet list:**
  - Ships with alerts come first, with the longest away at the top.
  - Each row shows the day count, the loading port and chips for "Held N d", "Long voyage" and "Live …".
  - Filter by All, Alerts or Heard live, and search by name or IMO.
- **Ship page**, read top to bottom, with the data source named on every card:
  - the day count, and what "Day 0" means;
  - alerts, each with a plain explanation of why it matters;
  - "Right now: live AIS";
  - **cargo clues** (see below);
  - a map of the stops: loading port green, held stops red, live position purple;
  - the full voyage timeline.
- **"After the Headlines" replay (Spiridon II):** re-runs today's logic on the 2025 voyage.
  - The ship left Montevideo on 20 Sep 2025 and arrived off Bandirma, Turkey on 22 Oct.
  - SeaUs would have flagged it on **29 Oct 2025**, after 7 days held. It stayed 23.7 days.
  - A later 51-day stop at Beirut is shown too; SeaUs does not claim to know why it was so long.
- **Debug menu:** shows the raw GFW JSON for port visits, vessel search and AIS gaps, so fields can be checked instead of guessed.

## Cargo: clues, not proof

No public data says whether animals are on board. Instead of guessing, SeaUs lists clues, each with its source and weakness:

| Clue | Source | Weakness |
|---|---|---|
| How long the ship stopped in a live-export country before Day 0 (when loading normally happens) | GFW port visits | Doesn't confirm loading happened |
| Every port stop since, i.e. places it could have unloaded | GFW port visits | Port visits don't show unloading |
| **Draught** (how deep the ship sits), saved over time so changes show: deeper means heavier | Open Waters AIS | Typed in by the crew, often not updated; ballast also changes it |
| Crew-reported destination and ETA | Open Waters AIS | Free text, often stale |

## How to run

1. Get API tokens from [Global Fishing Watch](https://globalfishingwatch.org/our-apis/) and Open Waters (`ais.openwaters.io`).
2. Create `SeaUs/Secrets.swift` (it is gitignored, so never commit it):

   ```swift
   enum Secrets {
       static let gfwToken = "YOUR_GFW_TOKEN"
       static let openWatersToken = "YOUR_OPEN_WATERS_TOKEN"
   }
   ```

   Add it to the SeaUs target if Xcode doesn't do so automatically. Don't add a second `enum Secrets` anywhere else, or the build breaks.
3. Open the SeaUs Xcode project, choose **My Mac** (or an iOS simulator) and run. The app needs App Sandbox > Outgoing Connections (Client), which is already enabled.

The first fleet check can take a few minutes, and later launches are much faster. Live AIS starts once the check finishes. Ships report their position every few seconds to minutes, and their static data (with draught) only every few minutes. Last-heard positions and draught history are saved between runs.

### Adding ships

The 159 report ships live in `SeaUs/SeaUs/FleetReport2026.swift`, which is generated from the report's Appendix 1. To add a ship that isn't in the report, add a `LivestockShip(name:imo:)` entry in `Ships.swift`, using a real IMO number. The app looks up the ship's current GFW identity from its IMO, accepting only identities whose IMO matches exactly. You can set `loadingCountries` (ISO3 codes) for each ship. The default is URY, BRA, ROU, ESP, FRA, IRL, PRT, HRV, AUS, COL, SOM, SDN, DJI.

## Data sources and attribution

- **Powered by [Global Fishing Watch](https://globalfishingwatch.org/).** The app uses the GFW API v3: vessel identity search and `public-global-port-visits-events`. GFW data is used under GFW's terms and attribution requirements.
- **News attention:** Google News RSS search (`news.google.com/rss/search`), English only, cached for 24 hours. SeaUs only counts and links headlines; it doesn't treat their content as data.
- **Live AIS from Open Waters (`ais.openwaters.io`)** (`wss://ais.openwaters.io/v0/stream`, aisstream-compatible), received by coastal stations.
- **Ship list:** the 159 maritime livestock carriers in Appendix 1 of [The Global Livestock Fleet (2026)](https://www.animal-welfare-foundation.org/files/user_upload/GlobalLivestockFleetReport2026-EN.pdf) by Robin des Bois, Animal Welfare Foundation and Tierschutzbund Zürich. Every IMO was checked: valid check digit, matches the ship's profile in the report, and cross-checked with GFW. 150 are found in GFW and 9 are not.

### How live AIS was set up (tested 2026-12-13)

- **A filter of 50 MMSIs delivered no messages**, even for a ship that was transmitting. A 3-MMSI filter did work.
- **Large region boxes delivered thousands of messages but rarely our ships** (1 fleet ship in 3 minutes).
- **Small boxes around each fleet ship's last known GFW port heard 6–12 fleet ships within minutes.** SeaUs uses these, about 60 areas, and matches MMSIs itself.
- **Coverage was found in:** Eastern Mediterranean, Sea of Marmara, Spain, Canary Islands, southern Brazil, Uruguay.
- **No coverage was found in:** Red Sea, northern Brazil, Romania / Black Sea, Libya.

## Limitations (what it can't do yet)

- **No cargo data.** SeaUs counts days since the ship *left a loading port*, not days animals have been on board. Cargo clues are clues, not proof.
- **About 3 days behind live** for port visits (GFW). Live AIS closes that gap only for ships near a coastal receiver.
- **Live AIS is coastal only.** "Not heard" doesn't mean at sea, and the open ocean and some regions have no coverage.
- **AIS gaps ("went dark")** aren't decoded yet. The dataset name works, but it returned no events for our test ship, so its fields are unverified.
- **The ship list depends on an NGO report.** Ships missing from it are invisible to SeaUs. 9 of its 159 IMOs aren't in GFW at all, and several more haven't sent AIS under their IMO for years.
- **"No news found" isn't proof a ship is ignored.** It means no English Google News results. Local-language coverage, NGO alerts and authority action can be missed. Ship names are often ordinary words, so headlines are shown for a person to judge. Google News RSS isn't an official API and could change. GDELT, a multilingual alternative, rate-limited every request during testing, so it isn't used yet.
- **"Held" doesn't mean stranded.** Many long stops are at discharge ports, where the animals may already be off the ship.
- **The thresholds are guesses.** 7 days held and 21 days voyage are rough, informed by past strandings, not official standards.
- **Loading countries are a default guess for each ship.** The Indonesian domestic carriers get no voyage clock.
- **Not checked independently.** The Spiridon II timeline matches news reports roughly but not exactly: a vet quoted on 12 Nov 2025 said "day 56", and our clock gives about 52–55.

## Next steps

- Backtest the thresholds on past strandings (Karim Allah, Elbeik, MV Bahijah) and on normal voyages.
- An always-on collector, so live AIS and draught history build up even when the app is closed.
- Notifications, a public daily list, or a feed for NGOs when a ship crosses a threshold.
- Per-ship loading countries, starting with the Indonesian domestic carriers.
- Decode AIS gap events once their fields are verified.
- Heat-stress risk from weather along the route.

## AI assistance

This project was built with help from Claude (Anthropic) running in Xcode. Claude wrote most of the Swift code: paging, vessel resolver, status logic, live AIS, cargo clues, UI and map. Claude also:
- extracted the 159-ship list from the NGO report PDF with a script and verified it (check digits, report profiles, GFW);
- tested the live AIS options against real responses;
- drafted this README.

The idea, the choice of data sources, the thresholds and the test case were set by the human author, who reviews the claims. Ship identifiers come only from the NGO report or GFW responses, never invented.

## License

MIT, see [LICENSE](LICENSE).
