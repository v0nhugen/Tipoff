import Foundation

enum WatchRating: String, Encodable {
    case mustWatch = "MUST WATCH"
    case casual = "WATCH IF FREE"
    case boring = "BORING"
    var tone: String {
        switch self { case .mustWatch: return "must-watch"; case .casual: return "casual"; case .boring: return "boring" }
    }
}
struct GameAnalysis: Encodable {
    let gameID: String
    let rating: WatchRating?
    let tone: String
    let provisional: Bool
    let replay: Bool
    let summary: String
    let stakes: String
    let players: String
    let storyline: String
    let matchup: String
    let note: String
    var gameContext: String = ""
    var localFacts: String = ""
}

// A small, deterministic guide. No generated news, guessed availability or API calls.
func analyseGame(_ game: Game, favourite: String, snapshot: Snapshot, now: Date = Date(), zone: TimeZone = .current) -> GameAnalysis {
    let week = Week(now: now, zone: zone)
    let season = seasonYear(week)
    let isReplay = game.status == "Final"
    let opponent = game.home == favourite ? game.away : game.home
    var localFacts: [String] = []
    func result(_ rating: WatchRating?, provisional: Bool, players: String, storyline: String, matchup: String, note: String, summary: String = "", stakes: String = "") -> GameAnalysis {
        GameAnalysis(gameID: game.id, rating: rating, tone: rating?.tone ?? "unavailable", provisional: provisional,
                     replay: isReplay, summary: summary, stakes: stakes,
                     players: players, storyline: storyline, matchup: matchup, note: note,
                     gameContext: "\(nbaNames[game.away] ?? game.away) at \(nbaNames[game.home] ?? game.home), start \(ISO8601DateFormatter().string(from: game.start)), status \(game.status ?? "unknown")",
                     localFacts: localFacts.joined(separator: "\n"))
    }
    guard [game.home, game.away].contains(favourite), snapshot.team == favourite else {
        return result(nil, provisional: true, players: "Player data unavailable.", storyline: "Context unavailable.", matchup: "Wrong-team data excluded.", note: "Analysis unavailable.")
    }
    if ["Postponed", "Cancelled"].contains(game.status ?? "") {
        return result(nil, provisional: false, players: "", storyline: "", matchup: "", note: "Game \((game.status ?? "unavailable").lowercased()) — no watch recommendation.")
    }

    let standings = snapshot.standings
    let correctStandings = standings?.favourite == favourite && standings?.season == season
    let own = correctStandings ? standings?.value.first(where: { $0.team == favourite }) : nil
    let other = correctStandings ? standings?.value.first(where: { $0.team == opponent }) : nil
    let standingsFresh = correctStandings && now.timeIntervalSince(standings!.updatedAt) < 86400 && standings!.updatedAt <= now && snapshot.failures["standings"] == nil
    if let own = own, let other = other {
        localFacts.append("Saved standings: \(own.team) \(own.wins)–\(own.losses); \(other.team) \(other.wins)–\(other.losses). Updated \(ISO8601DateFormatter().string(from: standings!.updatedAt)). Fresh: \(standingsFresh).")
    }
    let enoughGames = (own.map { $0.wins + $0.losses >= 10 } ?? false) && (other.map { $0.wins + $0.losses >= 10 } ?? false)
    let recordsUsable = standingsFresh && enoughGames
    let close = recordsUsable && abs(own!.winPercentage - other!.winPercentage) <= 0.10 + 0.000001
    let goodOpponent = recordsUsable && other!.winPercentage >= 0.5
    var matchup = "Standings unavailable; matchup strength is unknown."
    if let own = own, let other = other {
        let prefix = recordsUsable ? "" : "Saved/early-season records: "
        matchup = "\(prefix)\(favourite) \(own.wins)–\(own.losses), \(opponent) \(other.wins)–\(other.losses)."
        if recordsUsable {
            matchup += close ? " Similar winning percentages." : " Records are not closely matched."
            matchup += goodOpponent ? " Opponent is .500 or better." : " Opponent is below .500."
        }
    }

    let playerData = snapshot.players
    let playerDataUsable = playerData?.favourite == favourite && playerData?.season == season && playerData?.week == week && snapshot.failures["players"] == nil
    let sourcePlayers = playerDataUsable ? playerData!.value : []
    let report = snapshot.injury
    let reportUsable = report?.favourite == favourite && report?.week == week && snapshot.failures["injury"] == nil
    if reportUsable, let report = report {
        localFacts.append("Weekly injury report: \(report.value.timestamp); collected \(ISO8601DateFormatter().string(from: report.updatedAt)). Only exact game date and matchup rows below apply. Not live availability.")
    } else { localFacts.append("Matching weekly injury report unavailable; player availability is unknown.") }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.timeZone = TimeZone(identifier: "America/New_York"); formatter.dateFormat = "MM/dd/yyyy"
    let gameDate = formatter.string(from: game.start)
    let gameMatchup = "\(game.away)@\(game.home)"
    var allAvailable = true
    var allIdentified = true
    var allStatusesKnown = true
    var teamsWithOut = Set<String>()
    var playerLines: [String] = []
    var scoringLeaders: [Player] = []
    for team in [favourite, opponent] {
        let stars = Array(sourcePlayers.filter { $0.team == team && $0.gamesPlayed >= 5 && $0.minutes >= 24 }
            .sorted { $0.points == $1.points ? $0.id < $1.id : $0.points > $1.points }.prefix(2))
        guard !stars.isEmpty else {
            allIdentified = false; allAvailable = false; allStatusesKnown = false
            playerLines.append("\(team): leading-player data unavailable."); continue
        }
        let coverage = reportUsable ? report?.value.coverage.first(where: { $0.team == team && $0.gameDate == gameDate && $0.matchup == gameMatchup }) : nil
        let rows = coverage?.state == "reported" && game.timeConfirmed == true ? report!.value.rows.filter { $0.team == team && $0.gameDate == gameDate && $0.matchup == gameMatchup } : []
        let descriptions = stars.map { player -> String in
            let entries = rows.filter { injury in
                injury.playerID == player.id || matchingPlayerID(injury, players: sourcePlayers) == player.id
            }
            let status = entries.count == 1 ? entries[0].status : "Unknown"
            let reason = entries.count == 1 ? entries[0].reason : "No unique matching injury entry for this exact game; absence is not Available."
            localFacts.append("\(team) | \(player.name) | Season averages (not game totals): \(player.points) points, \(player.rebounds) rebounds, \(player.assists) assists, \(player.minutes) minutes; \(player.gamesPlayed) games. Exact-game injury status: \(status). Reason: \(reason). Coverage: \(coverage?.state ?? "unavailable") for \(gameDate) \(gameMatchup).")
            if player.id == stars[0].id && ["Available", "Probable"].contains(status) { scoringLeaders.append(player) }
            if status != "Available" { allAvailable = false }
            if !["Available", "Out"].contains(status) { allStatusesKnown = false }
            if status == "Out" { teamsWithOut.insert(team) }
            return "\(player.name) — \(status.lowercased())"
        }
        playerLines.append("\(team): " + descriptions.joined(separator: "; ") + ".")
    }

    var stories: [String] = []
    if game.seasonType == 3 { stories.append("Playoff matchup.") }
    let scheduleValid = snapshot.schedule?.favourite == favourite && snapshot.schedule?.week == week && snapshot.failures["schedule"] == nil
    if scheduleValid, snapshot.schedule!.value.contains(where: { previous in
        previous.id != game.id && previous.start < game.start && previous.timeConfirmed == true &&
        previous.status == "Final" && Set([previous.home, previous.away]) == Set([game.home, game.away])
    }) { stories.append("Rematch after an earlier meeting this week.") }
    // Only distinct schedule events affect the storyline boost. Scoring context is
    // descriptive, so it does not double-count the star-player factor.
    let storyHook = !stories.isEmpty
    if scoringLeaders.count == 2, scoringLeaders.allSatisfy({ $0.points >= 20 }), teamsWithOut.isEmpty {
        let duel = scoringLeaders.map { "\($0.name) (\(String(format: "%.1f", $0.points)) PPG)" }.joined(separator: " vs ")
        stories.append("Season scoring leaders: " + duel + ". Participation in this game is not confirmed by these averages.")
    }
    let storyline = stories.isEmpty
        ? "No event-linked news story has been verified. Return-game, rivalry and milestone narratives need a sourced preview."
        : stories.joined(separator: " ")
    let stakes: String
    if game.seasonType == 3 {
        stakes = "Postseason matchup. The round, series score and any elimination scenario have not been verified."
    } else if game.seasonType != 2 {
        stakes = "The competition stage is unverified; specific standings or elimination stakes cannot be established."
    } else if recordsUsable, let own = own, let other = other {
        if own.conference == other.conference {
            stakes = close
                ? "Saved records place both teams close together in the \(own.conference). Their relative conference records are relevant, but specific seeding or clinching stakes are unverified."
                : "A regular-season \(own.conference) game affecting both overall records. No specific seeding or elimination scenario has been verified."
        } else {
            stakes = "Cross-conference regular-season matchup affecting overall records. It is not a direct same-conference standings matchup; no specific clinching stakes are verified."
        }
    } else {
        stakes = "Specific standings stakes cannot be established from the available data. No seeding, clinching or elimination claim is inferred."
    }
    let scheduleFresh = scheduleValid && now.timeIntervalSince(snapshot.schedule!.updatedAt) < 3600 && snapshot.schedule!.updatedAt <= now
    let incomplete = !recordsUsable || !playerDataUsable || !allIdentified || !allStatusesKnown || !scheduleFresh || game.timeConfirmed != true
    let rating: WatchRating
    let summary: String
    if !recordsUsable || !allIdentified || !scheduleFresh || game.timeConfirmed != true {
        rating = .casual // Missing data is not evidence that a game is boring.
        summary = "A cautious watch-if-free pick: missing or stale matchup/player data prevents a stronger recommendation."
    } else if teamsWithOut.count == 2 {
        rating = .boring
        summary = "Each team has a selected leading scorer listed out in the game-specific weekly report, reducing the main player appeal."
    } else if (goodOpponent || close) && teamsWithOut.isEmpty && (allAvailable || storyHook || (goodOpponent && close)) {
        rating = .mustWatch
        summary = allAvailable
            ? "Quality opposition or close records, with the selected leading scorers listed available in the saved report."
            : storyHook
                ? "A competitive or quality matchup with a verified playoff/rematch hook. Player availability remains uncertain."
                : "The opponent is .500 or better and the saved records are closely matched. The matchup is compelling, while availability remains uncertain."
    } else if !goodOpponent && !close && !storyHook && allStatusesKnown && !allAvailable {
        rating = .boring
        summary = "An uneven matchup against a below-.500 opponent, with a selected scorer out and no verified schedule hook."
    } else {
        rating = .casual
        summary = !teamsWithOut.isEmpty
            ? "There is some matchup appeal, but a selected leading scorer is listed out."
            : allAvailable
                ? "The selected scorers are listed available, but the saved matchup context does not justify a must-watch call."
                : "Worth considering, but unconfirmed availability and limited verified context keep this below must-watch."
    }
    // Even an Available designation is historical: the report is a frozen weekly snapshot.
    let note = isReplay
        ? "Replay-context guide, not a review of the result or actual participation. Current saved records may include this game; no pre-tipoff snapshot was captured. Weekly injury limitations apply."
        : "\(incomplete ? "Provisional · " : "")Weekly injuries, not live availability. Stars = top scorers (5+ GP, 24+ MIN)."
    return result(rating, provisional: incomplete || isReplay, players: playerLines.joined(separator: " "), storyline: storyline,
                  matchup: matchup, note: note, summary: summary, stakes: stakes)
}
