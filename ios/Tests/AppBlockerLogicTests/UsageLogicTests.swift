import XCTest
@testable import AppBlockerLogic

final class UsageLogicTests: XCTestCase {
  private var calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Ho_Chi_Minh")!
    return calendar
  }()

  private func date(_ hour: Int, _ minute: Int, day: Int = 8) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
  }

  func testGrantExpiresAtNextLocalMidnight() {
    let grant = UsageLogic.newGrant(id: "g", minutes: 10, now: date(23, 50), calendar: calendar)
    XCTAssertEqual(grant.expiresAt, date(0, 0, day: 9))
    XCTAssertEqual(grant.remainingSeconds(now: date(23, 59)), 600)
    XCTAssertEqual(grant.remainingSeconds(now: date(0, 0, day: 9)), 0)
  }

  func testLateGrantStillGetsFifteenMinuteWindow() {
    let now = date(23, 50)
    let window = UsageLogic.monitoringWindow(now: now, expiresAt: date(0, 0, day: 9))
    XCTAssertEqual(window.end.timeIntervalSince(window.start), 15 * 60)
  }

  func testDaytimeWindowEndsAtMidnight() {
    let window = UsageLogic.monitoringWindow(now: date(9, 0), expiresAt: date(0, 0, day: 9))
    XCTAssertEqual(window.end, date(0, 0, day: 9))
  }

  func testThresholdsStepThirtySecondsAndEndAtBudget() {
    let grant = UsageLogic.newGrant(id: "g", minutes: 2, now: date(9, 0), calendar: calendar)
    XCTAssertEqual(UsageLogic.thresholds(for: grant), [30, 60, 90, 120])
  }

  func testThresholdsCoarsenToStayUnderCap() {
    let grant = UsageLogic.newGrant(id: "g", minutes: 60, now: date(9, 0), calendar: calendar)
    let marks = UsageLogic.thresholds(for: grant)
    XCTAssertLessThanOrEqual(marks.count, UsageLogic.maxSteps)
    XCTAssertEqual(marks.last, 3600)
  }

  func testRearmedThresholdsContinueFromConsumed() {
    var grant = UsageLogic.newGrant(id: "g", minutes: 2, now: date(9, 0), calendar: calendar)
    grant.consumedSeconds = 60
    grant.armedConsumedSeconds = 60
    XCTAssertEqual(UsageLogic.thresholds(for: grant), [90, 120])
  }

  func testEventNameRoundTripsWithUUID() {
    let id = "8F1B6A1E-7C0D-4F39-9D0A-2C5B1E3F4A6B"
    let parsed = UsageLogic.parseEvent(UsageLogic.eventName(grantId: id, consumedSeconds: 90))
    XCTAssertEqual(parsed?.grantId, id)
    XCTAssertEqual(parsed?.consumedSeconds, 90)
  }

  func testThresholdRecordsConsumption() {
    let grant = UsageLogic.newGrant(id: "g", minutes: 2, now: date(9, 0), calendar: calendar)
    let outcome = UsageLogic.evaluateThreshold(
      grant: grant,
      eventName: UsageLogic.eventName(grantId: "g", consumedSeconds: 60),
      now: date(9, 2)
    )
    guard case .record(let updated) = outcome else { return XCTFail("expected record, got \(outcome)") }
    XCTAssertEqual(updated.consumedSeconds, 60)
  }

  func testFinalThresholdRelocks() {
    let grant = UsageLogic.newGrant(id: "g", minutes: 2, now: date(9, 0), calendar: calendar)
    let outcome = UsageLogic.evaluateThreshold(
      grant: grant,
      eventName: UsageLogic.eventName(grantId: "g", consumedSeconds: 120),
      now: date(9, 5)
    )
    XCTAssertEqual(outcome, .relock)
  }

  func testPrematureFinalThresholdRearmsInsteadOfBeingDropped() {
    let grant = UsageLogic.newGrant(id: "g", minutes: 10, now: date(9, 0), calendar: calendar)
    let outcome = UsageLogic.evaluateThreshold(
      grant: grant,
      eventName: UsageLogic.eventName(grantId: "g", consumedSeconds: 600),
      now: date(9, 0).addingTimeInterval(5)
    )
    guard case .rearm(let rearmed) = outcome else { return XCTFail("expected rearm, got \(outcome)") }
    XCTAssertEqual(rearmed.rearmCount, 1)
    XCTAssertEqual(rearmed.consumedSeconds, 0)
  }

  func testRepeatedPrematureFiresStopRearmingAndCount() {
    var grant = UsageLogic.newGrant(id: "g", minutes: 10, now: date(9, 0), calendar: calendar)
    grant.rearmCount = UsageLogic.maxRearms
    let outcome = UsageLogic.evaluateThreshold(
      grant: grant,
      eventName: UsageLogic.eventName(grantId: "g", consumedSeconds: 600),
      now: date(9, 0).addingTimeInterval(5)
    )
    XCTAssertEqual(outcome, .relock)
  }

  func testEventFromReplacedGrantIsIgnored() {
    let grant = UsageLogic.newGrant(id: "new", minutes: 2, now: date(9, 0), calendar: calendar)
    let outcome = UsageLogic.evaluateThreshold(
      grant: grant,
      eventName: UsageLogic.eventName(grantId: "old", consumedSeconds: 120),
      now: date(9, 5)
    )
    XCTAssertEqual(outcome, .ignore)
  }

  func testIntervalEndOnlyRelocksTheMatchingExpiredGrant() {
    let grant = UsageLogic.newGrant(id: "g", minutes: 10, now: date(9, 0), calendar: calendar)
    XCTAssertFalse(UsageLogic.shouldRelockAtIntervalEnd(grant: grant, activityName: grant.activityName, now: date(9, 1)))
    XCTAssertFalse(UsageLogic.shouldRelockAtIntervalEnd(grant: grant, activityName: UsageLogic.activityPrefix + "old", now: date(0, 0, day: 9)))
    XCTAssertTrue(UsageLogic.shouldRelockAtIntervalEnd(grant: grant, activityName: grant.activityName, now: date(0, 0, day: 9)))
  }
}
