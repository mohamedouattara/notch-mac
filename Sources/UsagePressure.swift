import Foundation

struct UsagePressure {
    static let switchThreshold = 0.95
    var fraction: Double
    var reached: Bool
    var resetsAt: Date?

    var nearLimit: Bool { reached || fraction >= Self.switchThreshold }

    static func live(windows: [ModelUsage.Limit], now: Date) -> Self {
        let live = windows.filter { $0.resetsAt.map { $0 > now } ?? true }
        return Self(fraction: live.compactMap(\.fraction).max() ?? 0, reached: live.contains(where: \.reached),
                    resetsAt: live.filter { $0.reached || ($0.fraction ?? 0) >= switchThreshold }.compactMap(\.resetsAt).max())
    }

    static func available(_ pressure: Self, blockedUntil: Date?, now: Date, needsHeadroom: Bool) -> Bool {
        if let blockedUntil, blockedUntil > now { return false }
        return needsHeadroom ? !pressure.nearLimit : !pressure.reached
    }

    func nextRetry(previous: Date?, now: Date) -> Date {
        if let resetsAt { return resetsAt }
        if let previous, previous > now { return previous }
        return now.addingTimeInterval(30 * 60)
    }
}
