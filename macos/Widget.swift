import AppKit
import WebKit

struct WidgetData: Encodable {
    let team: String?
    let teamNames = nbaNames
    let day: Date
    let games: [Game]
    let available: Bool
    let updatedAt: Date?
    let stale: Bool
    let message: String?
    var analyses: [GameAnalysis] = []
    var briefs: [GameBrief] = []
    var records: [String: String] = [:]
}

func widgetData(team: String?, snapshot: Snapshot?, now: Date = Date(), zone: TimeZone = .current) -> WidgetData {
    guard let team = team else { return WidgetData(team: nil, day: now, games: [], available: false, updatedAt: nil, stale: false, message: "Choose your favourite team to get started.") }
    guard let schedule = snapshot?.schedule, schedule.favourite == team, schedule.week == Week(now: now, zone: zone) else {
        return WidgetData(team: team, day: now, games: [], available: false, updatedAt: nil, stale: true, message: "Today’s schedule is unavailable.")
    }
    var calendar = Calendar(identifier: .gregorian); calendar.timeZone = zone
    let games = schedule.value.filter { calendar.isDate($0.start, inSameDayAs: now) && [$0.home, $0.away].contains(team) }.sorted { $0.start < $1.start }
    let stale = now.timeIntervalSince(schedule.updatedAt) >= 3600 || schedule.updatedAt > now || snapshot?.failures["schedule"] != nil
    var records: [String: String] = [:]
    if let standings = snapshot?.standings, standings.favourite == team, standings.season == seasonYear(Week(now: now, zone: zone)) {
        let relevant = Set(games.flatMap { [$0.home, $0.away] })
        let staleRecords = now.timeIntervalSince(standings.updatedAt) >= 86400 || standings.updatedAt > now || snapshot?.failures["standings"] != nil
        for row in standings.value where relevant.contains(row.team) {
            records[row.team] = "\(row.wins)–\(row.losses)" + (staleRecords ? "*" : "")
        }
    }
    return WidgetData(team: team, day: now, games: games, available: true, updatedAt: schedule.updatedAt, stale: stale, message: nil,
                      analyses: games.map { analyseGame($0, favourite: team, snapshot: snapshot!, now: now, zone: zone) }, records: records)
}

private final class CompanionPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        // Allow the ball to reach the screen edges while dragging; placement settles on release.
        frameRect
    }
}

private final class CompanionWebView: WKWebView {
    var ballRect = NSRect(x: 16, y: 16, width: 80, height: 80)
    var dragStarted: (() -> Void)?
    var dragEnded: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let nativePoint = NSPoint(x: point.x, y: isFlipped ? bounds.height - point.y : point.y)
        guard let window = window, ballRect.contains(nativePoint) else {
            super.mouseDown(with: event); return
        }
        let origin = window.frame.origin
        dragStarted?()
        window.performDrag(with: event)
        let moved = abs(window.frame.origin.x-origin.x) >= 3 || abs(window.frame.origin.y-origin.y) >= 3
        dragEnded?()
        if !moved { evaluateJavaScript("document.querySelector('#basketball').click()", completionHandler: nil) }
    }
}

final class WidgetWindow: NSObject, WKNavigationDelegate, WKScriptMessageHandler, NSWindowDelegate {
    let panel: NSPanel
    private let companion: CompanionWebView
    var webView: WKWebView { companion }
    private var data = widgetData(team: nil, snapshot: nil)
    private var ready = false
    private let briefWriter = GameBriefWriter()
    private var briefTask: Task<Void, Never>?
    private var briefRevision = 0
    private var bubbleOpen = true
    private var requestedHeight: CGFloat = 400
    private var ballCenter = NSPoint.zero
    private var dragging = false
    private var applyingPlacement = false
    private let positionKey = "TipoffBasketballPosition"

    init(handler: WKScriptMessageHandler) {
        let configuration = WKWebViewConfiguration()
        for name in ["widgetSettings", "hideWidget"] { configuration.userContentController.add(handler, name: name) }
        companion = CompanionWebView(frame: .zero, configuration: configuration)
        // No titlebar or native window material behind the companion.
        panel = CompanionPanel(contentRect: NSRect(x: 0, y: 0, width: 112, height: 112),
                               styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        webView.configuration.userContentController.add(self, name: "widgetLayout")
        panel.title = "Tipoff widget"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isMovable = true
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        webView.setValue(false, forKey: "drawsBackground")
        if #available(macOS 12.0, *) { webView.underPageBackgroundColor = .clear }
        panel.contentView = webView
        webView.navigationDelegate = self
        let saved = UserDefaults.standard.dictionary(forKey: positionKey)
        if let x = saved?["x"] as? Double, let y = saved?["y"] as? Double, x.isFinite, y.isFinite {
            ballCenter = NSPoint(x: x, y: y)
        } else if panel.setFrameUsingName("TipoffWidget") {
            // Preserve the ball position from the previous fixed bottom-right layout.
            ballCenter = NSPoint(x: panel.frame.maxX-58, y: panel.frame.minY+50)
        } else if let screen = NSScreen.main {
            ballCenter = NSPoint(x: screen.visibleFrame.maxX-72, y: screen.visibleFrame.minY+72)
        }
        panel.delegate = self
        companion.dragStarted = { [weak self] in self?.dragging = true }
        companion.dragEnded = { [weak self] in
            guard let self = self else { return }
            self.dragging = false
            self.repositionAfterMove()
        }
        applyPlacement()
        if let page = Bundle.main.url(forResource: "widget", withExtension: "html", subdirectory: "web") {
            webView.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        }
    }
    func show() {
        panel.orderFrontRegardless()
        if ready { webView.evaluateJavaScript("window.openTipoffBubble?.()", completionHandler: nil) }
    }
    func hide() { panel.orderOut(nil) }

    func update(_ value: WidgetData) {
        briefTask?.cancel()
        briefRevision += 1
        let revision = briefRevision
        data = value
        let analyses = value.analyses.filter { $0.rating != nil }
        data.briefs = analyses.map { briefWriter.availableBrief($0) }
        render() // Show the loading message until the summary request has completed.
        guard !analyses.isEmpty else { return }
        briefTask = Task { @MainActor [weak self] in
            guard let self = self else { return }
            var briefs: [GameBrief] = []
            for analysis in analyses { briefs.append(await briefWriter.brief(analysis)) }
            guard !Task.isCancelled, self.briefRevision == revision else { return }
            self.data.briefs = briefs
            self.render()
        }
    }
    func loading(team: String?) {
        briefTask?.cancel()
        briefRevision += 1
        data = WidgetData(team: team, day: Date(), games: [], available: false, updatedAt: nil, stale: false,
                          message: team == nil ? "Choose your favourite team to get started." : "Checking today’s game…")
        render()
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        ready = true
        applyPlacement()
        render()
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "widgetLayout", message.frameInfo.isMainFrame,
              message.frameInfo.request.url?.isFileURL == true,
              let body = message.body as? [String: Any], let open = body["open"] as? Bool,
              let requestedHeight = body["height"] as? Double, requestedHeight.isFinite else { return }
        bubbleOpen = open
        self.requestedHeight = CGFloat(requestedHeight)
        applyPlacement()
    }
    func windowDidMove(_ notification: Notification) { repositionAfterMove() }
    func windowDidChangeScreen(_ notification: Notification) { repositionAfterMove() }

    private func repositionAfterMove() {
        guard !dragging, !applyingPlacement else { return }
        ballCenter = NSPoint(x: panel.frame.minX + companion.ballRect.midX,
                             y: panel.frame.minY + companion.ballRect.midY)
        applyPlacement()
    }
    private func applyPlacement() {
        guard !applyingPlacement else { return }
        let screens = NSScreen.screens
        let screen = screens.first(where: { $0.frame.contains(ballCenter) }) ?? screens.min(by: { left, right in
            func distance(_ frame: NSRect) -> CGFloat {
                let dx = ballCenter.x - max(frame.minX, min(ballCenter.x, frame.maxX))
                let dy = ballCenter.y - max(frame.minY, min(ballCenter.y, frame.maxY))
                return dx*dx + dy*dy
            }
            return distance(left.frame) < distance(right.frame)
        })
        guard let bounds = screen?.visibleFrame else { return }
        let placement = companionPlacement(center: ballCenter, screen: bounds, open: bubbleOpen, requestedHeight: requestedHeight)
        applyingPlacement = true
        defer { applyingPlacement = false }
        companion.ballRect = placement.ball
        if panel.frame != placement.frame { panel.setFrame(placement.frame, display: true) }
        ballCenter = NSPoint(x: placement.frame.minX+placement.ball.midX, y: placement.frame.minY+placement.ball.midY)
        UserDefaults.standard.set(["x": Double(ballCenter.x), "y": Double(ballCenter.y)], forKey: positionKey)
        guard ready else { return }
        let payload: [String: Any] = [
            "ballX": Double(placement.ball.minX), "ballY": Double(placement.frame.height-placement.ball.maxY),
            "bubbleY": Double(placement.bubbleY), "bubbleHeight": Double(placement.bubbleHeight),
            "bubbleWidth": Double(placement.bubbleWidth), "tailX": Double(placement.tailX), "vertical": placement.vertical
        ]
        guard let bytes = try? JSONSerialization.data(withJSONObject: payload), let json = String(data: bytes, encoding: .utf8) else { return }
        webView.evaluateJavaScript("window.applyTipoffPlacement(\(json))", completionHandler: nil)
    }
    private func render() {
        guard ready else { return }
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        guard let bytes = try? encoder.encode(data), let json = String(data: bytes, encoding: .utf8) else { return }
        webView.evaluateJavaScript("window.renderTipoffWidget(\(json))", completionHandler: nil)
    }
}
