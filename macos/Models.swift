import Foundation

struct Week: Codable, Equatable {
    let start: Date
    let end: Date // Exclusive: next Sunday, computed with calendar arithmetic.
    let timeZone: String

    init(now: Date = Date(), zone: TimeZone = .current) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let today = calendar.startOfDay(for: now)
        start = calendar.date(byAdding: .day, value: -(calendar.component(.weekday, from: today) - 1), to: today)!
        end = calendar.date(byAdding: .day, value: 7, to: start)!
        timeZone = zone.identifier
    }
    func contains(_ date: Date) -> Bool { date >= start && date < end }
}

struct Game: Codable {
    let id: String
    let start: Date // Source-listed instant; timeConfirmed=false means this is provisional.
    let home: String
    let away: String
    var status: String?
    var timeConfirmed: Bool?
    var seasonType: Int?
}
struct Injury: Codable {
    let gameDate: String
    let matchup: String
    let team: String
    let player: String
    let status: String
    var reason: String
    var playerID: String?
}
struct Coverage: Codable {
    let gameDate: String
    let matchup: String
    let team: String
    var state: String
}
struct InjuryReport: Codable {
    var rows: [Injury]
    var coverage: [Coverage]
    let timestamp: String
    let url: String
}
struct Standing: Codable {
    let teamID: String
    let team: String
    let conference: String
    let wins: Int
    let losses: Int
    let winPercentage: Double
}
struct Player: Codable {
    let id: String // Provider-qualified stable ID, e.g. espn:123.
    let name: String
    let team: String
    let gamesPlayed: Int
    let minutes: Double
    let points: Double
    let rebounds: Double
    let assists: Double
}
struct Dataset<Value: Codable>: Codable {
    var value: Value
    let updatedAt: Date
    let favourite: String
    let week: Week
    let season: Int
    var scope: [String]
    let sources: [String]
    var note: String?
}
struct InjuryAttempt: Codable {
    let team: String
    let week: Week
}

struct Snapshot: Codable {
    var version = 2
    var team: String
    var week: Week
    var schedule: Dataset<[Game]>?
    var standings: Dataset<[Standing]>?
    var players: Dataset<[Player]>?
    var injury: Dataset<InjuryReport>?
    var failures: [String: String] = [:]
    var injuryAttempt: InjuryAttempt?
}
struct SnapshotResult: Encodable {
    let snapshot: Snapshot?
    let error: String?
}

enum DataFailure: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let text) = self { return text }; return nil }
}

let nbaNames: [String: String] = [
    "ATL":"Atlanta Hawks", "BOS":"Boston Celtics", "BKN":"Brooklyn Nets",
    "CHA":"Charlotte Hornets", "CHI":"Chicago Bulls", "CLE":"Cleveland Cavaliers",
    "DAL":"Dallas Mavericks", "DEN":"Denver Nuggets", "DET":"Detroit Pistons",
    "GSW":"Golden State Warriors", "HOU":"Houston Rockets", "IND":"Indiana Pacers",
    "LAC":"LA Clippers", "LAL":"Los Angeles Lakers", "MEM":"Memphis Grizzlies",
    "MIA":"Miami Heat", "MIL":"Milwaukee Bucks", "MIN":"Minnesota Timberwolves",
    "NOP":"New Orleans Pelicans", "NYK":"New York Knicks", "OKC":"Oklahoma City Thunder",
    "ORL":"Orlando Magic", "PHI":"Philadelphia 76ers", "PHX":"Phoenix Suns",
    "POR":"Portland Trail Blazers", "SAC":"Sacramento Kings", "SAS":"San Antonio Spurs",
    "TOR":"Toronto Raptors", "UTA":"Utah Jazz", "WAS":"Washington Wizards"
]
func canonicalTeam(_ code: String) -> String {
    ["GS":"GSW", "NY":"NYK", "SA":"SAS", "NO":"NOP", "UTAH":"UTA", "WSH":"WAS", "PHO":"PHX", "BRK":"BKN" ][code] ?? code
}
func parseDate(_ value: String) -> Date? {
    let formatter = ISO8601DateFormatter()
    if let date = formatter.date(from: value) { return date }
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let date = formatter.date(from: value) { return date }
    let minutes = DateFormatter()
    minutes.locale = Locale(identifier: "en_US_POSIX")
    minutes.dateFormat = "yyyy-MM-dd'T'HH:mmX"
    return minutes.date(from: value)
}
func relevantTeams(_ games: [Game], favourite: String) -> Set<String> {
    Set(games.flatMap { [$0.home, $0.away] } + [favourite])
}
