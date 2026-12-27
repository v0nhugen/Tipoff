import Foundation

@MainActor
func runGameBriefTests() async {
    let analysis = GameAnalysis(gameID: "brief-fixture", rating: .casual, tone: "casual", provisional: true, replay: true,
                                summary: "The saved records suggest an uneven matchup, with unconfirmed availability keeping this a modest pick.",
                                stakes: "No specific stakes verified.", players: "Availability unknown.", storyline: "No sourced news.", matchup: "Uneven saved records.", note: "Replay context, not game review.")
    let output = "Saved records suggest an uneven matchup, but the leading scorers offer some appeal. Availability is unconfirmed, so this remains a modest replay pick rather than a confident recommendation."
    let fallback = briefFallback(analysis)
    precondition(fallback.text.split(whereSeparator: \.isWhitespace).count <= 40 && fallback.text.contains("Replay"))
    precondition(fallback.source == "Saved facts")
    let generated = validatedBrief(output, analysis: analysis)
    precondition(generated?.source == "On-device AI" && generated!.text.split(whereSeparator: \.isWhitespace).count <= 40)
    precondition(validatedBrief(String(repeating: "long ", count: 50), analysis: analysis) == nil, "Overlong summaries rejected")
    precondition(validatedBrief("Both sides are healthy and will play in a revenge rivalry game that promises a thriller with overtime.", analysis: analysis) == nil, "Unsupported participation/news/result claims rejected")
    precondition(validatedBrief("A score of 120 points reveals how the game went, with a comfortable result and several impressive individual performances.", analysis: analysis) == nil, "Invented numbers rejected")
    precondition(validatedBrief("This is a MUST WATCH game, with leading scorers offering appeal despite unconfirmed availability and uneven records in the saved context.", analysis: analysis) == nil, "AI must not rewrite the deterministic category")
    let qualifying = validatedBrief("The saved matchup offers some appeal but limited verified context. A cautious assessment is appropriate rather than a confident recommendation to prioritise it.", analysis: analysis)
    precondition(qualifying?.text.contains("Replay context:") == true && qualifying?.text.contains("unconfirmed") == true, "Replay/uncertainty qualifiers enforced")
    let evidence = GameBriefWriter.evidence(analysis)
    precondition(!evidence.contains(analysis.summary) && !evidence.contains("WATCH IF FREE"), "Canned verdict/category excluded from model input")
    precondition(evidence.contains(analysis.matchup) && evidence.contains(analysis.players), "Concrete matchup evidence retained")
    let numeric = GameAnalysis(gameID: "numeric-evidence", rating: .casual, tone: "casual", provisional: true, replay: true,
        summary: "Worth considering, but unconfirmed availability keeps this below must-watch.", stakes: "Regular-season game.", players: "Leading players unconfirmed.",
        storyline: "Season scoring leaders: Example Player (24.2 PPG) vs Another Player (21.2 PPG).", matchup: "DET 17–14, CHI 11–19. Records are not closely matched. Opponent is below .500.", note: "Replay context.")
    let qualitative = GameBriefWriter.evidence(numeric)
    precondition(!qualitative.contains("must-watch") && !qualitative.contains("PPG") && !qualitative.contains(".500") && !qualitative.contains("17–14"), "Prompt excludes canned rating and numerical distractions")
    precondition(qualitative.contains("Example Player") && qualitative.contains("not closely matched"), "Player names and qualitative matchup retained")
    var calls = 0
    let writer = GameBriefWriter(generate: { input in calls += 1; precondition(!input.contains(analysis.summary)); await Task.yield(); return output })
    async let first = writer.brief(analysis)
    async let duplicate = writer.brief(analysis)
    let (a,b) = await (first, duplicate)
    precondition(a.text == b.text && calls == 1, "Duplicate generation shares one job")
    _ = await writer.brief(analysis)
    precondition(calls == 1 && writer.availableBrief(analysis).source == "On-device AI", "Unchanged evidence reuses generated summary")
    let unavailable = GameBriefWriter(generate: { _ in throw DataFailure.message("Unavailable fixture") })
    let result = await unavailable.brief(analysis)
    precondition(result.source == "Saved facts" && !result.text.isEmpty && result.diagnostic != nil, "Model failure leaves a usable compact paragraph")
    print("Passed: compact briefs, word limits, uncertainty/replay qualifiers, unsupported-claim guards, generation caching and fallback.")
}
