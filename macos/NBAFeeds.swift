import Foundation
import CoreFoundation

func seasonYear(_ week: Week) -> Int {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: week.timeZone)!
    return cal.component(.year, from: week.start) + (cal.component(.month, from: week.start) >= 9 ? 1 : 0)
}
func espnSlug(_ team: String) -> String {
    ["GSW":"gs", "NYK":"ny", "SAS":"sa", "NOP":"no", "UTA":"utah", "WAS":"wsh"][team] ?? team.lowercased()
}
func scheduleURL(team: String, season: Int, type: Int) -> URL {
    URL(string: "https://site.api.espn.com/apis/site/v2/sports/basketball/nba/teams/\(espnSlug(team))/schedule?season=\(season)&seasontype=\(type)")!
}
let standingsURL = URL(string: "https://site.api.espn.com/apis/v2/sports/basketball/nba/standings")!
func playersURL(season: Int) -> URL {
    URL(string: "https://site.web.api.espn.com/apis/common/v3/sports/basketball/nba/statistics/byathlete?region=us&lang=en&contentorigin=espn&isqualified=false&limit=1000&season=\(season)&seasontype=2")!
}
func jsonObject(_ data: Data) throws -> [String: Any] {
    guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw DataFailure.message("Unsupported JSON response.") }
    return root
}
func number(_ value: Any?) -> Double? {
    guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite else { return nil }
    return n.doubleValue
}
func integer(_ value: Any?) -> Int? {
    guard let n = number(value), n.rounded() == n, n >= 0, n < Double(Int.max) else { return nil }
    return Int(n)
}

func parseSchedule(_ data: Data, team: String, week: Week, type: Int? = nil) throws -> [Game] {
    let root = try jsonObject(data)
    guard let events = root["events"] as? [[String: Any]] else { throw DataFailure.message("Unsupported schedule response.") }
    // ESPN omits requestedSeason for not-yet-published future playoffs. Keep this
    // distinct from a verified empty playoff schedule; the caller exposes a note.
    if type == 3, events.isEmpty, root["requestedSeason"] == nil,
       let current = root["season"] as? [String: Any], integer(current["year"]) == seasonYear(week),
       integer(current["type"]) == 2 { return [] }
    guard let requested = root["requestedSeason"] as? [String: Any],
          integer(requested["year"]) == seasonYear(week),
          type == nil || integer(requested["type"]) == type else {
        throw DataFailure.message("Schedule season/type could not be verified.")
    }
    var games: [Game] = []
    var seen = Set<String>()
    for event in events {
        guard let text = event["date"] as? String, let start = parseDate(text) else { throw DataFailure.message("Schedule contains a game without a usable listed date.") }
        guard week.contains(start) else { continue }
        guard let id = event["id"] as? String,
              let competition = (event["competitions"] as? [[String: Any]])?.first,
              let competitors = competition["competitors"] as? [[String: Any]],
              let home = competitors.first(where: { $0["homeAway"] as? String == "home" })?["team"] as? [String: Any],
              let away = competitors.first(where: { $0["homeAway"] as? String == "away" })?["team"] as? [String: Any],
              let h = home["abbreviation"] as? String, let a = away["abbreviation"] as? String else {
            throw DataFailure.message("A weekly game's teams could not be verified.")
        }
        let homeCode = canonicalTeam(h), awayCode = canonicalTeam(a)
        guard nbaNames[homeCode] != nil, nbaNames[awayCode] != nil, [homeCode, awayCode].contains(team) else { throw DataFailure.message("Unknown schedule team.") }
        let status = ((competition["status"] ?? event["status"]) as? [String: Any])?["type"] as? [String: Any]
        let statusCode = status?["name"] as? String ?? "UNKNOWN"
        let confirmed = competition["timeValid"] as? Bool == true && event["timeValid"] as? Bool != false
        let label: String
        switch statusCode {
        case "STATUS_POSTPONED": label = "Postponed"
        case "STATUS_CANCELED", "STATUS_CANCELLED": label = "Cancelled"
        case "STATUS_SCHEDULED": label = "Scheduled"
        case "STATUS_FINAL": label = "Final"
        default: label = status?["description"] as? String ?? "Status unavailable"
        }
        if seen.insert(id).inserted {
            games.append(Game(id: id, start: start, home: homeCode, away: awayCode, status: label,
                              timeConfirmed: confirmed && !["Postponed", "Cancelled"].contains(label), seasonType: type ?? integer(requested["type"])))
        }
    }
    return games.sorted { $0.start < $1.start }
}

func parseStandings(_ data: Data, relevant: Set<String>, season: Int) throws -> [Standing] {
    let root = try jsonObject(data)
    guard let meta = root["season"] as? [String: Any], integer(meta["year"]) == season,
          let groups = root["children"] as? [[String: Any]] else { throw DataFailure.message("Unsupported standings season/format.") }
    var result: [Standing] = []
    for group in groups {
        guard group["isConference"] as? Bool == true,
              let conference = group["name"] as? String,
              ["Eastern Conference", "Western Conference"].contains(conference),
              let table = group["standings"] as? [String: Any],
              integer(table["season"]) == season,
              let entries = table["entries"] as? [[String: Any]] else { continue }
        for entry in entries {
            guard let team = entry["team"] as? [String: Any], let abbreviation = team["abbreviation"] as? String else { throw DataFailure.message("Missing standings team.") }
            let code = canonicalTeam(abbreviation)
            guard relevant.contains(code) else { continue }
            guard let id = team["id"] as? String, let stats = entry["stats"] as? [[String: Any]] else { throw DataFailure.message("Incomplete standings row.") }
            func value(_ name: String) -> Any? { stats.first(where: { $0["name"] as? String == name })?["value"] }
            guard let wins = integer(value("wins")), let losses = integer(value("losses")),
                  let pct = number(value("winPercent")), (0...1).contains(pct) else { throw DataFailure.message("Invalid standings record.") }
            result.append(Standing(teamID: "espn:" + id, team: code, conference: conference, wins: wins, losses: losses, winPercentage: pct))
        }
    }
    guard Set(result.map(\.team)) == relevant, result.count == relevant.count else { throw DataFailure.message("Standings do not cover every relevant team uniquely.") }
    return result.sorted { $0.team < $1.team }
}

func parsePlayers(_ data: Data, relevant: Set<String>, season: Int) throws -> [Player] {
    let root = try jsonObject(data)
    guard let requested = root["requestedSeason"] as? [String: Any], integer(requested["year"]) == season,
          let seasonType = requested["type"] as? [String: Any], integer(seasonType["type"]) == 2,
          let pagination = root["pagination"] as? [String: Any], integer(pagination["pages"]) == 1,
          let rows = root["athletes"] as? [[String: Any]],
          let definitions = root["categories"] as? [[String: Any]],
          integer(pagination["count"]) == rows.count else { throw DataFailure.message("Unsupported, incomplete or non-regular-season player averages.") }
    var result: [Player] = []
    var seen = Set<String>()
    for row in rows {
        guard let athlete = row["athlete"] as? [String: Any], let abbreviation = athlete["teamShortName"] as? String else { throw DataFailure.message("Player team is missing.") }
        let code = canonicalTeam(abbreviation)
        guard relevant.contains(code) else { continue }
        guard let id = athlete["id"] as? String, let name = athlete["displayName"] as? String,
              let categories = row["categories"] as? [[String: Any]] else { throw DataFailure.message("Incomplete player row.") }
        var values: [String: Double] = [:]
        for category in categories {
            guard let key = category["name"] as? String,
                  let definition = definitions.first(where: { $0["name"] as? String == key }),
                  let names = definition["names"] as? [String], let raw = category["values"] as? [Any], names.count == raw.count else { throw DataFailure.message("Player average columns changed.") }
            for (key, rawValue) in zip(names, raw) { if let value = number(rawValue) { values[key] = value } }
        }
        // Never take similarly named season totals such as minutes/points/rebounds.
        guard let gp = values["gamesPlayed"], gp >= 0, gp.rounded() == gp,
              let minutes = values["avgMinutes"], let points = values["avgPoints"],
              let rebounds = values["avgRebounds"], let assists = values["avgAssists"],
              [minutes, points, rebounds, assists].allSatisfy({ $0 >= 0 }),
              seen.insert("espn:" + id).inserted else { throw DataFailure.message("Missing averages or ambiguous player IDs.") }
        result.append(Player(id: "espn:" + id, name: name, team: code, gamesPlayed: Int(gp), minutes: minutes, points: points, rebounds: rebounds, assists: assists))
    }
    guard Set(result.map(\.team)) == relevant else { throw DataFailure.message("Player averages do not cover all relevant teams.") }
    return result.sorted { $0.team == $1.team ? $0.minutes > $1.minutes : $0.team < $1.team }
}

func normalizedPlayerName(_ name: String) -> String {
    let parts = name.split(separator: ",", maxSplits: 1).map(String.init)
    let ordered = parts.count == 2 ? parts[1] + " " + parts[0] : name
    return ordered.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
}
func matchingPlayerID(_ injury: Injury, players: [Player]) -> String? {
    let candidates = players.filter { $0.team == injury.team && normalizedPlayerName($0.name) == normalizedPlayerName(injury.player) }
    return candidates.count == 1 ? candidates[0].id : nil
}

func fetchData(_ url: URL) async throws -> Data {
    var request = URLRequest(url: url)
    request.timeoutInterval = 18
    let (data, response) = try await URLSession.shared.data(for: request)
    guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        throw DataFailure.message("\(url.host ?? "Source") returned HTTP \(code).")
    }
    return data
}
