import ManagedSettings
import ManagedSettingsUI
import UserNotifications

class ShieldActionExtension: ShieldActionDelegate {
  // Replaced by the config plugin at prebuild.
  private let defaultNotificationTitle = "NOTIFICATION_TITLE_PLACEHOLDER"
  private let defaultNotificationBody = "NOTIFICATION_BODY_PLACEHOLDER"
  private let notificationLink = "NOTIFICATION_LINK_PLACEHOLDER"
  private let notificationIdentifier = "expo.appblocker.pendingUnlock.local"

  override func handle(action: ShieldAction, for application: ApplicationToken, completionHandler: @escaping (ShieldActionResponse) -> Void) {
    handle(action, completionHandler)
  }

  override func handle(action: ShieldAction, for webDomain: WebDomainToken, completionHandler: @escaping (ShieldActionResponse) -> Void) {
    handle(action, completionHandler)
  }

  override func handle(action: ShieldAction, for category: ActivityCategoryToken, completionHandler: @escaping (ShieldActionResponse) -> Void) {
    handle(action, completionHandler)
  }

  private func handle(_ action: ShieldAction, _ completionHandler: @escaping (ShieldActionResponse) -> Void) {
    guard action == .primaryButtonPressed else { return completionHandler(.close) }

    let store = AppBlockerStore()
    store?.pendingUnlock = true
    CFNotificationCenterPostNotification(
      CFNotificationCenterGetDarwinNotifyCenter(),
      CFNotificationName(AppBlockerStore.pendingUnlockNotification as CFString),
      nil,
      nil,
      true
    )

    let content = UNMutableNotificationContent()
    content.title = store?.shieldText?.notificationTitle ?? defaultNotificationTitle
    content.body = store?.shieldText?.notificationBody ?? defaultNotificationBody
    content.sound = .default
    content.userInfo = ["link": notificationLink]

    let center = UNUserNotificationCenter.current()
    center.removePendingNotificationRequests(withIdentifiers: [notificationIdentifier])
    center.add(UNNotificationRequest(identifier: notificationIdentifier, content: content, trigger: nil)) { error in
      completionHandler(error == nil ? .none : .defer)
    }
  }
}
