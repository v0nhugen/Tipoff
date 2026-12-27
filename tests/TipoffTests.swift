import Foundation
import PDFKit
import CoreGraphics
import CoreText

@main
struct TipoffTests {
    @MainActor static func main() async throws {
        func require(_ condition: @autoclosure () -> Bool, _ message: String) {
            if !condition() { fatalError(message) }
        }
        runGameAnalysisTests()
        await runGameBriefTests()
        runCompanionPlacementTests()
        let fixtures = URL(fileURLWithPath: CommandLine.arguments[1])
        func fixture(_ name: String) throws -> Data { try Data(contentsOf: fixtures.appendingPathComponent(name + ".json")) }
        func encoded(_ object: [String: Any]) throws -> Data { try JSONSerialization.data(withJSONObject: object) }
        let now = parseDate("2026-12-27T12:00:00Z")!
        let sg = TimeZone(identifier: "Asia/Singapore")!
        let week = Week(now: now, zone: sg)
        require(week.start == parseDate("2026-12-26T16:00:00Z")!, "Local Sunday boundary")
        require(week.contains(week.start) && !week.contains(week.end), "Exclusive week end")
        for (date, hours) in [("2026-03-08T12:00:00Z",167), ("2026-11-01T12:00:00Z",169)] {
            let dst = Week(now: parseDate(date)!, zone: TimeZone(identifier: "America/New_York")!)
            require(dst.end.timeIntervalSince(dst.start) == Double(hours * 3600), "DST calendar week")
        }
        let regular = try fixture("schedule-regular")
        let games = try parseSchedule(regular, team: "BOS", week: week, type: 2)
        require(games.count == 3 && relevantTeams(games, favourite: "BOS") == Set(["BOS","CLE","CHI","UTA"]), "Real schedule and opponent filtering")
        let playoffs = try parseSchedule(fixture("schedule-playoffs"), team: "BOS", week: Week(now: parseDate("2026-04-19T12:00:00Z")!, zone: sg), type: 3)
        require(!playoffs.isEmpty && playoffs.allSatisfy { $0.seasonType == 3 }, "Historical playoff query uses requestedSeason")
        let unpublished = try encoded(["season":["year":2027,"type":2],"events":[]])
        let noPlayoffs = try parseSchedule(unpublished, team: "BOS", week: week, type: 3)
        require(noPlayoffs.isEmpty, "Verified unpublished future playoff response is accepted separately")
        var statuses = try jsonObject(regular)
        var events = statuses["events"] as! [[String: Any]]
        for (i, code) in ["STATUS_POSTPONED", "STATUS_CANCELED", "STATUS_SCHEDULED"].enumerated() {
            var competition = (events[i]["competitions"] as! [[String: Any]])[0]
            competition["status"] = ["type":["name":code,"description":"Scheduled"]]
            competition["timeValid"] = i != 2
            events[i]["competitions"] = [competition]
        }
        statuses["events"] = events
        let unusual = try parseSchedule(encoded(statuses), team: "BOS", week: week, type: 2)
        require(unusual[0].status == "Postponed" && unusual[1].status == "Cancelled" && unusual[2].timeConfirmed == false, "Postponed/cancelled/TBD kept explicitly")
        var outside = statuses
        var extra = events[0]; extra["id"] = "outside"; extra["date"] = ISO8601DateFormatter().string(from: week.end)
        outside["events"] = events + [extra]
        let filtered = try parseSchedule(encoded(outside), team: "BOS", week: week)
        require(filtered.count == 3, "Week filtering")
        require(canonicalTeam("GS") == "GSW" && canonicalTeam("SA") == "SAS" && canonicalTeam("UTAH") == "UTA", "Team aliases")
        let relevant = relevantTeams(games, favourite: "BOS")
        let standingsData = try fixture("standings"), playersData = try fixture("players")
        let standings = try parseStandings(standingsData, relevant: relevant, season: 2027)
        require(standings.count == 4, "Relevant standings parsed")
        let standingJSON = String(data: try JSONEncoder().encode(standings), encoding: .utf8)!
        require(!standingJSON.contains("conferenceRank") && !standingJSON.contains("playoffSeed"), "Rank fields are not retained")
        let players = try parsePlayers(playersData, relevant: relevant, season: 2027)
        require(players.count == 4 && players.allSatisfy { $0.minutes < 50 && $0.points < 60 && $0.gamesPlayed > 0 }, "Per-game values, not season totals")
        var incomplete = try jsonObject(playersData); incomplete["pagination"] = ["count":505,"pages":6]
        do { _ = try parsePlayers(encoded(incomplete), relevant: relevant, season: 2027); fatalError("Pagination accepted as complete") } catch {}
        let person = Player(id: "espn:1", name: "José Example Jr.", team: "BOS", gamesPlayed: 3, minutes: 20, points: 10, rebounds: 2, assists: 3)
        let row = Injury(gameDate: "12/27/2026", matchup: "BOS@NYK", team: "BOS", player: "Example Jr., Jose", status: "Out", reason: "Rest")
        require(matchingPlayerID(row, players: [person]) == person.id, "Accents, punctuation and last-first order")
        require(matchingPlayerID(row, players: [person,person]) == nil, "Ambiguous name unresolved")
        let otherTeam = Player(id: "espn:2", name: person.name, team: "LAL", gamesPlayed: 3, minutes: 20, points: 10, rebounds: 2, assists: 3)
        require(matchingPlayerID(row, players: [otherTeam]) == nil, "No cross-team name match")
        let suffix = Injury(gameDate: row.gameDate, matchup: row.matchup, team: row.team, player: "Example, Jose", status: "Out", reason: "")
        require(matchingPlayerID(suffix, players: [person]) == nil, "No guessed suffix match")
        let pages = ["""
        Injury Report: 12/26/26 11:15 AM
        Game Date Game Time Matchup Team Player Name Current Status Reason
        12/27/2026 07:00 (ET) BOS@NYK Boston Celtics Example, One Questionable Injury/Illness - Left
        Page 1 of 2
        """, """
        Injury Report: 12/26/26 11:15 AM
        Game Date Game Time Matchup Team Player Name Current Status Reason
        ankle soreness
        New York Knicks NOT YET SUBMITTED
        12/28/2026 07:00 (ET) LAL@MIA Los Angeles Lakers Example, Three Out Rest
        """]
        let injuries = try parseInjuries(pages, relevant: ["BOS","NYK"])
        require(injuries.0.count == 1 && injuries.0[0].reason.hasSuffix("Left ankle soreness"), "PDF page continuation")
        require(injuries.1.contains { $0.team == "NYK" && $0.state == "notSubmitted" }, "Missing report stays unknown")
        do { _ = try parseInjuries(["not a table"], relevant: ["BOS"]); fatalError("Invalid PDF accepted") } catch {}
        let latest = try latestReportURL("https://ak-static.cms.nba.com/referee/injury/Injury-Report_2026-12-26_11_15AM.pdf https://ak-static.cms.nba.com/referee/injury/Injury-Report_2026-12-26_01_00PM.pdf")
        require(latest.absoluteString.hasSuffix("01_00PM.pdf"), "Latest report ordering")

        func sample<T>(_ value: T, scope: Set<String> = ["BOS"], age: Double = 0) -> Dataset<T> {
            Dataset(value: value, updatedAt: now.addingTimeInterval(-age), favourite: "BOS", week: Week(now: now), season: 2027, scope: scope.sorted(), sources: ["fixture"])
        }
        require(!needsRefresh(sample(games, scope: relevant), team: "BOS", week: Week(now: now), scope: relevant, now: now, maxAge: 3600, weekly: true), "Fresh schedule reused")
        require(needsRefresh(sample(games, scope: relevant, age: 3600), team: "BOS", week: Week(now: now), scope: relevant, now: now, maxAge: 3600, weekly: true), "Schedule hour expiry")
        require(!needsRefresh(sample(standings, scope: relevant, age: 3600), team: "BOS", week: Week(now: now), scope: relevant, now: now, maxAge: 86400), "Standings independent TTL")
        require(needsRefresh(sample(standings, scope: relevant, age: 86400), team: "BOS", week: Week(now: now), scope: relevant, now: now, maxAge: 86400), "Standings daily expiry")
        require(!needsRefresh(sample(players, scope: relevant, age: 86400), team: "BOS", week: Week(now: now), scope: relevant, now: now, weekly: true), "Player averages stay weekly")
        require(needsRefresh(sample(players), team: "BOS", week: Week(now: now), scope: relevant, now: now, weekly: true), "Added opponents require stats")

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = folder.appendingPathComponent("weekly-snapshot.json")
        var calls: [String] = []
        var failStandings = false
        var scheduleReply = regular
        // Generate a tiny text-layer PDF fixture with system frameworks.
        let pdfBytes = makePDF(pages[0] + "\n" + pages[1])
        let store = WeeklyStore(cacheURL: cache, fetch: { url in
            calls.append(url.absoluteString)
            await Task.yield()
            if url.path.hasSuffix("/schedule") {
                if url.query!.contains("seasontype=3") {
                    var empty = try jsonObject(scheduleReply); empty["events"] = []; empty["requestedSeason"] = ["year":2027,"type":3]
                    return try encoded(empty)
                }
                return scheduleReply
            }
            if url.path.hasSuffix("/standings") { if failStandings { throw DataFailure.message("Standings offline fixture") }; return standingsData }
            if url.path.hasSuffix("/byathlete") { return playersData }
            if url.path.hasSuffix("injury-report") { return Data("https://ak-static.cms.nba.com/referee/injury/Injury-Report_2026-12-26_11_15AM.pdf".utf8) }
            if url.path.hasSuffix(".pdf") { return pdfBytes }
            throw DataFailure.message("Unexpected test request")
        })
        async let first = store.load(team: "BOS", now: now)
        async let duplicate = store.load(team: "BOS", now: now)
        let (result, duplicateResult) = await (first, duplicate)
        require(result.snapshot?.schedule?.value.count == 3 && duplicateResult.snapshot != nil && calls.count == 6, "Concurrent loads share all requests")
        require(result.snapshot?.injury != nil && result.snapshot?.players?.value.count == 4, "Independent datasets saved")
        let initialInjuryCalls = calls.filter { $0.contains("injury") }.count
        _ = await store.load(team: "BOS", now: now.addingTimeInterval(120))
        require(calls.count == 6, "Fresh load has no network requests")
        _ = await store.load(team: "BOS", now: now.addingTimeInterval(3601))
        require(calls.count == 8 && calls.filter { $0.contains("injury") }.count == initialInjuryCalls, "Schedule refresh does not refresh injury or player data")
        failStandings = true
        let partial = await store.load(team: "BOS", now: now.addingTimeInterval(86401))
        require(partial.snapshot?.standings?.updatedAt == now && partial.snapshot?.failures["standings"] != nil, "Failed standings preserve last success")
        require(partial.snapshot?.schedule?.updatedAt == now.addingTimeInterval(86401), "Standings failure does not erase successful schedule")
        require(calls.filter { $0.contains("injury") }.count == initialInjuryCalls, "Daily refresh never re-fetches injuries")

        // Opponent change: adding NYK refreshes stats but keeps the frozen injury scope.
        var changedSchedule = try jsonObject(regular)
        var changedEvents = changedSchedule["events"] as! [[String: Any]]
        var changedCompetition = (changedEvents[0]["competitions"] as! [[String: Any]])[0]
        var competitors = changedCompetition["competitors"] as! [[String: Any]]
        for i in competitors.indices {
            var team = competitors[i]["team"] as! [String: Any]
            if team["abbreviation"] as? String == "CLE" { team["abbreviation"] = "NY"; competitors[i]["team"] = team }
        }
        changedCompetition["competitors"] = competitors; changedEvents[0]["competitions"] = [changedCompetition]; changedSchedule["events"] = changedEvents
        scheduleReply = try encoded(changedSchedule)
        let changed = await store.load(team: "BOS", now: now.addingTimeInterval(90002))
        require(changed.snapshot?.schedule?.scope.contains("NYK") == true, "New opponent detected")
        require(changed.snapshot?.injury?.scope.contains("NYK") == false && calls.filter { $0.contains("injury") }.count == initialInjuryCalls, "New opponent injuries unavailable, not refreshed")
        require(changed.snapshot?.players?.updatedAt == now && changed.snapshot?.failures["players"] != nil, "Missing new-team averages fail conservatively and retain previous data")

        let beforeFailure = try Data(contentsOf: cache)
        let offlineStore = WeeklyStore(cacheURL: cache, fetch: { _ in throw DataFailure.message("Offline fixture") })
        let offline = await offlineStore.load(team: "BOS", now: now.addingTimeInterval(172900))
        let afterFailure = try Data(contentsOf: cache)
        require(beforeFailure == afterFailure && offline.snapshot?.schedule != nil, "Total refresh failure preserves cache bytes and stale fallback")

        let legacyObject: [String: Any] = ["version":1,"team":"BOS","week":try jsonObject(JSONEncoder().encode(Week(now: now))),"collectedAt":now.timeIntervalSinceReferenceDate,"scheduleSource":"legacy", "games":try JSONSerialization.jsonObject(with: JSONEncoder().encode(games)),"injuries":[],"coverage":[],"reportTimestamp":"12/26/26 11:15 AM","reportURL":"https://example.invalid/legacy.pdf"]
        let migrated = migrateLegacy(try encoded(legacyObject))
        require(migrated?.version == 2 && migrated?.injury?.value.timestamp == "12/26/26 11:15 AM" && migrated?.standings == nil, "Migration preserves weekly injuries and invalidates untyped stats")
        require(migrated?.injuryAttempt?.week == Week(now: now), "Migration does not trigger midweek injury fetch")

        // A late response for the old favourite must never write over the new choice.
        let raceCache = folder.appendingPathComponent("race.json")
        var firstStarted = false
        let raceStore = WeeklyStore(cacheURL: raceCache, fetch: { _ in
            firstStarted = true
            try await Task.sleep(nanoseconds: 10_000_000)
            throw DataFailure.message("Race fixture")
        })
        let oldRequest = Task { await raceStore.load(team: "BOS", now: now) }
        while !firstStarted { await Task.yield() }
        let newRequest = Task { await raceStore.load(team: "LAL", now: now) }
        let oldResult = await oldRequest.value; let newResult = await newRequest.value
        require(oldResult.snapshot == nil && newResult.snapshot?.team == "LAL", "Obsolete team response discarded")
        require(!FileManager.default.fileExists(atPath: raceCache.path), "Failed/obsolete request never overwrites disk")

        let gameDay = games[0].start.addingTimeInterval(3600)
        var widgetSnapshot = Snapshot(team: "BOS", week: week)
        widgetSnapshot.schedule = Dataset(value: games, updatedAt: gameDay, favourite: "BOS", week: week, season: 2027, scope: relevant.sorted(), sources: ["fixture"])
        let todayWidget = widgetData(team: "BOS", snapshot: widgetSnapshot, now: gameDay, zone: sg)
        require(todayWidget.available && todayWidget.games.count == 1 && !todayWidget.stale, "Widget shows only the favourite's local-day game")
        let restDay = parseDate("2026-12-30T04:00:00Z")!
        widgetSnapshot.schedule = Dataset(value: games, updatedAt: restDay, favourite: "BOS", week: week, season: 2027, scope: relevant.sorted(), sources: ["fixture"])
        let restWidget = widgetData(team: "BOS", snapshot: widgetSnapshot, now: restDay, zone: sg)
        require(restWidget.available && restWidget.games.isEmpty && !restWidget.stale, "Verified rest day distinct from missing data")
        require(!widgetData(team: "LAL", snapshot: widgetSnapshot, now: restDay, zone: sg).available, "Widget never shows another favourite's schedule")
        require(!widgetData(team: "BOS", snapshot: nil, now: restDay, zone: sg).available, "Missing schedule is unavailable, not no-game")
        require(!widgetData(team: "BOS", snapshot: widgetSnapshot, now: week.end, zone: sg).available, "New week does not reuse old weekly games")
        require(widgetData(team: "BOS", snapshot: widgetSnapshot, now: restDay.addingTimeInterval(3601), zone: sg).stale, "Widget flags stale schedules")
        var edge = games[0]; edge = Game(id: "edge", start: parseDate("2026-12-28T16:00:00Z")!, home: edge.home, away: edge.away, status: "Scheduled", timeConfirmed: true, seasonType: 2)
        widgetSnapshot.schedule = Dataset(value: [edge], updatedAt: gameDay, favourite: "BOS", week: week, season: 2027, scope: relevant.sorted(), sources: ["fixture"])
        require(widgetData(team: "BOS", snapshot: widgetSnapshot, now: gameDay, zone: sg).games.count == 1, "Singapore midnight belongs to the new local day")

        if CommandLine.arguments.count > 2 {
            let pdf = PDFDocument(url: URL(fileURLWithPath: CommandLine.arguments[2]))!
            let actual = try parseInjuries((0..<pdf.pageCount).map { pdf.page(at: $0)!.string! }, relevant: Set(nbaNames.keys))
            require(!actual.0.isEmpty, "Real PDF parse")
            print("Real PDF parsed: \(actual.0.count) rows.")
        }
        print("Passed: local weeks/DST, schedules/playoffs/statuses, standings records, per-game averages, name matching, refresh isolation, concurrency, partial failures, migration and selection races and widget local-day states.")
    }

    static func makePDF(_ text: String) -> Data {
        let bytes = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 1200, height: 800)
        let consumer = CGDataConsumer(data: bytes)!
        let context = CGContext(consumer: consumer, mediaBox: &box, nil)!
        context.beginPDFPage(nil)
        let font = CTFontCreateWithName("Helvetica" as CFString, 10, nil)
        for (i,line) in text.components(separatedBy: .newlines).enumerated() {
            context.textPosition = CGPoint(x: 20, y: 760 - i * 18)
            CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: line, attributes: [NSAttributedString.Key(kCTFontAttributeName as String):font])), context)
        }
        context.endPDFPage(); context.closePDF()
        return bytes as Data
    }
}
