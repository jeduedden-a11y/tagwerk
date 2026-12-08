import XCTest
@testable import TagwerkCore

final class BalanceTests: XCTestCase {
    /// The app's demo pattern (DemoData.swift): day i before today, i = 0 is yesterday; today only writing and running.
    func demoDone(today: String) -> [String: Set<String>] {
        var done: [String: Set<String>] = [:]
        for i in 0..<30 {
            let key = DayKey.adding(-(i + 1), to: today)
            let pattern: [String: Bool] = ["reading": i % 3 == 0, "writing": i % 4 == 1, "gym": i % 2 == 0 || i % 7 == 3,
                                           "food": i % 9 != 4, "laufen": i % 6 == 2]
            for (k, v) in pattern where v { done[k, default: []].insert(key) }
        }
        done["writing", default: []].insert(today)
        done["laufen", default: []].insert(today)
        return done
    }

    func testWindowsMatchTheVaultsHabitsOverview() {
        let today = "2026-12-07"
        let done = demoDone(today: today)
        let week = Balance.window(days: 7, today: today, habits: HabitConfig.defaults, done: done)
        XCTAssertEqual(week.first, "2026-12-01")
        XCTAssertEqual(week.last, today)
        XCTAssertEqual(week.entries.map(\.key), ["gym", "laufen", "writing", "reading", "food"])
        XCTAssertEqual(week.entries.map(\.done), [4, 2, 3, 2, 5])
        XCTAssertEqual(week.score, 1.5238, accuracy: 0.0005)
        XCTAssertEqual(Balance.window(days: 14, today: today, habits: HabitConfig.defaults, done: done).score, 0.7619, accuracy: 0.0005)
        let month = Balance.window(days: 30, today: today, habits: HabitConfig.defaults, done: done)
        XCTAssertEqual(month.score, 0.5278, accuracy: 0.0005)
        XCTAssertEqual(month.ratio, 1.1056, accuracy: 0.0005)
        XCTAssertEqual(month.entry("reading")?.done, 10)
        XCTAssertEqual(month.entry("reading")?.expected ?? 0, 90.0 / 7, accuracy: 0.0001)
        XCTAssertEqual(month.entry("laufen")?.score ?? 0, 2.0, accuracy: 0.0001)
        // Days in the future or before the window do not count.
        var extra = done
        extra["gym", default: []].formUnion(["2026-12-08", "2026-11-01"])
        XCTAssertEqual(Balance.window(days: 7, today: today, habits: HabitConfig.defaults, done: extra).entry("gym")?.done, 4)
    }

    func testSentencesSummarizeTheMainMessage() {
        let today = "2026-12-07"
        let done = demoDone(today: today)
        let w = Balance.standardDays.map { Balance.window(days: $0, today: today, habits: HabitConfig.defaults, done: done) }
        XCTAssertEqual(Balance.summary(w[2]), "Gym und Laufen liegen über Soll, Lesen fehlt am meisten.")
        XCTAssertEqual(Balance.comparison(w),
                       "Die letzten 7 Tage liegen mit +1,5 über deiner 30-Tage-Wertung von +0,5. Lesen und Ernährung bleiben in allen drei Zeiträumen unter Soll.")
        XCTAssertEqual(Balance.trend("laufen", recent: w[0], base: w[2]), .steigt)
        XCTAssertEqual(Balance.trend("gym", recent: w[0], base: w[2]), .haelt)
        XCTAssertEqual(Balance.trend("food", recent: w[0], base: w[2]), .faellt)
        XCTAssertEqual(Balance.trend(recent: w[0], base: w[2]), .steigt)
        XCTAssertEqual(Balance.format(-1.66), "\u{2212}1,7")
        XCTAssertEqual(Balance.format(0.04), "0,0")
        XCTAssertEqual(Balance.format(1.5238), "+1,5")
        XCTAssertEqual(Balance.count(90.0 / 7), "12,9")
        XCTAssertEqual(Balance.count(6), "6")
        XCTAssertEqual(Balance.percent(0.7778), "78\u{202F}%")
        XCTAssertEqual(Balance.spoken(w[2].entry("reading")!), "Lesen: 10 von 12,9, 78 Prozent des Solls")

        let nothing = Balance.window(days: 7, today: today, habits: HabitConfig.defaults, done: [:])
        XCTAssertEqual(nothing.score, -5, accuracy: 0.0001)
        XCTAssertEqual(Balance.summary(nothing), "Alle Gewohnheiten liegen unter Soll, am meisten fehlt Gym.")
    }
}
