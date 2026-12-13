# SeaUs product guide

What SeaUs does, how each part works, and what to change when. Written for a product owner; for setup see the [README](../README.md).

Covers the code as of 13 Dec 2026 (commit `8deb7f7`).

---

## 1. The product in one minute

- **Problem:** when a livestock ship is refused at port or held offshore, thousands of animals can be stuck on board for weeks. The public usually learns of it late, from journalists or NGOs, and nobody keeps counting once the story fades.
- **What SeaUs does:** follows all 159 livestock carriers in the NGO *Global Livestock Fleet Report 2026*. For each ship it counts days since it left a live-export country, lists every port stop since, flags ships held a long time, and adds a live position when a coastal receiver hears the ship.
- **Who it's for:** animal-welfare NGOs, journalists, port or veterinary authorities, and the interested public.
- **What it is not:** proof of cargo or a welfare verdict. No public data shows whether animals are on board, so SeaUs shows *signals and clues*, always with their source.
- **Platform:** SwiftUI app for macOS and iOS. It has no server and runs entirely on the user's device using free public APIs.

## 2. What happens when the app opens

1. **Load the list:** the 159 ships from the NGO report, keyed by IMO number (`FleetReport2026.swift`).
2. **Check each ship with Global Fishing Watch (GFW), 8 at a time:**
   - **Identity:** look up the IMO and keep only identities whose IMO matches exactly. The newest is the ship's current GFW vessel ID and its MMSI (radio ID).
   - **History:** fetch every port visit in the last 150 days, following pages until done.
   - **Status:** compute the day count, current state and alerts (section 3).
   - **Narrate:** write one plain-English line per ship to the activity feed.
3. **When all ships are checked:** draw small listening areas around each ship's last known port (plus anywhere it was heard live before) and open one live AIS connection to Open Waters.
4. **While running:** every message from a fleet ship updates its live position, destination and draught. These are saved to disk, so the history survives restarts.

The first check takes a few minutes. The **Refresh** button repeats steps 2–3.

## 3. The rules (core logic)

| Concept | Rule | Where in code |
|---|---|---|
| **Loading countries** | Ports where animals are normally loaded. Default: URY, BRA, ROU, ESP, FRA, IRL, PRT, HRV, AUS, COL, SOM, SDN, DJI. Indonesia is excluded on purpose (domestic routes), and each ship can have its own list. | `LivestockShip.defaultLoadingCountries` |
| **Day 0** | The **end** of the ship's last port visit in a loading country. | `Voyage.build` |
| **Day count** | Days from Day 0 to now (or to the end of a replay window). Means "days since leaving a loading port", **not** "days animals on board". | `ShipStatus.daysSinceLoadingDeparture` |
| **Stops** | Every port visit after Day 0, with arrival day and length of stay. | `VoyageStop` |
| **Held** (red alert) | Any stop of **7+ days** outside loading countries. The alert dates from arrival + 7 days. | `VoyageStop.heldThresholdDays`, `heldSince` |
| **Long voyage** (orange alert) | **21+ days** since Day 0. | `ShipStatus.longVoyageDays` |
| **Notes** (grey, not alerts) | Data freshness, or "no loading departure in the window". | `ShipAlert.Kind.note` |
| **Current state** | "In port" if the latest visit ends within 3 days of now (GFW can't see the departure yet); otherwise "left X on date, no port visit since"; or "no data". | `ShipStatus.compute` |
| **No clock** | A ship with no loading-country visit in 150 days gets no day count, only a note. | `Voyage.build` returns nil |
| **Not found** | An IMO with no exact match in GFW shows as an error row. SeaUs never guesses by name. | `VesselResolver.currentIdentity` |

**Thresholds are guesses** informed by past strandings, not official standards.

## 4. Features, screen by screen

### Fleet list (left column)
- **Header:** title, progress bar while checking ("Checking 42 of 159"), summary ("150 checked · 33 with alerts · 9 not in GFW"), and live AIS status.
- **Filters:** All / Alerts / Heard live, plus search by name or IMO.
- **Order:**
  1. ships with alerts, longest away first;
  2. ships with a voyage and no alert;
  3. checked ships with no voyage;
  4. ships still loading;
  5. ships not found.
- **Each row:** day count (red if alerted), name, "since leaving <port>, <country>", flag, and chips: **Held N d** (the longest held stop) or **Long voyage**, and **Live <time ago>**.
- **Footer:** the "Powered by Global Fishing Watch" attribution and the main limits.
- **Toolbar:** How it works, Refresh, Show/Hide activity.

### How it works (start screen)
The four steps (ships, port visits, count and flags, live AIS), each naming its source. Also a live "What SeaUs is doing right now" box and a "What SeaUs can't see" list.

### Ship page (right column), top to bottom
1. **Title:** name, IMO, flag.
2. **Now / 2025 replay switch** (Spiridon II only, see below).
3. **The count:** the big day number, what Day 0 was, and the current state line.
4. **Alerts:** each warning with a one-line "why this matters", then the grey notes.
5. **Right now: live AIS:** last heard time, position, speed, navigation status, and the crew-reported destination and ETA. Otherwise it explains why the ship isn't heard.
6. **Cargo clues:** see section 5.
7. **Map:** loading port green, normal stops blue, held stops red, live position purple.
8. **Voyage timeline:** Day 0, then each stop with its day and length of stay; held stops are red.
9. **Debug menu (toolbar):** raw GFW JSON for port visits, vessel search and AIS gaps, used to check fields instead of guessing.

### "After the Headlines" replay (Spiridon II)
Re-runs today's rules on 1 Aug 2025 – 20 Jan 2026. The ship left Montevideo on 20 Sep 2025 and arrived off Bandırma, Türkiye on 22 Oct. The banner states **SeaUs would have flagged it on 29 Oct 2025**. The ship stayed 23.7 days, and the later 51-day Beirut stop is shown without claiming why.

### Activity feed (right panel)
A newest-first, plain-English log of every step, ship result, alert, live sighting and error, capped at 400 lines.

## 5. Cargo clues (never a verdict)

| Clue | Source | Weakness |
|---|---|---|
| Days stopped in the loading country before Day 0 | GFW port visits | Doesn't confirm loading |
| Every stop since, i.e. where it could have unloaded | GFW port visits | Port visits don't show unloading |
| **Draught** (how deep the ship sits) and its change over time | Open Waters AIS | Typed in by the crew and often stale; ballast also changes it |
| Crew-reported destination and ETA | Open Waters AIS | Free text, often stale |

A draught reading is saved when it changes by 0.1 m or more, or every 12 hours, so changes show up over days. Replay mode shows only the first two clues.

## 6. Live AIS: how it listens

- **Connection:** one WebSocket to `wss://ais.openwaters.io/v0/stream` (aisstream-compatible), asking only for position and static-data messages.
- **Where it listens:**
  - Each ship's last known port is rounded to a 1°×1° grid cell, padded by 0.5°, giving about 60 areas.
  - SeaUs matches MMSIs itself, because a 50-MMSI filter returned nothing in testing.
- **Reliability:** it reconnects after 5 seconds if dropped. The token is sent in the subscription and never logged.
- **Saved on device:** last positions, static reports and draught history, in `Application Support/SeaUs/live-ais.json`.
- **Coverage found:** Eastern Mediterranean, Sea of Marmara, Spain, Canary Islands, southern Brazil, Uruguay.
- **None found:** Red Sea, northern Brazil, Romania / Black Sea, Libya.
- **Meaning of silence:** "Not heard" does not mean at sea.

## 7. Data sources and dependencies

| Source | Used for | Terms / limits |
|---|---|---|
| GFW API v3 `vessels/search` (`public-global-vessel-identity`) | IMO → GFW vessel ID, MMSI, flag | Free, non-commercial; attribution required |
| GFW API v3 `events` (`public-global-port-visits-events`) | Port visits | About 3 days behind live |
| Open Waters live AIS | Live position, destination, draught | Free personal token; coastal receivers only |
| *The Global Livestock Fleet* (2026), Appendix 1 | The 159 ships | Extracted by script and verified ([FLEET_VERIFICATION.md](FLEET_VERIFICATION.md)) |

- **Keys:** both tokens live only in `Secrets.swift`, which is gitignored and never committed.
- **Packages:** none from third parties, only Foundation, SwiftUI and MapKit.
- **Network:** a GFW request is retried once after 2 s on HTTP 422, 429 or 5xx.

## 8. Code map: every file and function

| File | What it does | Key types and functions |
|---|---|---|
| `SeaUsApp.swift` | App entry | `SeaUsApp`: one window showing `ContentView` |
| `Secrets.swift` *(not in repo)* | API tokens | `Secrets.gfwToken`, `Secrets.openWatersToken` |
| `GFWClient.swift` | All GFW HTTP calls | `getData` (auth, one retry, clear errors) · `eventsQuery` · `portVisits` (pages via `nextOffset`, with a guard against looping) |
| `Voyage.swift` | Port-visit data and voyage building | `PortVisitEvent` (`startDate`, `endDate`, `placeName`, `country`, `stayDays`) · `GFWDate` (`parse`, `day`, `text`, all UTC) · `VoyageStop` (`heldTooLong`, `heldSince`) · `Voyage.build`, `firstHeldAlert` |
| `ShipStatus.swift` | Status "now" and alerts | `ShipStatus.compute` (state + alerts) · `ShipStatus.load` (resolve, fetch, compute) · `ShipAlert` · constants `dataLagDays`, `longVoyageDays`, `lookbackDays` |
| `Ships.swift` | The ship model and identity lookup | `LivestockShip` · `all`, `spiridon`, `spiridonReplay`, `knownVesselIds` · `VesselResolver` actor: `currentIdentity(imo:)` (exact IMO, newest identity, cached in memory) and `vesselId(for:)` |
| `FleetReport2026.swift` | The 159 ships | Generated list; don't edit by hand |
| `Countries.swift` | ISO3 → country name | `Countries.name` |
| `FleetModel.swift` | App state and orchestration | `loadAll` (8 at a time, then starts live AIS) · `narrate` · `add` (feed) · `statuses`, `errors`, `checked`, `alertCount` |
| `LiveAIS.swift` | Live AIS stream | `boxes(around:)` · `start` / `stop` · `connect` (auto-reconnect) · `handle` (decode, match MMSI, update) · `recordDraught` · `save` / `loadFromDisk` · `LivePosition.navStatusText` |
| `CargoClues.swift` | Builds the clue list | `CargoClues.make` |
| `ContentView.swift` | Main window and fleet list | `ContentView` (filters, ranking, header, toolbar, auto-load on launch) · `ShipRow` · `Chip` · `FooterView` |
| `HowItWorksView.swift` | Start screen and status widgets | `HowItWorksView` · `StepCard` · `LiveStatusLabel` · `ActivityLogView` |
| `ShipDetailView.swift` | Ship page | `ShipDetailView` (sections, replay, debug) · `Card` · `TimelineRow` · `StopsMap` · `DebugJSON` / `DebugJSONView` |

## 9. Settings you can change

| Setting | Default | Where |
|---|---|---|
| Held threshold | 7 days | `VoyageStop.heldThresholdDays` (`Voyage.swift`) |
| Long-voyage threshold | 21 days | `ShipStatus.longVoyageDays` |
| Look-back window | 150 days | `ShipStatus.lookbackDays` |
| Assumed GFW lag | 3 days | `ShipStatus.dataLagDays` |
| Default loading countries | 13 countries | `LivestockShip.defaultLoadingCountries` (`Ships.swift`) |
| Per-ship loading countries | Default | `loadingCountries` on a `LivestockShip` |
| Ships checked at once | 8 | `FleetModel.loadAll` |
| Replay window | 2025-08-01 → 2026-01-20 | `LivestockShip.spiridonReplay` |
| Live listening area size | 1° cell + 0.5° padding | `LiveAIS.boxes(around:)` |
| Draught saving | 0.1 m change or 12 h | `LiveAIS.recordDraught` |
| Adding a ship | Report list only | Append `LivestockShip(name:imo:)` in `Ships.swift` using a real IMO |

## 10. Results so far

**Full-fleet run (12 Dec 2026, 150-day window):**
- 150 of 159 ships found in GFW.
- 115 have a loading departure.
- 33 have alerts: 32 long voyage and 13 held (some ships have both).
- 35 have no loading departure, mostly Indonesian domestic carriers.

**Spiridon II check:** the clock gives about day 52–55 on 12 Nov 2025; a vet quoted in the news that day said "day 56".

**Live AIS test (13 Dec 2026):** 6–12 fleet ships heard within minutes.

## 11. Limitations and product risks

- **False alarms:** "Held" often means normal unloading at discharge ports such as Tartus, Beirut, Tripoli or Jeddah.
- **Missed cases:**
  - ships not in the NGO list;
  - the 9 IMOs not in GFW;
  - ships sending AIS without their IMO;
  - ships whose loading country isn't in their list.
- **Lag:** port visits are about 3 days behind live, and live AIS fills the gap only near coasts.
- **No cargo data:** clues only.
- **Unbuilt:** AIS gap ("went dark") events. The dataset name works, but its fields are unverified.
- **Fragile dependencies:** free tiers and terms could change. GFW is non-commercial; Open Waters personal tokens have small limits.
- **No backend:** nothing runs while the app is closed, and GFW results are re-fetched each session.

## 12. Next steps (suggested priority)

1. **Backtest the thresholds** on Karim Allah, Elbeik and MV Bahijah, and on normal voyages, to measure false alarms.
2. **An always-on collector:** a small server or scheduled job so alerts and draught history build up without the app open.
3. **Alerts out:** notifications, a public daily list or an NGO feed when a ship crosses a threshold.
4. **Better loading-country data** per ship, starting with the Indonesian carriers.
5. **AIS gap events** once their fields are verified.
6. **Heat-stress risk** from weather along the route.
