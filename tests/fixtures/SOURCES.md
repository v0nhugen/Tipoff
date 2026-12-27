# Source excerpts

Captured 27 December 2026 from successful public responses. These are parser fixtures, not production data. Unused fields/rows were removed; the player pagination count reflects the excerpt's four rows. Fault and status variations are constructed explicitly in tests.

- `schedule-regular.json`: https://site.api.espn.com/apis/site/v2/sports/basketball/nba/teams/bos/schedule (2026–27)
- `schedule-playoffs.json`: https://site.api.espn.com/apis/site/v2/sports/basketball/nba/teams/bos/schedule?season=2026&seasontype=3 (2025–26)
- `standings.json`: https://site.api.espn.com/apis/v2/sports/basketball/nba/standings
- `players.json`: https://site.web.api.espn.com/apis/common/v3/sports/basketball/nba/statistics/byathlete?region=us&lang=en&contentorigin=espn&isqualified=false&limit=1000&season=2027&seasontype=2

Important observed details: `requestedSeason` identifies historical schedules even when root `season` is current. Conference standings list projected `playoffSeed` with a BPI description, not an explicit conference rank. Player categories supply column names separately from numeric values; `avg*` fields differ from totals.
