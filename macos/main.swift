import AppKit
import WebKit

final class AppDelegate: NSObject, NSApplicationDelegate, WKScriptMessageHandler {
    var window: NSWindow!
    var webView: WKWebView!
    let weeklyStore = WeeklyStore()
    var weekTimer: Timer?
    var widget: WidgetWindow!
    var statusItem: NSStatusItem!
    var activeTeam = UserDefaults.standard.string(forKey: "tipoff.favouriteTeam")
    var lastWidgetRefresh = Date.distantPast
    var widgetDay = Calendar.current.startOfDay(for: Date())

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        let appMenu = makeMenu()
        let item = NSMenuItem()
        item.submenu = appMenu
        menu.addItem(item)
        NSApp.mainMenu = menu

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        for name in ["exitApp", "weeklySnapshot", "showWidget"] {
            configuration.userContentController.add(self, name: name)
        }
        webView = WKWebView(frame: .zero, configuration: configuration)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 920, height: 930),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "Tipoff"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 420, height: 600)
        window.contentView = webView
        window.center()
        window.setFrameAutosaveName("TipoffMainWindow")
        if let page = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "web") {
            webView.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        }
        widget = WidgetWindow(handler: self)
        widget.loading(team: activeTeam)
        widget.show()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "basketball", accessibilityDescription: "Tipoff")
        if statusItem.button?.image == nil { statusItem.button?.title = "🏀" }
        statusItem.menu = makeMenu()
        if activeTeam == nil { openSettings() }
        else { refreshData() }
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(wakeRefresh), name: NSWorkspace.didWakeNotification, object: nil)
        // Week rollover checks stay local. Wake checks refresh only expired datasets.
        weekTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.checkWeek()
            guard let self = self else { return }
            let today = Calendar.current.startOfDay(for: Date())
            if today != self.widgetDay || Date().timeIntervalSince(self.lastWidgetRefresh) >= 3600 {
                self.widgetDay = today
                self.refreshData()
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if activeTeam == nil { openSettings() } else { showWidget() }
        return true
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame,
              message.frameInfo.request.url?.isFileURL == true else { return }
        if message.name == "exitApp", message.body as? String == "quit" {
            NSApp.terminate(nil)
        } else if message.name == "widgetSettings" || message.name == "showWidget" {
            if message.name == "widgetSettings" { openSettings() } else { showWidget() }
        } else if message.name == "hideWidget" {
            widget.hide()
        } else if message.name == "weeklySnapshot", let body = message.body as? [String: String],
                  let team = body["team"], let requestID = body["requestID"] {
            guard nbaNames[team] != nil else { return }
            if activeTeam != team {
                activeTeam = team
                UserDefaults.standard.set(team, forKey: "tipoff.favouriteTeam")
                widget.loading(team: team)
                widget.show()
            }
            refreshData(requestID: requestID)
        }
    }
    @objc func showWidget() { widget.show() }
    @objc func openSettings() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: "Show Widget", action: #selector(showWidget), keyEquivalent: "")
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Tipoff", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }

    private func refreshData(requestID: String? = nil) {
        guard let team = activeTeam else { return }
        lastWidgetRefresh = Date()
        if requestID == nil {
            widget.update(widgetData(team: team, snapshot: weeklyStore.cached()))
        }
        Task { @MainActor in
            let result = await weeklyStore.load(team: team)
            guard activeTeam == team else { return }
            widget.update(widgetData(team: team, snapshot: result.snapshot))
            guard let requestID = requestID else { return }
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            guard let data = try? encoder.encode(result), let json = String(data: data, encoding: .utf8),
                  let idData = try? JSONSerialization.data(withJSONObject: [requestID]),
                  let idJSON = String(data: idData, encoding: .utf8) else { return }
            _ = try? await webView.evaluateJavaScript("window.receiveWeeklySnapshot(\(json), \(idJSON)[0])")
        }
    }

    @objc func wakeRefresh() {
        refreshData()
        webView?.evaluateJavaScript("window.checkWeeklySnapshot?.(true)", completionHandler: nil)
    }
    @objc func checkWeek() {
        webView?.evaluateJavaScript("window.checkWeeklySnapshot?.()", completionHandler: nil)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
