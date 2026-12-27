import Foundation

func matches(_ pattern: String, _ text: String) -> [[String]] {
    guard let expression = try? NSRegularExpression(pattern: pattern) else { return [] }
    let ns = text as NSString
    return expression.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { match in
        (0..<match.numberOfRanges).map { match.range(at: $0).location == NSNotFound ? "" : ns.substring(with: match.range(at: $0)) }
    }
}
// Uses the text layer, not OCR. Context is carried across PDF page boundaries.
func parseInjuries(_ pages: [String], relevant: Set<String>) throws -> ([Injury], [Coverage], String) {
    var rows: [Injury] = []
    var coverage: [Coverage] = []
    var date = "", matchup = "", team = "", timestamp = ""
    var lastRow: Int?
    var parsedPlayers = 0
    let names = (nbaNames.map { ($0.value, $0.key) } + [("Los Angeles Clippers", "LAC")]).sorted { $0.0.count > $1.0.count }
    func mark(_ state: String) {
        guard relevant.contains(team), !date.isEmpty, !matchup.isEmpty else { return }
        if let i = coverage.firstIndex(where: { $0.gameDate == date && $0.matchup == matchup && $0.team == team }) {
            if state == "unknown" { coverage[i].state = state }
        } else { coverage.append(Coverage(gameDate: date, matchup: matchup, team: team, state: state)) }
    }
    for raw in pages.flatMap({ $0.components(separatedBy: .newlines) }) {
        var line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if line.isEmpty { continue }
        if line.hasPrefix("Injury Report:") { if timestamp.isEmpty { timestamp = String(line.dropFirst(14)).trimmingCharacters(in: .whitespaces) }; continue }
        if line.hasPrefix("Page ") || line.hasPrefix("Game Date") { continue }
        if let token = matches(#"^(\d{2}/\d{2}/\d{4})\s*"#, line).first {
            date = token[1]; line = String(line.dropFirst(token[0].count)); lastRow = nil
        }
        if let token = matches(#"^\d{1,2}:\d{2}\s*(?:\([A-Z]+\))?\s*"#, line).first { line = String(line.dropFirst(token[0].count)) }
        if let token = matches(#"^([A-Z]{2,4})@([A-Z]{2,4})\s*"#, line).first {
            matchup = canonicalTeam(token[1]) + "@" + canonicalTeam(token[2]); team = ""; lastRow = nil
            line = String(line.dropFirst(token[0].count))
        }
        if let name = names.first(where: { line == $0.0 || line.hasPrefix($0.0 + " ") }) {
            team = name.1; line = String(line.dropFirst(name.0.count)).trimmingCharacters(in: .whitespaces); lastRow = nil
        }
        if line.contains("NOT YET SUBMITTED") { mark("notSubmitted"); lastRow = nil; continue }
        if let token = matches(#"^(.+?,\s*.+?)\s+(Out|Questionable|Doubtful|Probable|Available)\b\s*(.*)$"#, line).first {
            guard !date.isEmpty, !matchup.isEmpty, !team.isEmpty,
                  matchup.components(separatedBy: "@").contains(team) else {
                throw DataFailure.message("Injury table context could not be validated.")
            }
            parsedPlayers += 1
            mark("reported")
            lastRow = nil
            if relevant.contains(team) {
                rows.append(Injury(gameDate: date, matchup: matchup, team: team, player: token[1], status: token[2], reason: token[3]))
                lastRow = rows.count - 1
            }
        } else if line.contains(",") || matches(#"\b(Out|Questionable|Doubtful|Probable|Available)\b"#, line).count > 0 {
            mark("unknown"); lastRow = nil
        } else if let i = lastRow {
            rows[i].reason += " " + line
        }
    }
    guard !timestamp.isEmpty, parsedPlayers > 0 else { throw DataFailure.message("The injury PDF did not contain a supported player table.") }
    return (rows, coverage, timestamp)
}

func latestReportURL(_ html: String) throws -> URL {
    let normalized = html.replacingOccurrences(of: "\\/", with: "/").replacingOccurrences(of: "\\u002F", with: "/")
    let links = matches(#"https://ak-static\.cms\.nba\.com/referee/injury/Injury-Report_(\d{4}-\d{2}-\d{2})_(\d{2})_(\d{2})(AM|PM)\.pdf"#, normalized)
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: "America/New_York")
    formatter.dateFormat = "yyyy-MM-dd hh_mm a"
    let dated = links.compactMap { m -> (Date, String)? in
        guard let date = formatter.date(from: "\(m[1]) \(m[2])_\(m[3]) \(m[4])") else { return nil }
        return (date, m[0])
    }
    guard let latest = dated.max(by: { $0.0 < $1.0 }), let url = URL(string: latest.1) else {
        throw DataFailure.message("No supported official injury PDF link was found.")
    }
    return url
}
