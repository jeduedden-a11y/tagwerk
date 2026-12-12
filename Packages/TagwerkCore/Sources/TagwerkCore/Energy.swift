import Foundation

/// The real energy use, measured instead of estimated: what was eaten minus what the weight trend stored or lost.
public struct MeasuredExpenditure: Hashable, Sendable {
    /// kcal per day.
    public var kcal: Double
    /// Days with a food log in the window.
    public var loggedDays: Int
    public var windowDays: Int
    /// Trend weight at the start and end of the window.
    public var trendStart: Double
    public var trendEnd: Double
    /// Mean logged intake.
    public var intake: Double

    /// kg per week from the trend.
    public var weeklyRate: Double { (trendEnd - trendStart) / Double(max(1, windowDays)) * 7 }
}

public enum Energy {
    /// Exponentially smoothed weight per day from the first weighing on (gaps carry the last trend forward).
    public static func trend(_ weights: [(date: String, kg: Double)], alpha: Double = 0.1) -> [String: Double] {
        let sorted = weights.sorted { $0.date < $1.date }
        guard let first = sorted.first, let last = sorted.last, let n = DayKey.distance(from: first.date, to: last.date) else { return [:] }
        let byDate = Dictionary(sorted.map { ($0.date, $0.kg) }, uniquingKeysWith: { _, b in b })
        var out: [String: Double] = [:]
        var t = first.kg
        for i in 0...n {
            let d = DayKey.adding(i, to: first.date)
            if let w = byDate[d] { t += alpha * (w - t) }
            out[d] = t
        }
        return out
    }

    /// Needs 14 logged days and weighings at both ends of the window; logging only part of what was eaten makes the value too low.
    public static func measured(weights: [(date: String, kg: Double)], intake: [String: Double], today: String, window: Int = 21) -> MeasuredExpenditure? {
        let end = DayKey.adding(-1, to: today)
        let start = DayKey.adding(-window, to: today)
        let tr = trend(weights.filter { $0.date <= end })
        guard let tStart = tr[start], let tEnd = tr[end] else { return nil }
        let days = (0..<window).map { DayKey.adding($0, to: start) }
        let logged = days.compactMap { intake[$0] }.filter { $0 > 300 }
        guard logged.count >= 14, let mean = Stats.mean(logged) else { return nil }
        let stored = (tEnd - tStart) * NutritionCalculatorConstants.kcalPerKg / Double(window)
        return MeasuredExpenditure(kcal: mean - stored, loggedDays: logged.count, windowDays: window, trendStart: tStart, trendEnd: tEnd, intake: mean)
    }
}
