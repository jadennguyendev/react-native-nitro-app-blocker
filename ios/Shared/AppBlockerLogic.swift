import Foundation

struct BlockedItemRecord: Codable, Equatable {
  enum Kind: String, Codable {
    case app
    case category
    case webDomain
  }

  let type: Kind
  let token: String
}

struct BlockConfigurationRecord: Codable, Equatable {
  let items: [BlockedItemRecord]
  let isActive: Bool
}

struct ShieldTextRecord: Codable, Equatable {
  let title: String
  let subtitle: String
  let primaryButton: String
  let secondaryButton: String?
  let notificationTitle: String
  let notificationBody: String
}

struct UsageGrant: Codable, Equatable {
  let id: String
  let budgetSeconds: Int
  var consumedSeconds: Int
  let grantedAt: Date
  let expiresAt: Date
  var armedAt: Date
  var armedConsumedSeconds: Int
  var rearmCount: Int

  var activityName: String { UsageLogic.activityPrefix + id }

  func remainingSeconds(now: Date) -> Int {
    guard now < expiresAt else { return 0 }
    return max(0, budgetSeconds - consumedSeconds)
  }
}

enum ThresholdOutcome: Equatable {
  case ignore
  case record(UsageGrant)
  case rearm(UsageGrant)
  case relock
}

enum UsageLogic {
  static let activityPrefix = "appBlocker.usage."
  static let dailyResetActivity = "appBlocker.dailyReset"
  static let minimumInterval: TimeInterval = 15 * 60
  static let stepSeconds = 30
  static let maxSteps = 60
  static let prematureToleranceSeconds = 30.0
  static let maxRearms = 3

  static func newGrant(id: String, minutes: Int, now: Date, calendar: Calendar) -> UsageGrant {
    UsageGrant(
      id: id,
      budgetSeconds: max(1, minutes) * 60,
      consumedSeconds: 0,
      grantedAt: now,
      expiresAt: nextMidnight(after: now, calendar: calendar),
      armedAt: now,
      armedConsumedSeconds: 0,
      rearmCount: 0
    )
  }

  static func nextMidnight(after date: Date, calendar: Calendar) -> Date {
    calendar.nextDate(
      after: date,
      matching: DateComponents(hour: 0, minute: 0, second: 0),
      matchingPolicy: .nextTime
    ) ?? date.addingTimeInterval(24 * 60 * 60)
  }

  /// DeviceActivity rejects intervals shorter than 15 minutes, so a grant made late in the day
  /// keeps monitoring a little past midnight. The daily reset activity and `expiresAt` still end
  /// the grant at midnight; the longer window only keeps the usage thresholds armed.
  static func monitoringWindow(now: Date, expiresAt: Date) -> (start: Date, end: Date) {
    (now, max(expiresAt, now.addingTimeInterval(minimumInterval)))
  }

  /// Absolute consumed-second marks for a grant armed with `armedConsumedSeconds` already spent.
  /// The final mark is always the full budget.
  static func thresholds(for grant: UsageGrant) -> [Int] {
    let remaining = max(1, grant.budgetSeconds - grant.armedConsumedSeconds)
    let step = max(stepSeconds, Int((Double(remaining) / Double(maxSteps)).rounded(.up)))
    var marks = Array(stride(from: step, to: remaining, by: step))
    marks.append(remaining)
    return marks.map { grant.armedConsumedSeconds + $0 }
  }

  static func eventName(grantId: String, consumedSeconds: Int) -> String {
    "\(activityPrefix)\(grantId).\(consumedSeconds)"
  }

  static func parseEvent(_ name: String) -> (grantId: String, consumedSeconds: Int)? {
    guard name.hasPrefix(activityPrefix) else { return nil }
    let body = name.dropFirst(activityPrefix.count)
    guard let dot = body.lastIndex(of: "."), let seconds = Int(body[body.index(after: dot)...]) else {
      return nil
    }
    return (String(body[..<dot]), seconds)
  }

  static func grantId(fromActivity name: String) -> String? {
    guard name.hasPrefix(activityPrefix) else { return nil }
    return String(name.dropFirst(activityPrefix.count))
  }

  static func evaluateThreshold(
    grant: UsageGrant?,
    eventName: String,
    now: Date
  ) -> ThresholdOutcome {
    guard let grant, let event = parseEvent(eventName), event.grantId == grant.id else {
      return .ignore
    }
    if now >= grant.expiresAt { return .relock }

    let claimedSinceArm = Double(event.consumedSeconds - grant.armedConsumedSeconds)
    let elapsedSinceArm = now.timeIntervalSince(grant.armedAt)
    if claimedSinceArm > elapsedSinceArm + prematureToleranceSeconds, grant.rearmCount < maxRearms {
      var rearmed = grant
      rearmed.armedAt = now
      rearmed.armedConsumedSeconds = grant.consumedSeconds
      rearmed.rearmCount += 1
      return .rearm(rearmed)
    }

    var updated = grant
    updated.consumedSeconds = max(grant.consumedSeconds, event.consumedSeconds)
    return updated.consumedSeconds >= grant.budgetSeconds ? .relock : .record(updated)
  }

  static func shouldRelockAtIntervalEnd(grant: UsageGrant?, activityName: String, now: Date) -> Bool {
    guard let grant, grantId(fromActivity: activityName) == grant.id else { return false }
    return now >= grant.expiresAt.addingTimeInterval(-60)
  }
}
