import DeviceActivity
import Foundation
import ManagedSettings

/// The one owner of blocker state, shared by the app module and every extension.
/// All state lives in the App Group so each process reads the same truth.
/// Not thread-safe: the app module calls it from one serial queue, extensions from their callbacks.
final class AppBlockerStore {
  static let appGroupInfoKey = "AppBlockerAppGroup"
  static let pendingUnlockNotification = "expo.appblocker.pendingUnlock"

  private enum Key {
    static let configuration = "appBlocker.v2.configuration"
    static let grant = "appBlocker.v2.grant"
    static let pendingUnlock = "appBlocker.v2.pendingUnlock"
    static let shieldText = "appBlocker.v2.shieldText"
  }

  let defaults: UserDefaults
  private let settings = ManagedSettingsStore()
  private let activityCenter = DeviceActivityCenter()
  private let calendar: Calendar

  init?(calendar: Calendar = .current) {
    guard let group = Bundle.main.object(forInfoDictionaryKey: Self.appGroupInfoKey) as? String,
          let defaults = UserDefaults(suiteName: group)
    else { return nil }
    self.defaults = defaults
    self.calendar = calendar
  }

  // MARK: Persisted state

  var configuration: BlockConfigurationRecord? {
    get { read(Key.configuration) }
    set { write(newValue, Key.configuration) }
  }

  var grant: UsageGrant? {
    get { read(Key.grant) }
    set { write(newValue, Key.grant) }
  }

  var shieldText: ShieldTextRecord? {
    get { read(Key.shieldText) }
    set { write(newValue, Key.shieldText) }
  }

  var pendingUnlock: Bool {
    get { defaults.bool(forKey: Key.pendingUnlock) }
    set { defaults.set(newValue, forKey: Key.pendingUnlock) }
  }

  func remainingSeconds(now: Date = Date()) -> Int {
    grant?.remainingSeconds(now: now) ?? 0
  }

  // MARK: Commands

  func setConfiguration(_ configuration: BlockConfigurationRecord?) {
    self.configuration = configuration
    if configuration?.isActive != true { endGrant() }
    syncDailyReset()
    applyShields()
  }

  func startGrant(minutes: Int, now: Date = Date()) throws {
    endGrant()
    let grant = UsageLogic.newGrant(id: UUID().uuidString, minutes: minutes, now: now, calendar: calendar)
    do {
      try arm(grant, now: now)
    } catch {
      applyShields()
      throw error
    }
    self.grant = grant
    applyShields()
  }

  func endGrant() {
    if let grant { activityCenter.stopMonitoring([DeviceActivityName(grant.activityName)]) }
    grant = nil
  }

  func relock() {
    endGrant()
    applyShields()
  }

  /// Brings shields in line with stored state; safe to call from any process at any time.
  func reconcile(now: Date = Date()) {
    if let grant, grant.remainingSeconds(now: now) == 0 { endGrant() }
    syncDailyReset()
    applyShields(now: now)
  }

  func handleThreshold(eventName: String, now: Date = Date()) {
    switch UsageLogic.evaluateThreshold(grant: grant, eventName: eventName, now: now) {
    case .ignore:
      return
    case .record(let updated):
      grant = updated
    case .rearm(let rearmed):
      do {
        try arm(rearmed, now: now)
        grant = rearmed
      } catch {
        relock()
      }
    case .relock:
      relock()
    }
  }

  func handleIntervalEnd(activityName: String, now: Date = Date()) {
    if UsageLogic.shouldRelockAtIntervalEnd(grant: grant, activityName: activityName, now: now) {
      relock()
    }
  }

  // MARK: Shields

  func applyShields(now: Date = Date()) {
    guard let configuration, configuration.isActive, remainingSeconds(now: now) == 0 else {
      clearShields()
      return
    }
    let tokens = Self.decode(configuration.items)
    settings.shield.applications = tokens.apps.isEmpty ? nil : tokens.apps
    settings.shield.applicationCategories = tokens.categories.isEmpty ? nil : .specific(tokens.categories)
    settings.shield.webDomains = tokens.webDomains.isEmpty ? nil : tokens.webDomains
  }

  private func clearShields() {
    settings.shield.applications = nil
    settings.shield.applicationCategories = nil
    settings.shield.webDomains = nil
  }

  // MARK: Monitoring

  private func arm(_ grant: UsageGrant, now: Date) throws {
    guard let configuration else { throw AppBlockerError.noConfiguration }
    let tokens = Self.decode(configuration.items)
    guard !tokens.isEmpty else { throw AppBlockerError.noConfiguration }

    var events: [DeviceActivityEvent.Name: DeviceActivityEvent] = [:]
    for mark in UsageLogic.thresholds(for: grant) {
      let seconds = mark - grant.armedConsumedSeconds
      events[DeviceActivityEvent.Name(UsageLogic.eventName(grantId: grant.id, consumedSeconds: mark))] =
        DeviceActivityEvent(
          applications: tokens.apps,
          categories: tokens.categories,
          webDomains: tokens.webDomains,
          threshold: DateComponents(hour: seconds / 3600, minute: (seconds % 3600) / 60, second: seconds % 60)
        )
    }

    let window = UsageLogic.monitoringWindow(now: now, expiresAt: grant.expiresAt)
    let fields: Set<Calendar.Component> = [.year, .month, .day, .hour, .minute, .second]
    let name = DeviceActivityName(grant.activityName)
    activityCenter.stopMonitoring([name])
    try activityCenter.startMonitoring(
      name,
      during: DeviceActivitySchedule(
        intervalStart: calendar.dateComponents(fields, from: window.start),
        intervalEnd: calendar.dateComponents(fields, from: window.end),
        repeats: false
      ),
      events: events
    )
  }

  /// A repeating all-day activity whose `intervalDidStart` at 00:00 ends yesterday's grant even when
  /// the app never runs. Only armed while blocking is active.
  private func syncDailyReset() {
    let name = DeviceActivityName(UsageLogic.dailyResetActivity)
    guard configuration?.isActive == true else {
      activityCenter.stopMonitoring([name])
      return
    }
    guard !activityCenter.activities.contains(name) else { return }
    try? activityCenter.startMonitoring(
      name,
      during: DeviceActivitySchedule(
        intervalStart: DateComponents(hour: 0, minute: 0, second: 0),
        intervalEnd: DateComponents(hour: 23, minute: 59, second: 59),
        repeats: true
      )
    )
  }

  // MARK: Tokens

  struct Tokens {
    var apps = Set<ApplicationToken>()
    var categories = Set<ActivityCategoryToken>()
    var webDomains = Set<WebDomainToken>()
    var isEmpty: Bool { apps.isEmpty && categories.isEmpty && webDomains.isEmpty }
  }

  static func decode(_ items: [BlockedItemRecord]) -> Tokens {
    var tokens = Tokens()
    let decoder = JSONDecoder()
    for item in items {
      guard let data = Data(base64Encoded: item.token) else { continue }
      switch item.type {
      case .app:
        if let token = try? decoder.decode(ApplicationToken.self, from: data) { tokens.apps.insert(token) }
      case .category:
        if let token = try? decoder.decode(ActivityCategoryToken.self, from: data) { tokens.categories.insert(token) }
      case .webDomain:
        if let token = try? decoder.decode(WebDomainToken.self, from: data) { tokens.webDomains.insert(token) }
      }
    }
    return tokens
  }

  static func encode<T: Encodable>(_ token: T) -> String? {
    (try? JSONEncoder().encode(token))?.base64EncodedString()
  }

  // MARK: Storage

  private func read<T: Decodable>(_ key: String) -> T? {
    guard let data = defaults.data(forKey: key) else { return nil }
    return try? JSONDecoder().decode(T.self, from: data)
  }

  private func write<T: Encodable>(_ value: T?, _ key: String) {
    guard let value, let data = try? JSONEncoder().encode(value) else {
      defaults.removeObject(forKey: key)
      return
    }
    defaults.set(data, forKey: key)
  }
}

enum AppBlockerError: LocalizedError {
  case appGroupMissing
  case noConfiguration
  case tooManyApps(Int)
  case notAuthorized
  case pickerBusy
  case noPresenter
  case unsupported

  var errorDescription: String? {
    switch self {
    case .appGroupMissing: return "AppBlockerAppGroup is missing from Info.plist or the App Group is not entitled"
    case .noConfiguration: return "No active block configuration"
    case .tooManyApps(let count): return "Screen Time shields at most 50 apps; \(count) were selected"
    case .notAuthorized: return "Screen Time authorization not granted"
    case .pickerBusy: return "The app picker is already open"
    case .noPresenter: return "No view controller to present the app picker from"
    case .unsupported: return "Not supported on this platform"
    }
  }
}
