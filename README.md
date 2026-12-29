# Tipoff

A small macOS basketball companion with typed speech-bubble game updates, favourite-team settings, weekly games, standings, player averages and a frozen weekly injury snapshot. Built with Swift, WebKit, HTML/CSS/JavaScript and Apple's system frameworks. No server or external packages. Summaries run locally using Apple Intelligence; no API key, paid AI service or Python backend is required.

## Run

Open `Tipoff.app`. Choose a favourite team and save it. The basketball opens a speech bubble on launch and types out that team's game on today's **local** calendar date, including its start time, status and watchability analysis. Team logos appear above the message. No confirmed game in a fresh schedule shows a rest day; missing or stale data is labelled separately.

- Drag the basketball to reposition it; the position is saved.
- Click the basketball to open or close its bubble. Closing the bubble leaves the ball on screen.
- Show all skips typing. Reopening the bubble replays the message; reduced-motion preferences show the full text immediately.
- Closing settings keeps the companion running. Use Settings in the bubble to change your team.
- Hide removes the companion; the basketball menu bar icon → Show Widget restores it and opens the bubble.
- Quit Tipoff or Exit Tipoff closes the entire app.

The widget checks on launch/wake, at local-day rollover, and hourly while running. Automatic launch at login is not implemented. The widget now includes a simple rules-based watch recommendation.

## Project structure

```text
Tipoff.app                 Generated application; do not edit its contents
src/
  index.html, app.js       Team settings, confirmation and weekly view
  styles.css               Settings-page layout and loading animation
  widget.html/.js/.css     Basketball, speech bubble and typewriter animation
  base.css                 Shared palette, typography and accessibility styles
  assets -> ../assets     Local-browser preview link; no duplicated images
macos/
  main.swift               App lifecycle, menu controls and shared refresh bridge
  Widget.swift             Transparent native panel, drag/resize and today's game
  CompanionPlacement.swift Screen-aware bubble and basketball geometry
  GameAnalysis.swift       Three-tier watch guide with explicit reasons
  GameBrief.swift          Summary loading, caching and factual fallback
  Models.swift             Data models, team identifiers and date helpers
  NBAFeeds.swift           Schedule, standings and player parsers/network access
  InjuryReport.swift       Official report text parser and PDF-link discovery
  WeeklyStore.swift        Independent refresh policies, cache and migration
  Info.plist, Tipoff.icns  Application metadata and icon
assets/                    Runtime branding and 30 team logos; source provenance
scripts/                   Build and test scripts
tests/                     Swift checks and small source-format fixtures
docs/                      Future analysis improvements and source notes
design/                    Unused artwork retained for future design work
```

## Build and test

Requires Xcode Command Line Tools. Quit Tipoff before rebuilding:

```sh
bash scripts/build-macos.sh
bash scripts/test.sh
```

The build bundles only interface files, the app icon, Tipoff logo and NBA logos. Tests, provenance documents, Finder metadata and design artwork are not shipped. Compilation happens in temporary folders which are removed automatically.

Tests use local fixtures, without network requests. Optionally pass a downloaded official injury PDF to `test.sh` for an additional real-format check. Fixture provenance is in `tests/fixtures/SOURCES.md`. Open `src/index.html` for a browser preview; native collection and Exit require the Mac app.

## Data and refresh rules

Weeks run from local Sunday midnight through the next Sunday midnight, end exclusive, using calendar arithmetic for daylight-saving changes.

| Dataset | Source | Refresh |
| --- | --- | --- |
| Schedule | ESPN team schedule, regular season and playoffs queried separately | After one hour, favourite change or new week/timezone |
| Standings | ESPN conference standings | After 24 hours, favourite/season change or missing relevant teams |
| Player averages | ESPN statistics-by-athlete | Weekly, favourite change or missing relevant teams |
| Injury snapshot | Latest PDF linked on the NBA official injury page | One attempt per favourite/week, then frozen |

Only the favourite and its weekly opponents are retained. Schedule/opponent changes do not trigger another injury download. New opponents outside the frozen injury scope have unknown availability. The injury attempt waits for a verified schedule; successful or failed attempts are then recorded for the week.

Source endpoints:

- Schedule: `https://site.api.espn.com/apis/site/v2/sports/basketball/nba/teams/{slug}/schedule?season={endYear}&seasontype={2|3}`
- Standings: `https://site.api.espn.com/apis/v2/sports/basketball/nba/standings`
- Players: `https://site.web.api.espn.com/apis/common/v3/sports/basketball/nba/statistics/byathlete?region=us&lang=en&contentorigin=espn&isqualified=false&limit=1000&season={endYear}&seasontype=2`
- Injuries: `https://www.nba.com/players/injury-report`

NBA Stats endpoints timed out during live verification, so the working ESPN feeds are used. Requests use ordinary URLSession access, bounded 18-second timeouts, and no access-control workarounds or retry loops.

## Cache and important limitations

One JSON file: `~/Library/Application Support/Tipoff/weekly-snapshot.json`.

Each dataset keeps its own successful timestamp, source, favourite, week, season and team scope. Validated updates are written atomically. Failed sources retain the last successful value while other sources can update; stale/previous-team data is identified. With no successful data, the UI says unavailable, not zero. There is no archive. Duplicate requests share work; generation/request IDs reject obsolete team responses.

Version 1 caches migrate without re-fetching their frozen injuries. Legacy untyped player/standings rows are invalidated. Unsupported/corrupt caches are recollected. The favourite is kept in WebKit local storage and mirrored in native UserDefaults for widget startup.

- Schedule `requestedSeason` identifies historical responses; the root season can describe the current year. Historical regular/playoff feeds were checked. Unpublished future playoffs are explicitly noted. Preseason is excluded. Unconfirmed start times remain provisional.
- Conference ranks and projected seeds are intentionally excluded.
- Player fields are regular-season **per-game averages**, not totals or current-team-only splits for traded players. ESPN ignored its tested team filter, so one weekly league-wide response (~6.7 MB in testing) is filtered in memory; only relevant basic rows are saved. Incomplete pagination is rejected.
- Injury PDFs stay in memory and are discarded after parsing. Original ET game date/matchup context is preserved. Missing, unsubmitted or malformed records mean unknown availability; a weekly snapshot does not confirm later game-day participation.
- Player matching is conservative: normalized exact names within one team, preserving suffixes. Ambiguous/unmatched names stay unresolved.
- Public feeds and PDF layouts can change. Review source terms before public distribution.

## Verification

Checks cover Sunday/DST boundaries, real source-format schedule/playoff excerpts, cancelled/postponed/TBD games, aliases, per-game fields, name matching, refresh isolation, changed opponents, cache migration/failures, concurrency, team-selection races and widget local-day states.

Live collection previously retrieved three BOS weekly games, four team records, 72 player averages and 11 injury entries in a roughly 15 KB temporary cache. A seven-page official PDF parsed into 84 player rows. These confirm the tested responses, not guaranteed future source availability.

## Game analysis

Each active game shows **MUST WATCH**, **WATCH IF FREE**, or **BORING**, followed by a short paragraph. The rating uses local rules; Apple’s on-device Foundation Models framework writes the summary from saved data. This requires macOS 26 and Apple Intelligence enabled with its model available. No AI API key, server, subscription or cloud request is used. Existing NBA data downloads remain unchanged.

The widget shows “Loading game summary…” until generation completes. Successful output is labelled “On-device AI”; unavailable/rejected output shows a game-specific “Saved facts” fallback with a diagnostic tooltip. Summaries target three short sentences and 50–70 words, capped at 100. The model does not browse or verify live injuries/news. Weekly injury limitations still apply, and Probable remains provisional.

- **Star proxy:** each team's top two points-per-game scorers with at least five games played and 24 minutes per game. This is a transparent heuristic, not a claim about official star status. Missing qualifying data stays unknown.
- **Availability:** use only the frozen report's exact ET date, matchup and team context, matched to the player. “Available” and “Out” are explicit statuses. Not listed, questionable/probable/doubtful, missing/unsubmitted coverage and reports for other games never become confirmed availability.
- **Matchup:** a decent opponent has at least a .500 winning percentage. Similar records mean winning percentages within 10 percentage points. Both records need at least 10 games played and fresh standings.
- **Story:** verified playoff games or a rematch following a completed meeting earlier in the saved week. No news feed is connected: return games, trades, rivalries and other news narratives are not invented.

Decision rules, in order:

1. Postponed and cancelled games have no watch rating. Completed games retain a provisional, clearly labelled replay-context category; this does not claim to review the result or actual game quality.
2. Missing/stale essential data or an unconfirmed start defaults to provisional **WATCH IF FREE**.
3. An identified leading scorer reported out on each side lowers the rating to **BORING**.
4. A good opponent or close records can be **MUST WATCH** when leading scorers are reported available, a verified storyline exists, or the opponent is both good and closely matched, provided no identified star is reported out.
5. A weak, uneven matchup with no verified hook and known star absence is **BORING** when all selected players' statuses are known. Available stars can keep a weak matchup at casual priority.
6. Other games are **WATCH IF FREE**.

Unknown statuses or stale/missing inputs show **PROVISIONAL**. The short paragraph preserves uncertain availability and replay context where relevant; the weekly snapshot remains subject to the limitations above. This is a watchability opinion, not confirmed game-day participation. The widget grows to fit the explanation and scrolls if the screen cannot accommodate it. These defaults can be adjusted in `GameAnalysis.swift` after trying them.

## Companion behaviour

The visual basketball and speech bubble are drawn locally with SVG/CSS in a transparent native panel. The ball artwork bounces inside a fixed click/drag area; reduced-motion preferences disable the bounce. Collapsing the bubble shrinks the native window to the basketball's size so the empty former bubble area does not block the desktop. Opening it sizes the bubble from its full text, capped to the visible screen; long messages scroll inside the bubble. The basketball's centre is its anchor. The bubble opens above or below it according to available vertical space and extends left or right toward screen centre. Its tail stays aligned to the ball; long text scrolls instead of pushing the ball away. Orientation settles when a drag finishes.

Typing uses a single cancellable timer. A changed game/analysis replaces the previous animation; unchanged data or timestamp-only refreshes do not restart it. Closing or hiding the bubble stops typing, and screen readers receive the completed message once. No audio or new network requests are added. Summary jobs share duplicate work, cache unchanged evidence in memory, and reject obsolete team responses; the existing game analysis and dataset refresh rules are unchanged.

The companion uses a borderless, non-opaque native panel with clear WebKit and page backgrounds. Only the basketball and cream speech bubble are drawn; the surrounding rectangle is transparent. The settings window retains its original colours. The saved basketball centre is independent of bubble size/orientation, supports secondary displays, and recovers into a visible screen if a monitor is removed. Existing saved window positions are adopted on the first launch of this layout.

## Improving analysis next

The completed-game category is a **replay-context guide**, calculated from the saved matchup data. Records and averages may already include that game, so it is not represented as the original pre-tipoff assessment.

Storylines now include supported schedule context and season scoring-leader matchups; stakes distinguish same/cross-conference context and close saved records. Exact seeding, clinching, series and elimination implications remain unverified.

See [the analysis improvement plan](docs/analysis-plan.md) for prioritized pre-tipoff evidence capture, event-linked sourced previews, recent form/head-to-head, and verified postseason stakes. The plan identifies a successfully inspected free ESPN news feed; news collection is a proposed next step rather than an active background request.


## Local AI setup

Enable Apple Intelligence in macOS System Settings and allow its model to finish downloading. Open Tipoff normally, including at login: no terminal service needs to run. Existing API environment variables or old Keychain keys are no longer used. You may stop any previously running Python backend with Ctrl+C.

Validation allows qualified player mentions, numbers already present in the saved evidence, and ordinary descriptive wording. Summaries still target 50–70 words, with a tolerant ceiling of 100 words/900 characters. Explicit participation claims, contradictory category labels, invented numbers and unsupported conference ties/league rankings remain rejected. These checks are guardrails, not a complete factual verifier.

The on-device prompt includes saved team records and leading-player season averages, plus exact-game injury status/reason, coverage, report timestamp and collection date. Injury findings take priority over scoring appeal. Missing/unmatched entries remain unknown. This supplies existing local evidence; it does not fetch new injuries or guarantee model accuracy.
