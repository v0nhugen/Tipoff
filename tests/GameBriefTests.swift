import Foundation

@MainActor
func runGameBriefTests() async {
    let analysis = GameAnalysis(gameID: "brief-fixture", rating: .casual, tone: "casual", provisional: true, replay: true,
                                summary: "The saved records suggest an uneven matchup, with unconfirmed availability keeping this a modest pick.",
                                stakes: "No specific stakes verified.", players: "Availability unknown.", storyline: "No sourced news.", matchup: "Uneven saved records.", note: "Replay context, not game review.")
    let output = "Saved records suggest an uneven matchup, but the leading scorers offer some appeal. Availability is unconfirmed, so this remains a modest replay pick rather than a confident recommendation."
    let fallback = briefFallback(analysis)
    precondition(fallback.text.split(whereSeparator: \.isWhitespace).count <= 80 && !fallback.text.contains("Replay context:"))
    precondition(fallback.source == "Saved facts")
    let generated = validatedBrief(output, analysis: analysis)
    precondition(generated?.source == "On-device AI" && generated!.text.split(whereSeparator: \.isWhitespace).count <= 80)
    precondition(validatedBrief(String(repeating: "long ", count: 110), analysis: analysis) == nil, "Overlong summaries rejected")
    precondition(validatedBrief("Both sides are healthy and will play in a revenge rivalry game that promises a thriller with overtime.", analysis: analysis) == nil, "Unsupported participation/news/result claims rejected")
    precondition(validatedBrief("A score of 120 points reveals how the game went, with a comfortable result and several impressive individual performances.", analysis: analysis) == nil, "Invented numbers rejected")
    precondition(validatedBrief("This is a MUST WATCH game, with leading scorers offering appeal despite unconfirmed availability and uneven records in the saved context.", analysis: analysis) == nil, "AI must not rewrite the deterministic category")
    precondition(validatedBrief("An intriguing rivalry-style matchup could offer a thriller, but player availability remains unconfirmed and the saved evidence supports a cautious look.", analysis: analysis) != nil, "Harmless descriptive vocabulary no longer triggers keyword bans")
    precondition(validatedBrief("WATCH IF FREE: The teams offer some appeal, though player availability is still unconfirmed and matchup context remains limited.", analysis: analysis) != nil, "Repeating the assigned category is harmless")
    let longer = "The saved records point to an uneven matchup, so the main appeal comes from the leading scorers rather than a closely balanced contest. Their season scoring offers something to keep an eye on, but participation in this game remains unconfirmed. Keep expectations measured: the available evidence supports a casual look rather than a confident recommendation to prioritise this matchup."
    precondition(longer.split(whereSeparator: \.isWhitespace).count > 40 && validatedBrief(longer, analysis: analysis) != nil, "Three-sentence summaries beyond the old limit are accepted")
    let qualifying = validatedBrief("The saved matchup offers some appeal but limited verified context. A cautious assessment is appropriate rather than a confident recommendation to prioritise it.", analysis: analysis)
    precondition(qualifying?.text.contains("Replay context:") == false && qualifying?.text.contains("unconfirmed") == true, "No replay prefix; uncertainty remains clear")
    let labelled = validatedBrief("Replay context: The leading scorers offer a reason to tune in, though uneven records temper the appeal and player availability remains unconfirmed.", analysis: analysis)
    precondition(labelled != nil && !labelled!.text.lowercased().contains("replay context"), "Remove model-generated replay label")
    let evidence = GameBriefWriter.evidence(analysis)
    let facts = try! JSONSerialization.jsonObject(with: Data(evidence.utf8)) as! [String: String]
    precondition(facts["assigned_rating"] == "WATCH IF FREE" && facts["rating_reason"] == analysis.summary, "Writer receives the fixed category and its actual rationale")
    precondition(evidence.contains(analysis.matchup) && evidence.contains(analysis.players), "Concrete matchup evidence retained")
    let numeric = GameAnalysis(gameID: "numeric-evidence", rating: .casual, tone: "casual", provisional: true, replay: true,
        summary: "Worth considering, but unconfirmed availability keeps this below must-watch.", stakes: "Regular-season game.", players: "Leading players unconfirmed.",
        storyline: "Season scoring leaders: Example Player (24.2 PPG) vs Another Player (21.2 PPG).", matchup: "DET 17–14, CHI 11–19. Records are not closely matched. Opponent is below .500.", note: "Replay context.")
    let priority = GameAnalysis(gameID: "priority-reason", rating: .mustWatch, tone: "must-watch", provisional: true, replay: false,
        summary: "The opponent is .500 or better and the saved records are closely matched. The matchup is compelling, while availability remains uncertain.",
        stakes: "Same-conference regular-season matchup; specific seeding stakes unverified.", players: "Leading scorers unconfirmed.",
        storyline: "Season scoring leaders offer potential appeal.", matchup: "LAL 23–8, MEM 22–11. Similar winning percentages. Opponent is .500 or better.", note: "Weekly snapshot.")
    let priorityFacts = GameBriefWriter.evidence(priority)
    precondition(priorityFacts.contains("MUST WATCH") && priorityFacts.contains("closely matched") && priorityFacts.contains("Los Angeles Lakers") && priorityFacts.contains("Memphis Grizzlies"), "Prompt explains the actual must-watch decision and identifies both teams")
    precondition(validatedBrief("The teams are tied in the conference, making this a high stakes contest between the leading scorers, though availability is unconfirmed.", analysis: priority) == nil, "Similar records cannot become an invented conference tie")
    precondition(validatedBrief("Luka Doncic is the league's top scorer and Ty Jerome is the league's second-highest scorer, making this a compelling matchup while availability remains unconfirmed.", analysis: priority) == nil, "Team scoring leaders cannot become invented league rankings")
    let specificFallback = briefFallback(numeric)
    precondition(specificFallback.text.contains("DET 17–14") && specificFallback.text.contains("Example Player"), "Failure summary retains game-specific records and scoring leaders")
    precondition(!specificFallback.text.contains("Some appeal here") && specificFallback.text.contains("unconfirmed"), "Generic verdict removed; availability qualified")
    let qualitative = GameBriefWriter.evidence(numeric)
    precondition(!qualitative.contains("must-watch") && qualitative.contains("PPG") && qualitative.contains("17–14"), "Prompt includes saved stats and records without copying category wording into the rationale")
    precondition(qualitative.contains("Example Player") && qualitative.contains("not closely matched"), "Player names and qualitative matchup retained")
    precondition(validatedBrief("Example Player averages 24.20 points, offering a scoring hook despite uneven records and unconfirmed player availability.", analysis: numeric) != nil, "Equivalent decimal formatting must not reject a saved statistic")
    var calls = 0
    let writer = GameBriefWriter(generate: { input in calls += 1; precondition(input.contains("rating_reason")); await Task.yield(); return output })
    precondition(writer.availableBrief(analysis).source == "Preparing summary", "Show loading rather than a canned verdict before generation")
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
