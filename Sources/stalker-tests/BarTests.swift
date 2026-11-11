import Foundation
import StalkerCore

/// Tests for what the menu bar shows: the title text, and the day's work figure
/// behind it. The figure has to agree with `stalker report` to the second, so it
/// is read through the same slicing the report uses rather than recomputed.

@MainActor func barTitleTests(_ t: T) {
    // Under an hour there is no hour part, so a fresh morning reads as plain minutes.
    t.eq(barTitle(workSeconds: 49 * 60, goalHours: 6.5), "49m / 6.5 h",
         "under an hour shows minutes only")
    t.eq(barTitle(workSeconds: 2 * 3600 + 20 * 60, goalHours: 6.5), "2h 20m / 6.5 h",
         "past an hour shows hours and minutes")
    t.eq(barTitle(workSeconds: 0, goalHours: 6.5), "0m / 6.5 h",
         "before any work the bar reads zero rather than going blank")
    // Nothing clamps at the goal. A long day should be visible as a long day.
    t.eq(barTitle(workSeconds: 7 * 3600 + 10 * 60, goalHours: 6.5), "7h 10m / 6.5 h",
         "past the goal it keeps counting")
    // Minutes are exact. 49m stays 49m, never rounded up to a friendlier 50m.
    t.eq(barTitle(workSeconds: 49 * 60 + 59, goalHours: 6.5), "49m / 6.5 h",
         "part-minutes are dropped, not rounded up")
    // A whole-number goal has no decimal to show, so "7 h" rather than "7.0 h".
    t.eq(barTitle(workSeconds: 3600, goalHours: 7), "1h 00m / 7 h",
         "a whole-number goal drops the decimal")
    // A day that could not be read is not a day with no work in it. "0m" would be a
    // lie told in the same breath as the target, so there is a dash instead.
    t.eq(barTitle(workSeconds: nil, goalHours: 6.5), "— / 6.5 h",
         "an unreadable day shows a dash, not a zero")
}

@MainActor func barMenuTests(_ t: T) {
    // The heading says the same thing as the bar, in words that read as a sentence
    // once there is room for them.
    t.eq(menuHeading(workSeconds: 4440, goalHours: 6.5), "Today: 1h 14m of 6.5 h",
         "the heading spells out the day against the goal")
    t.eq(menuHeading(workSeconds: 0, goalHours: 6.5), "Today: 0m of 6.5 h",
         "a day not started yet still names the goal")
    // Claiming "0m of 6.5 h" when nothing could be read would invent a fact.
    t.eq(menuHeading(workSeconds: nil, goalHours: 6.5), "Today: nothing read",
         "an unreadable day says so instead of naming a figure")

    // --- what the Custom… box accepts ---
    t.eq(parseGoalHours("7"), 7, "a whole number of hours")
    t.eq(parseGoalHours("6.5"), 6.5, "a half hour")
    t.eq(parseGoalHours("  7.25  "), 7.25, "surrounding space is ignored")
    t.eq(parseGoalHours("8h"), 8, "a trailing h is what people type, so it is allowed")
    t.eq(parseGoalHours("24"), 24, "a whole day is the upper limit")

    // A goal of zero would render as "1h 14m / 0 h" and mean nothing, so it is not
    // a goal. Neither is a negative one, or one longer than a day.
    t.eq(parseGoalHours("0"), nil, "zero is not a goal")
    t.eq(parseGoalHours("-2"), nil, "a negative goal is rejected")
    t.eq(parseGoalHours("25"), nil, "more than a day is rejected")
    t.eq(parseGoalHours(""), nil, "an empty box changes nothing")
    t.eq(parseGoalHours("soon"), nil, "words are rejected")
}

@MainActor func barFigureTests(_ t: T) {
    let rules = try! parseRules("""
    default = "unclear"

    [[rule]]
    app = "com.test.term"
    category = "work"

    [[rule]]
    app = "com.microsoft.edgemac"
    category = "fun"
    """, homeDirectory: "/Users/alex")

    // Deliberately unequal, and together 4500s, so a figure that silently returned
    // the whole day or the wrong category would not pass as the right answer.
    let ivs = [
        mkInterval(0, 1800, bundle: "com.test.term", app: "Ghostty", ctx: "/a"),
        mkInterval(1800, 4500, bundle: "com.microsoft.edgemac", ctx: "youtube.com/watch"),
    ]

    t.eq(categorySeconds("work", intervals: ivs, notes: [], bucketSecs: 1800,
                         rules: rules, from: 0, to: 86_400), 1800,
         "the bar counts recorded work time")
    t.eq(categorySeconds("fun", intervals: ivs, notes: [], bucketSecs: 1800,
                         rules: rules, from: 0, to: 86_400), 2700,
         "and counts the category asked for, not the day's total")

    // A meeting logged by hand belongs in the figure too, otherwise the bar would
    // disagree with the report the moment the laptop was shut for an hour.
    let notes = [Note(activity: "work/Meeting", span: Span(7200, 9000), line: 1)]
    t.eq(categorySeconds("work", intervals: ivs, notes: notes, bucketSecs: 1800,
                         rules: rules, from: 0, to: 86_400), 3600,
         "hand-logged work counts alongside recorded work")

    // A subcategory's time is part of its parent, so the figure must not drop it.
    t.eq(categorySeconds("work/Meeting", intervals: ivs, notes: notes, bucketSecs: 1800,
                         rules: rules, from: 0, to: 86_400), 1800,
         "a subcategory can still be asked for on its own")

    t.eq(categorySeconds("work", intervals: [], notes: [], bucketSecs: 1800,
                         rules: rules, from: 0, to: 86_400), 0,
         "a day with nothing recorded is zero, not a crash")

    // The whole point of the shared helper: one reading, two displays. If these
    // ever diverge the bar is quietly lying about the day.
    let day = daySlices(ivs, notes: notes, bucketSecs: 1800, rules: rules, from: 0, to: 86_400)
    t.eq(totals(day.slices).first { $0.category == "work" }?.seconds,
         categorySeconds("work", intervals: ivs, notes: notes, bucketSecs: 1800,
                         rules: rules, from: 0, to: 86_400),
         "the bar's figure is the report's figure")
}
