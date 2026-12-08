import DeviceActivity
import Foundation

// The class name must match NSExtensionPrincipalClass written by @bacons/apple-targets.
class DeviceActivityMonitorExtension: DeviceActivityMonitor {
  override func intervalDidStart(for activity: DeviceActivityName) {
    super.intervalDidStart(for: activity)
    if activity.rawValue == UsageLogic.dailyResetActivity {
      AppBlockerStore()?.reconcile()
    }
  }

  override func intervalDidEnd(for activity: DeviceActivityName) {
    super.intervalDidEnd(for: activity)
    AppBlockerStore()?.handleIntervalEnd(activityName: activity.rawValue)
  }

  override func eventDidReachThreshold(_ event: DeviceActivityEvent.Name, activity: DeviceActivityName) {
    super.eventDidReachThreshold(event, activity: activity)
    AppBlockerStore()?.handleThreshold(eventName: event.rawValue)
  }
}
