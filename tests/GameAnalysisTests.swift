import Foundation

func runGameAnalysisTests() {
    let zone = TimeZone(identifier: "Asia/Singapore")!
    let now = parseDate("2026-12-29T00:00:00Z")!
    let week = Week(now: now, zone: zone)
    let game = Game(id: "analysis", start: now.addingTimeInterval(3600), home: "BOS", away: "CLE", status: "Scheduled", timeConfirmed: true, seasonType: 2)
    func dataset<T>(_ value: T) -> Dataset<T> {
        Dataset(value: value, updatedAt: now, favourite: "BOS", week: week, season: 2027, scope: ["BOS","CLE"], sources: ["analysis fixture"])
    }
    func standing(_ team: String, _ wins: Int, _ losses: Int) -> Standing {
        Standing(teamID: "test:" + team, team: team, conference: "Eastern Conference", wins: wins, losses: losses, winPercentage: Double(wins) / Double(wins + losses))
    }
    let players = [
        Player(id: "test:b1", name: "Boston One", team: "BOS", gamesPlayed: 20, minutes: 32, points: 28, rebounds: 5, assists: 5),
        Player(id: "test:b2", name: "Boston Two", team: "BOS", gamesPlayed: 20, minutes: 30, points: 24, rebounds: 4, assists: 4),
        Player(id: "test:c1", name: "Cleveland One", team: "CLE", gamesPlayed: 20, minutes: 34, points: 30, rebounds: 6, assists: 6),
        Player(id: "test:c2", name: "Cleveland Two", team: "CLE", gamesPlayed: 20, minutes: 30, points: 22, rebounds: 5, assists: 4),
        Player(id: "test:tiny", name: "Small Sample", team: "CLE", gamesPlayed: 1, minutes: 10, points: 50, rebounds: 0, assists: 0)
    ]
    let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.timeZone = TimeZone(identifier: "America/New_York"); formatter.dateFormat = "MM/dd/yyyy"
    let date = formatter.string(from: game.start)
    func injury(_ player: Player, _ status: String) -> Injury {
        Injury(gameDate: date, matchup: "CLE@BOS", team: player.team, player: player.name, status: status, reason: "Test only", playerID: player.id)
    }
    func report(_ rows: [Injury]) -> Dataset<InjuryReport> {
        dataset(InjuryReport(rows: rows, coverage: ["BOS","CLE"].map { Coverage(gameDate: date, matchup: "CLE@BOS", team: $0, state: "reported") }, timestamp: "12/28/26 08:00 PM", url: "fixture"))
    }
    var snapshot = Snapshot(team: "BOS", week: week)
    snapshot.schedule = dataset([game]); snapshot.standings = dataset([standing("BOS", 18, 12), standing("CLE", 17, 13)])
    snapshot.players = dataset(players)
    snapshot.injury = report(players.prefix(4).map { injury($0, "Available") })
    func analyse(_ snap: Snapshot, game value: Game = game) -> GameAnalysis {
        analyseGame(value, favourite: "BOS", snapshot: snap, now: now, zone: zone)
    }
    let must = analyse(snapshot)
    precondition(must.rating == .mustWatch && !must.players.contains("Small Sample"), "Good close matchup and available leading scorers")
    precondition(must.matchup.contains("Similar") && must.note.contains("Weekly"), "Rating explains facts and snapshot limitation")

    var unknown = snapshot; unknown.injury = nil
    let provisional = analyse(unknown)
    precondition(provisional.rating == .mustWatch && provisional.provisional && provisional.players.contains("unknown"), "Strong matchup can be provisional without inventing available stars")
    precondition(!provisional.storyline.contains("Season scoring leaders"), "Unknown participation cannot create a scoring duel")
    var probable = snapshot
    probable.injury = report(players.prefix(4).map { injury($0, $0.id == "test:b1" ? "Probable" : "Available") })
    let probableAnalysis = analyse(probable)
    precondition(probableAnalysis.players.contains("Boston One — probable") && probableAnalysis.storyline.contains("Season scoring leaders") && probableAnalysis.provisional, "Probable permits player appeal while remaining provisional")
    precondition(validatedBrief("Boston One is probable, adding a potential scoring draw against Cleveland One in a closely matched contest, though participation remains unconfirmed.", analysis: probableAnalysis) != nil, "Probable player may appear with a clear qualification")
    var doubtful = snapshot
    doubtful.injury = report(players.prefix(4).map { injury($0, $0.id == "test:b1" ? "Doubtful" : "Available") })
    let doubtfulAnalysis = analyse(doubtful)
    precondition(doubtfulAnalysis.localFacts.contains("Exact-game injury status: Doubtful") && doubtfulAnalysis.localFacts.contains("Season averages") && doubtfulAnalysis.localFacts.contains("Test only"), "Prompt evidence contains matched injury status/reason and local stats")
    precondition(provisional.localFacts.contains("availability is unknown"), "Missing report remains unknown in prompt evidence")
    precondition(doubtfulAnalysis.players.contains("Boston One — doubtful") && !doubtfulAnalysis.storyline.contains("Season scoring leaders"), "Doubtful remains explicit and cannot create a scoring duel")
    precondition(validatedBrief("Boston One faces Cleveland One in a compelling scoring matchup, with both teams closely matched and player availability still unconfirmed.", analysis: doubtfulAnalysis) != nil, "Named matchup may be discussed with explicit uncertainty")
    precondition(validatedBrief("With Boston One doubtful, the teams still offer a close matchup, but his participation is unconfirmed and the draw depends on availability.", analysis: doubtfulAnalysis) != nil, "Correct doubtful context is allowed")
    precondition(validatedBrief("Boston One will play against Cleveland One, giving the game a leading scorer matchup despite the doubtful report.", analysis: doubtfulAnalysis) == nil, "Definite participation claims remain rejected")
    unknown.standings = nil
    precondition(analyse(unknown).rating == .casual, "Missing data defaults to casual, not boring")

    var missing = snapshot; missing.players = nil
    precondition(analyse(missing).rating == .casual && analyse(missing).provisional, "Missing star data is provisional")
    var out = snapshot
    out.injury = report(players.prefix(4).map { injury($0, $0.id == "test:b1" ? "Out" : "Available") })
    precondition(analyse(out).rating == .casual, "One side's missing star downgrades must-watch")
    out.injury = report(players.prefix(4).map { injury($0, ["test:b1","test:c1"].contains($0.id) ? "Out" : "Available") })
    precondition(analyse(out).rating == .boring, "Both sides missing a leading scorer lowers watch priority")

    var weak = snapshot; weak.standings = dataset([standing("BOS", 24, 6), standing("CLE", 6, 24)])
    weak.injury = report(players.prefix(4).map { injury($0, $0.team == "CLE" ? "Out" : "Available") })
    precondition(analyse(weak).rating == .boring, "Weak mismatch and unavailable stars")
    weak.injury = snapshot.injury
    precondition(analyse(weak).rating == .casual, "Available scorers make a mismatch at least casual")
    weak.injury = nil
    precondition(analyse(weak).rating == .casual, "Unknown availability does not itself cause boring")

    var questionable = snapshot
    questionable.injury = report(players.prefix(4).map { injury($0, "Questionable") })
    precondition(analyse(questionable).provisional && !analyse(questionable).players.contains("available"), "Questionable is not available")
    var otherGame = snapshot
    var wrongRows = players.prefix(4).map { injury($0, "Out") }
    wrongRows = wrongRows.map { Injury(gameDate: "12/20/2026", matchup: "CLE@BOS", team: $0.team, player: $0.player, status: "Out", reason: "Other game", playerID: $0.playerID) }
    otherGame.injury = report(wrongRows)
    precondition(analyse(otherGame).players.contains("unknown") && !analyse(otherGame).players.contains("— out"), "No injury extrapolation across games")
    otherGame.injury?.value.coverage = [Coverage(gameDate: date, matchup: "CLE@BOS", team: "CLE", state: "notSubmitted")]
    precondition(analyse(otherGame).provisional, "Unsubmitted coverage stays unknown")

    var rematch = unknown
    rematch.standings = dataset([standing("BOS", 21, 9), standing("CLE", 16, 14)])
    rematch.players = dataset(players)
    let previous = Game(id: "previous", start: game.start.addingTimeInterval(-86400), home: "CLE", away: "BOS", status: "Final", timeConfirmed: true, seasonType: 2)
    rematch.schedule = dataset([previous, game])
    precondition(analyse(rematch).rating == .mustWatch && analyse(rematch).storyline.contains("Rematch"), "Completed same-week meeting supplies verified storyline")
    var playoff = game; playoff.seasonType = 3
    rematch.schedule = dataset([playoff])
    precondition(analyse(rematch, game: playoff).storyline.contains("Playoff"), "Playoff fact comes from schedule")
    precondition(analyse(snapshot).storyline.contains("Season scoring leaders") && analyse(snapshot).storyline.contains("not confirmed"), "Scoring storyline uses averages without claiming participation")
    precondition(!analyse(snapshot).summary.isEmpty && !analyse(snapshot).stakes.isEmpty, "Why and stakes always accompany a rated game")
    precondition(analyse(snapshot).stakes.contains("Eastern Conference") && analyse(snapshot).stakes.contains("unverified"), "Same-conference stakes remain bounded by available evidence")
    var crossConference = snapshot
    crossConference.standings = dataset([standing("BOS", 18, 12), Standing(teamID: "test:CLE", team: "CLE", conference: "Western Conference", wins: 17, losses: 13, winPercentage: 17.0/30.0)])
    precondition(analyse(crossConference).stakes.contains("Cross-conference"), "Cross-conference context does not imply a direct conference matchup")

    var stale = snapshot
    stale.standings = Dataset(value: snapshot.standings!.value, updatedAt: now.addingTimeInterval(-86401), favourite: "BOS", week: week, season: 2027, scope: ["BOS","CLE"], sources: ["fixture"])
    precondition(analyse(stale).rating == .casual && analyse(stale).provisional, "Stale standings cannot drive extreme ratings")
    stale = snapshot; stale.failures["schedule"] = "Offline"
    precondition(analyse(stale).rating == .casual && analyse(stale).provisional, "Stale schedule is provisional")
    var finished = game; finished.status = "Final"
    let replay = analyse(snapshot, game: finished)
    precondition(replay.rating != nil && replay.replay && replay.provisional, "Completed games retain a clearly provisional replay category")
    precondition(!replay.players.isEmpty && !replay.storyline.isEmpty && !replay.stakes.isEmpty && !replay.summary.isEmpty, "Completed games retain full analysis")
    precondition(replay.note.contains("no pre-tipoff snapshot") && replay.note.contains("not a review"), "No invented pregame or actual-game assessment")
    for status in ["Postponed","Cancelled"] {
        var changed = game; changed.status = status
        precondition(analyse(snapshot, game: changed).rating == nil, "No pregame rating for \(status)")
    }
    print("Passed: all three watch ratings, star proxies/statuses, unknown/stale data, scoring stories, stakes, replay analysis and report/game isolation.")
}
