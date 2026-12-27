# Improving Tipoff's game analysis

## Shipped in this change

- Every eligible game, including completed games, retains a bold **MUST WATCH**, **WATCH IF FREE** or **BORING** category.
- Completed games explicitly say **replay guide** and remain provisional. The rating uses saved matchup context; the app has not reviewed actual game quality or captured pre-tipoff evidence.
- Each rating explains **Why**, **Players**, **Storylines**, **Stakes** and **Matchup**.
- Current story evidence: verified same-week rematches, postseason schedule tags, and potential scoring-leader matchups supported by season averages. Scoring context does not receive a second rating boost on top of the player factor.
- Current stakes: same- versus cross-conference context and close saved records. Specific seeding, clinching, series or elimination claims require additional evidence.

## Priority 1: Preserve the evidence from before tipoff

The current cache contains the latest saved records and player averages. After a game, those may already include its result. Do not describe them as the exact situation going into that game.

Keep one small analysis record per favourite-team game for the current week: game ID, assessed-at time, category, reasons, evidence timestamps and source links. Freeze that record at tipoff if the app was running. If the app first opens after the game, label the assessment as a provisional replay-context guide instead of reconstructing an unavailable pregame snapshot. This adds no server and does not change the weekly injury policy.

Acceptance check: reopening a finished game never silently rewrites its original pregame recommendation with postgame data.

## Priority 2: Add event-linked pregame previews

The free [ESPN NBA news feed](https://site.api.espn.com/apis/site/v2/sports/basketball/nba/news) was inspected during this task. Its response includes preview articles, publication timestamps, web links and event/team categories. This is a viable candidate, not a guaranteed coverage contract.

- Fetch a bounded news response when relevant games are upcoming, at most every six hours on launch/wake. Keep the current injury snapshot untouched.
- Prefer articles with `type = Preview` and an event category whose `eventId` exactly matches the ESPN schedule game ID. Require `published <= game.start` for pregame context. Do not attach an unrelated team headline just because it mentions the same franchise.
- Store only an article ID, short headline/attributed factual hook, URL, publication time and matched game ID; discard images and full article bodies. Respect source terms and quote limits.
- Use direct, attributed wording such as “ESPN's preview highlights a road winning streak,” with its source link. No unsupported revenge, feud, milestone or must-win narratives.
- If the league feed does not include the game, evaluate a documented-by-response team/event feed before adding a fallback. Do not guess query behaviour or bypass access restrictions.
- Initially show sourced story context without automatically boosting the category. Once covered by fixtures, a clearly defined material story can supply one capped boost; multiple headlines about the same event count once.

Acceptance checks: correct event/date matching, old headlines rejected, recap articles excluded from pregame context, duplicate headlines merged, no-match/failed feeds explicitly unavailable.

## Priority 3: Add recent form and head-to-head facts

Extend only the relevant teams' schedule data with completed-game scores/statuses already available from a verified feed. Calculate the last five completed games strictly before the selected game's tipoff, and the current season's previous meetings. Do not use future or unfinished games.

Useful hooks: a verified winning/losing streak, a completed season-series rematch, or a home/away form contrast. Describe records directly. A close final score alone does not prove the whole game was exciting, and a recent streak does not guarantee tonight's result.

Acceptance checks: games sorted by absolute start time, postponed/cancelled games excluded, no future leakage, small samples labelled.

## Priority 4: Make stakes specific only when supported

For regular-season seeding pressure, obtain the relevant conference table and verified tiebreaker/qualification context. For playoffs, obtain the round, series score and game number. Only then add phrases such as “elimination game” or a concrete clinching condition.

Conference rank was intentionally removed from Tipoff. Do not reintroduce ESPN's projected seed as an official rank. Generic close-record context remains useful without claiming exact playoff implications.

Acceptance checks: standings/series timestamps, cross-conference distinctions, verified elimination scenarios, no invented must-win claims.

## Keep the rating transparent

Retain the three categories and a one-sentence reason. Missing news is not evidence that a game is boring. Unknown availability remains unknown. Separate a missing-data confidence flag from the entertainment category.

Add a lightweight “Was this worth watching?” feedback control only after the evidence pipeline is dependable. Use that feedback to adjust the existing thresholds before introducing a more complex model or any AI service.

## Scope

The new news, pre-tipoff snapshot, recent-form and series-data pipeline is a proposed next step. This change ships the rating/display fix and the bounded scoring/standings context described above. No news collection, new subscriptions or hidden API calls are added yet.
