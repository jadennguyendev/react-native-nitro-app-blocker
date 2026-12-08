import FamilyControls
import Foundation
import NitroModules
import UIKit

final class HybridAppBlocker: HybridAppBlockerSpec {
  private static let maxShieldedApps = 50

  private let queue = DispatchQueue(label: "expo.appblocker.state")
  private let store: AppBlockerStore?
  private let picker = FamilyActivityPickerPresenter()
  private var pendingUnlockListener: (() -> Void)?
  private var darwinObserver: DarwinObserver?
  private var foregroundObserver: NSObjectProtocol?

  override init() {
    store = AppBlockerStore()
    super.init()
    darwinObserver = DarwinObserver(name: AppBlockerStore.pendingUnlockNotification) { [weak self] in
      self?.notifyPendingUnlock()
    }
    foregroundObserver = NotificationCenter.default.addObserver(
      forName: UIApplication.willEnterForegroundNotification,
      object: nil,
      queue: nil
    ) { [weak self] _ in
      self?.queue.async { self?.store?.reconcile() }
    }
    queue.async { [weak self] in self?.store?.reconcile() }
  }

  deinit {
    if let foregroundObserver { NotificationCenter.default.removeObserver(foregroundObserver) }
  }

  // MARK: Authorization

  func getAuthorization() throws -> Authorization {
    Self.authorization(AuthorizationCenter.shared.authorizationStatus)
  }

  func requestAuthorization() throws -> Promise<Authorization> {
    Promise.async {
      try? await AuthorizationCenter.shared.requestAuthorization(for: .individual)
      return Self.authorization(AuthorizationCenter.shared.authorizationStatus)
    }
  }

  private static func authorization(_ status: AuthorizationStatus) -> Authorization {
    switch status {
    case .approved: return .granted
    case .notDetermined: return .undetermined
    default: return .denied
    }
  }

  // MARK: Selection

  func presentPicker() throws -> Promise<[BlockItem]?> {
    guard AuthorizationCenter.shared.authorizationStatus == .approved else {
      return Promise.rejected(withError: AppBlockerError.notAuthorized)
    }
    let current = try sync { $0.configuration?.items ?? [] }
    let promise = Promise<[BlockItem]?>()
    DispatchQueue.main.async { [picker] in
      picker.present(initial: current) { result in
        switch result {
        case .success(let records): promise.resolve(withResult: records?.map(Self.item))
        case .failure(let error): promise.reject(withError: error)
        }
      }
    }
    return promise
  }

  func getInstalledApps() throws -> Promise<[InstalledApp]> {
    Promise.rejected(withError: AppBlockerError.unsupported)
  }

  func setConfiguration(configuration: BlockConfiguration) throws -> Promise<Void> {
    let record = BlockConfigurationRecord(
      items: configuration.items.map(Self.record),
      isActive: configuration.isActive
    )
    let apps = record.items.filter { $0.type == .app }.count
    guard apps <= Self.maxShieldedApps else {
      return Promise.rejected(withError: AppBlockerError.tooManyApps(apps))
    }
    return run { $0.setConfiguration(record) }
  }

  func getConfiguration() throws -> BlockConfiguration? {
    try sync { store in
      store.configuration.map { BlockConfiguration(items: $0.items.map(Self.item), isActive: $0.isActive) }
    }
  }

  func clear() throws -> Promise<Void> {
    run { $0.setConfiguration(nil) }
  }

  // MARK: Usage Budget

  func grantUsageBudget(minutes: Double) throws -> Promise<Void> {
    run { store in
      guard store.configuration?.isActive == true else { throw AppBlockerError.noConfiguration }
      try store.startGrant(minutes: max(1, Int(minutes.rounded())))
    }
  }

  func relock() throws -> Promise<Void> {
    run { $0.relock() }
  }

  func getRemainingUsageSeconds() throws -> Double {
    Double(try sync { $0.remainingSeconds() })
  }

  // MARK: Shield

  func consumePendingUnlock() throws -> Bool {
    try sync { store in
      let pending = store.pendingUnlock
      if pending { store.pendingUnlock = false }
      return pending
    }
  }

  func setShieldText(text: ShieldText) throws {
    let record = ShieldTextRecord(
      title: text.title,
      subtitle: text.subtitle,
      primaryButton: text.primaryButton,
      secondaryButton: text.secondaryButton,
      notificationTitle: text.notificationTitle,
      notificationBody: text.notificationBody
    )
    _ = try sync { $0.shieldText = record }
  }

  func setPendingUnlockListener(listener: (() -> Void)?) throws {
    queue.sync { pendingUnlockListener = listener }
  }

  private func notifyPendingUnlock() {
    queue.async { [weak self] in self?.pendingUnlockListener?() }
  }

  // MARK: Plumbing

  private func sync<T>(_ body: (AppBlockerStore) throws -> T) throws -> T {
    guard let store else { throw AppBlockerError.appGroupMissing }
    return try queue.sync { try body(store) }
  }

  private func run(_ body: @escaping (AppBlockerStore) throws -> Void) -> Promise<Void> {
    let promise = Promise<Void>()
    queue.async { [store] in
      guard let store else { return promise.reject(withError: AppBlockerError.appGroupMissing) }
      do {
        try body(store)
        promise.resolve(withResult: ())
      } catch {
        promise.reject(withError: error)
      }
    }
    return promise
  }

  private static func item(_ record: BlockedItemRecord) -> BlockItem {
    let type: BlockItemType
    switch record.type {
    case .app: type = .app
    case .category: type = .category
    case .webDomain: type = .webdomain
    }
    return BlockItem(type: type, token: record.token)
  }

  private static func record(_ item: BlockItem) -> BlockedItemRecord {
    let type: BlockedItemRecord.Kind
    switch item.type {
    case .app: type = .app
    case .category: type = .category
    default: type = .webDomain
    }
    return BlockedItemRecord(type: type, token: item.token)
  }
}

/// Owns a Darwin notification observation for its lifetime; the C callback only ever sees this box.
private final class DarwinObserver {
  private let name: CFNotificationName
  private let handler: () -> Void

  init(name: String, handler: @escaping () -> Void) {
    self.name = CFNotificationName(name as CFString)
    self.handler = handler
    CFNotificationCenterAddObserver(
      CFNotificationCenterGetDarwinNotifyCenter(),
      Unmanaged.passUnretained(self).toOpaque(),
      { _, observer, _, _, _ in
        guard let observer else { return }
        Unmanaged<DarwinObserver>.fromOpaque(observer).takeUnretainedValue().handler()
      },
      self.name.rawValue,
      nil,
      .deliverImmediately
    )
  }

  deinit {
    CFNotificationCenterRemoveObserver(
      CFNotificationCenterGetDarwinNotifyCenter(),
      Unmanaged.passUnretained(self).toOpaque(),
      name,
      nil
    )
  }
}
