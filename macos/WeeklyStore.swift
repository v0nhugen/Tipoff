import Foundation
import PDFKit

func needsRefresh<T>(_ dataset: Dataset<T>?, team: String, week: Week, scope: Set<String>, now: Date,
                     maxAge: TimeInterval? = nil, weekly: Bool = false) -> Bool {
    guard let data = dataset, data.favourite == team, data.season == seasonYear(week),
          scope.isSubset(of: Set(data.scope)), !weekly || data.week == week else { return true }
    if let age = maxAge { return now.timeIntervalSince(data.updatedAt) >= age || data.updatedAt > now }
    return false
}

@MainActor
final class WeeklyStore {
    let cacheURL: URL
    private let fetch: (URL) async throws -> Data
    private var generation = 0
    private var desiredKey = ""
    private var running: (id: UUID, generation: Int, task: Task<SnapshotResult, Never>)?

    init(cacheURL: URL? = nil, fetch: @escaping (URL) async throws -> Data = fetchData) {
        self.fetch = fetch
        self.cacheURL = cacheURL ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Tipoff/weekly-snapshot.json")
    }
    func cached() -> Snapshot? {
        guard let data = try? Data(contentsOf: cacheURL) else { return nil }
        if let value = try? JSONDecoder().decode(Snapshot.self, from: data), value.version == 2 { return value }
        return migrateLegacy(data)
    }
    func load(team: String, now: Date = Date()) async -> SnapshotResult {
        guard nbaNames[team] != nil else { return SnapshotResult(snapshot: nil, error: "Choose a valid NBA team.") }
        let week = Week(now: now)
        let key = "\(team)|\(week.start.timeIntervalSince1970)|\(week.timeZone)"
        if desiredKey != key { desiredKey = key; generation += 1 }
        let token = generation
        if let active = running {
            if active.generation == token { return await active.task.value }
            _ = await active.task.value
            guard token == generation else { return SnapshotResult(snapshot: nil, error: "Selection changed; obsolete request discarded.") }
            if running?.id == active.id { running = nil }
            return await load(team: team, now: now)
        }
        let id = UUID()
        let task = Task { await self.collect(team: team, week: week, now: now, token: token) }
        running = (id, token, task)
        defer { if running?.id == id { running = nil } }
        return await task.value
    }

    private func collect(team: String, week: Week, now: Date, token: Int) async -> SnapshotResult {
        var snapshot = cached() ?? Snapshot(team: team, week: week)
        snapshot.team = team; snapshot.week = week
        let season = seasonYear(week)
        var changed = false
        var failures = snapshot.failures
        func dataset<T>(_ value: T, scope: Set<String>, sources: [String]) -> Dataset<T> {
            Dataset(value: value, updatedAt: now, favourite: team, week: week, season: season, scope: scope.sorted(), sources: sources)
        }
        let scheduleDue = needsRefresh(snapshot.schedule, team: team, week: week, scope: [team], now: now, maxAge: 3600, weekly: true)
        if scheduleDue {
            do {
                var games: [Game] = []
                var note: String?
                let urls = [2, 3].map { scheduleURL(team: team, season: season, type: $0) }
                for (type, url) in zip([2, 3], urls) {
                    let bytes = try await fetch(url)
                    games += try parseSchedule(bytes, team: team, week: week, type: type)
                    if type == 3, try jsonObject(bytes)["requestedSeason"] == nil {
                        note = "Playoff schedule is not yet published; regular-season games are shown."
                    }
                }
                let unique = Dictionary(games.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }).values.sorted { $0.start < $1.start }
                snapshot.schedule = dataset(unique, scope: relevantTeams(unique, favourite: team), sources: urls.map(\.absoluteString))
                snapshot.schedule?.note = note
                failures.removeValue(forKey: "schedule"); changed = true
            } catch { failures["schedule"] = error.localizedDescription }
        }
        guard token == generation else { return SnapshotResult(snapshot: nil, error: "Selection changed; obsolete request discarded.") }
        let scheduleCurrent = snapshot.schedule?.favourite == team && snapshot.schedule?.week == week
        let relevant = scheduleCurrent ? relevantTeams(snapshot.schedule!.value, favourite: team) : Set([team])

        if needsRefresh(snapshot.standings, team: team, week: week, scope: relevant, now: now, maxAge: 86400) {
            do {
                let values = try parseStandings(try await fetch(standingsURL), relevant: relevant, season: season)
                snapshot.standings = dataset(values, scope: relevant, sources: [standingsURL.absoluteString])
                failures.removeValue(forKey: "standings"); changed = true
            } catch { failures["standings"] = error.localizedDescription }
        }
        guard token == generation else { return SnapshotResult(snapshot: nil, error: "Selection changed; obsolete request discarded.") }
        if needsRefresh(snapshot.players, team: team, week: week, scope: relevant, now: now, weekly: true) {
            do {
                let url = playersURL(season: season)
                let values = try parsePlayers(try await fetch(url), relevant: relevant, season: season)
                snapshot.players = dataset(values, scope: relevant, sources: [url.absoluteString])
                failures.removeValue(forKey: "players"); changed = true
            } catch { failures["players"] = error.localizedDescription }
        }
        guard token == generation else { return SnapshotResult(snapshot: nil, error: "Selection changed; obsolete request discarded.") }

        // Frozen Sunday snapshot: scope changes alone never trigger another injury fetch.
        let injuryDue = snapshot.injuryAttempt?.team != team || snapshot.injuryAttempt?.week != week
        if injuryDue && scheduleCurrent {
            snapshot.injuryAttempt = InjuryAttempt(team: team, week: week)
            changed = true
            do {
                let pageURL = URL(string: "https://www.nba.com/players/injury-report")!
                let html = try await fetch(pageURL)
                guard let text = String(data: html, encoding: .utf8) else { throw DataFailure.message("Injury page is unreadable.") }
                let url = try latestReportURL(text)
                let bytes = try await fetch(url)
                guard let pdf = PDFDocument(data: bytes), pdf.pageCount > 0 else { throw DataFailure.message("Injury PDF is unreadable.") }
                let pages = (0..<pdf.pageCount).compactMap { pdf.page(at: $0)?.string }
                guard pages.count == pdf.pageCount else { throw DataFailure.message("Injury PDF has an unreadable page.") }
                let parsed = try parseInjuries(pages, relevant: relevant)
                snapshot.injury = dataset(InjuryReport(rows: parsed.0, coverage: parsed.1, timestamp: parsed.2, url: url.absoluteString), scope: relevant, sources: [pageURL.absoluteString, url.absoluteString])
                failures.removeValue(forKey: "injury")
            } catch { failures["injury"] = error.localizedDescription }
        } else if injuryDue { failures["injury"] = "Waiting for a verified weekly schedule before collecting opponents' injuries." }
        guard token == generation else { return SnapshotResult(snapshot: nil, error: "Selection changed; obsolete request discarded.") }

        // Drop removed opponents; added opponents remain outside the frozen injury scope.
        if snapshot.standings?.favourite == team {
            snapshot.standings?.value.removeAll { !relevant.contains($0.team) }
            snapshot.standings?.scope.removeAll { !relevant.contains($0) }
        }
        if snapshot.players?.favourite == team {
            snapshot.players?.value.removeAll { !relevant.contains($0.team) }
            snapshot.players?.scope.removeAll { !relevant.contains($0) }
        }
        if snapshot.injury?.favourite == team {
            snapshot.injury?.value.rows.removeAll { !relevant.contains($0.team) }
            snapshot.injury?.value.coverage.removeAll { !relevant.contains($0.team) }
            snapshot.injury?.scope.removeAll { !relevant.contains($0) }
            if let players = snapshot.players, players.favourite == team, players.season == season {
                for index in snapshot.injury!.value.rows.indices {
                    let row = snapshot.injury!.value.rows[index]
                    snapshot.injury!.value.rows[index].playerID = matchingPlayerID(row, players: players.value)
                }
            }
        }
        snapshot.failures = failures
        if changed {
            do {
                try FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try JSONEncoder().encode(snapshot).write(to: cacheURL, options: .atomic)
            } catch { return SnapshotResult(snapshot: snapshot, error: "Could not save cache: \(error.localizedDescription)") }
        }
        return SnapshotResult(snapshot: snapshot, error: nil)
    }
}

// Migrate the old weekly cache without discarding/re-fetching its injury snapshot.
private struct LegacySnapshot: Decodable {
    let version: Int
    let team: String
    let week: Week
    let collectedAt: Date
    let scheduleSource: String
    let games: [Game]
    let injuries: [Injury]
    let coverage: [Coverage]
    let reportTimestamp: String?
    let reportURL: String?
}
func migrateLegacy(_ data: Data) -> Snapshot? {
    guard let old = try? JSONDecoder().decode(LegacySnapshot.self, from: data), old.version == 1 else { return nil }
    let scope = relevantTeams(old.games, favourite: old.team).sorted()
    var result = Snapshot(team: old.team, week: old.week)
    let games = old.games.map { value -> Game in
        var game = value; game.timeConfirmed = true; game.status = "Status unavailable"; return game
    }
    result.schedule = Dataset(value: games, updatedAt: old.collectedAt, favourite: old.team, week: old.week, season: seasonYear(old.week), scope: scope, sources: [old.scheduleSource])
    result.injuryAttempt = InjuryAttempt(team: old.team, week: old.week)
    if let timestamp = old.reportTimestamp, let url = old.reportURL {
        result.injury = Dataset(value: InjuryReport(rows: old.injuries, coverage: old.coverage, timestamp: timestamp, url: url), updatedAt: old.collectedAt, favourite: old.team, week: old.week, season: seasonYear(old.week), scope: scope, sources: [url])
    } else { result.failures["injury"] = "Legacy weekly snapshot did not contain an available injury report." }
    return result
}
