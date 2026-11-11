import AppKit
import Foundation
import StalkerCore

/// Today's work time in the menu bar, against a daily target: "2h 20m / 6.5 h".
///
/// It owns no data. Every refresh re-reads the database the sampler writes and the
/// notes file, then asks `StalkerCore` for the figure using the same slicing
/// `stalker report` uses, so the two can only ever agree.
///
/// Reading, never writing. The sampler is the single writer to that database, and
/// this process must not become a second one.

/// Hours in a day's work, until the menu says otherwise.
let defaultGoalHours = 6.5

/// Offered in the menu. Anything else is typed into Custom….
let goalChoices: [Double] = [4, 5, 6, 6.5, 7, 8]

/// The category the bar watches. `totals` rolls subcategories into their parent, so
/// this counts a "work/Meeting" too.
let trackedCategory = "work"

/// Five minutes. The figure moves slowly, and the sampler only looks every 30
/// seconds, so anything faster would spend power to show the same text.
let refreshSeconds: TimeInterval = 300

@MainActor final class BarApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var timer: Timer?
    private let home = FileManager.default.homeDirectoryForCurrentUser.path
    private lazy var paths = Paths.standard(home: home)
    private let defaults = UserDefaults.standard
    /// The last figure read, so the menu heading and the bar agree without the menu
    /// having to read the day a second time.
    private var lastSeconds: Int?

    private var goalHours: Double { defaults.double(forKey: "goalHours") }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // No Dock icon: the status item is the whole interface.
        NSApp.setActivationPolicy(.accessory)
        defaults.register(defaults: ["goalHours": defaultGoalHours])

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "briefcase",
                                           accessibilityDescription: "Work today")
        statusItem.button?.imagePosition = .imageLeading

        refresh()
        rebuildMenu()
        // Tolerance lets the OS coalesce this with other timers rather than waking
        // the machine on its own account.
        let t = Timer(timeInterval: refreshSeconds, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        t.tolerance = 30
        RunLoop.main.add(t, forMode: .common)
        timer = t

        // A timer that was due during sleep fires late, which would leave a stale
        // figure up there for the first minutes after the lid opens.
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        timer?.invalidate()
    }

    @objc private func didWake() { refresh() }

    private func refresh() {
        do {
            lastSeconds = try todayTrackedSeconds()
            statusItem.button?.toolTip = "\(trackedCategory) today, as stalker sees it"
        } catch {
            lastSeconds = nil
            statusItem.button?.toolTip = "stalker could not read today: \(error)"
        }
        statusItem.button?.title = " " + barTitle(workSeconds: lastSeconds, goalHours: goalHours)
    }

    /// Today's seconds in `trackedCategory`, read fresh.
    ///
    /// Opened and closed on every refresh on purpose: a day's reading is a few
    /// hundred rows, and holding nothing open means the bar picks up a `stalker
    /// setup` that happened after it started, with no restart.
    private func todayTrackedSeconds() throws -> Int {
        let rules = try parseRules(try String(contentsOfFile: paths.rulesPath, encoding: .utf8),
                                   homeDirectory: home)
        let tz = TimeZone.current
        let range = dayRange(nil, now: Int(Date().timeIntervalSince1970), timeZone: tz)
        // Re-read every time, which is what makes a correction to the notes file
        // correct the bar. A missing file is simply no notes.
        let notes = try parseNotes(try readNotes(path: paths.notesPath),
                                   activities: Set(rules.activities), timeZone: tz)
        let store = try Store(path: paths.dbPath)
        let ivs = try store.intervals(from: range.from, to: range.to)
        return categorySeconds(trackedCategory, intervals: ivs, notes: notes,
                               bucketSecs: bucketSeconds, rules: rules,
                               from: range.from, to: range.to)
    }

    // --- the menu ---

    /// Re-read before the menu draws, so the heading is never older than the click
    /// that opened it.
    func menuWillOpen(_ menu: NSMenu) {
        refresh()
        rebuildMenu()
    }

    /// Rebuilt rather than mutated, because the heading and the tick both move.
    private func rebuildMenu() {
        let menu = statusItem.menu ?? NSMenu()
        menu.removeAllItems()
        menu.delegate = self

        // No action, so AppKit draws it greyed: a line to read, not a thing to click.
        item(menu, menuHeading(workSeconds: lastSeconds, goalHours: goalHours))
        menu.addItem(.separator())

        item(menu, "Work goal")
        for hours in goalChoices {
            item(menu, "\(formatGoal(hours)) h", #selector(setGoal(_:)),
                 value: hours, checked: hours == goalHours, indented: true)
        }
        // A goal already set by hand belongs in the list too, otherwise 7.25 would
        // show no tick anywhere and look like it had not taken.
        if !goalChoices.contains(goalHours) {
            item(menu, "\(formatGoal(goalHours)) h", #selector(setGoal(_:)),
                 value: goalHours, checked: true, indented: true)
        }
        item(menu, "Custom…", #selector(customGoal), indented: true)

        menu.addItem(.separator())
        item(menu, "Quit", #selector(quit))
        statusItem.menu = menu
    }

    @discardableResult
    private func item(_ menu: NSMenu, _ title: String, _ action: Selector? = nil,
                      value: Any? = nil, checked: Bool = false,
                      indented: Bool = false) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
        i.target = self
        i.representedObject = value
        i.state = checked ? .on : .off
        i.indentationLevel = indented ? 1 : 0
        menu.addItem(i)
        return i
    }

    @objc private func setGoal(_ sender: NSMenuItem) {
        guard let hours = sender.representedObject as? Double else { return }
        defaults.set(hours, forKey: "goalHours")
        refresh()
    }

    @objc private func customGoal() {
        let alert = NSAlert()
        alert.messageText = "Daily work goal"
        alert.informativeText = "Hours in a day's work."
        let field = NSTextField(string: formatGoal(goalHours))
        field.frame = NSRect(x: 0, y: 0, width: 260, height: 24)
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        // An accessory app has no windows of its own in front, so the alert has to
        // ask for the foreground or it opens behind whatever was there.
        NSApp.activate(ignoringOtherApps: true)
        alert.window.initialFirstResponder = field
        // Re-asks rather than discarding a typo in silence.
        while alert.runModal() == .alertFirstButtonReturn {
            if let hours = parseGoalHours(field.stringValue) {
                defaults.set(hours, forKey: "goalHours")
                refresh()
                return
            }
            alert.informativeText = "Hours in a day's work, from 0 to 24. Try 6.5."
        }
    }

    @objc private func quit() { NSApp.terminate(nil) }
}

let app = NSApplication.shared
let delegate = BarApp()
app.delegate = delegate
app.run()
