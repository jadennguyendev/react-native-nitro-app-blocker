# react-native-nitro-app-blocker

App blocking for Expo apps, built on [Nitro Modules](https://nitro.margelo.com).

- **iOS**: Screen Time (FamilyControls, ManagedSettings, DeviceActivity) with three app extensions.
- **Android**: a foreground service that watches UsageStats and covers blocked apps with an overlay.

A **Usage Budget** lifts the block until the user has spent a number of minutes *inside* blocked apps.
Time outside blocked apps does not count. Unspent budget ends at local midnight.

## Install

```sh
npm install github:jadennguyendev/react-native-nitro-app-blocker#<commit> react-native-nitro-modules
```

Requires Expo SDK 55+, React Native 0.80+ (New Architecture) and a development build.

## Configure

```json
{
  "expo": {
    "plugins": [
      [
        "react-native-nitro-app-blocker",
        {
          "ios": {
            "appGroup": "group.com.yourapp.blocker",
            "shield": {
              "icon": "./assets/shield-icon.png",
              "title": "Hold on!",
              "subtitle": "{appName} is blocked.",
              "primaryButtonLabel": "Open App",
              "secondaryButtonLabel": "Not now",
              "primaryButtonColor": "#FB6107",
              "primaryButtonLabelColor": "#FFFFFF",
              "titleColor": "#111111",
              "subtitleColor": "#737373",
              "backgroundColor": "#FFFFFF",
              "backgroundBlurStyle": "systemThickMaterialLight",
              "tempUnlockTitle": "Almost there!",
              "tempUnlockSubtitle": "The shield is lifting. Try again in a moment.",
              "tempUnlockButtonLabel": "OK"
            },
            "notification": { "title": "App blocked", "body": "Tap to return to the app.", "link": "/unlock" }
          },
          "android": {
            "overlay": { "icon": "./assets/overlay-icon.png", "backgroundColor": "#FFFFFF", "titleColor": "#111111", "textColor": "#737373" },
            "notificationIcon": "./assets/notification-icon.png",
            "serviceNotification": { "title": "App blocker", "text": "Watching for blocked apps" }
          }
        }
      ]
    ]
  }
}
```

`ios.appGroup` is required. The plugin adds the Family Controls and App Group entitlements, writes the
extension sources into `targets/` (registered through `@bacons/apple-targets`) and records the App Group
under `AppBlockerAppGroup` in every Info.plist. Plugin strings are build-time defaults; call
`setShieldText` at runtime for localized copy.

### Apple Developer setup

See [docs/APPLE_DEVELOPER_SETUP.md](docs/APPLE_DEVELOPER_SETUP.md). In short: four App IDs (the app plus
`.DeviceActivityMonitor`, `.ShieldAction`, `.ShieldConfiguration`), each with Family Controls and the
same App Group, and a Family Controls distribution request per bundle id.

## Use

```ts
import { appBlocker } from 'react-native-nitro-app-blocker';

await appBlocker.requestAuthorization(); // 'granted' | 'denied' | 'undetermined'

const items = await appBlocker.presentPicker(); // iOS; undefined when cancelled
if (items) await appBlocker.setConfiguration({ items, isActive: true });

await appBlocker.grantUsageBudget(10); // rejects if enforcement cannot be armed
appBlocker.getRemainingUsageSeconds();
await appBlocker.relock();

appBlocker.setShieldText({
  title: 'Hold on!',
  subtitle: '{appName} is blocked.',
  primaryButton: 'Open App',
  secondaryButton: 'Not now',
  notificationTitle: 'App blocked',
  notificationBody: 'Tap to return to the app.',
});

const sub = appBlocker.addPendingUnlockListener(() => {
  // iOS: the shield's primary button was tapped. Android: a blocked app was intercepted.
});
appBlocker.consumePendingUnlock(); // true once, for launches that missed the event
```

On Android, `getInstalledApps()` lists launcher apps; pass `{ type: 'app', token: packageName }` items to
`setConfiguration`. `requestAuthorization()` opens the settings screen for the first missing permission
(Usage Access, then Display over other apps).

## How enforcement works

**iOS.** All state lives in the App Group and is owned by one `AppBlockerStore`, compiled into the app and
every extension. A grant arms a `DeviceActivity` schedule with usage thresholds every 30 s (coarser for
long budgets); the monitor extension records consumption and re-applies the shield at the final threshold.
A threshold that fires sooner than wall-clock time allows is treated as spurious and the schedule is re-armed
from the consumed amount. A repeating daily activity ends yesterday's grant at midnight even if the app never
runs. Screen Time shields at most 50 individual apps, so `setConfiguration` rejects more than that.

**Android.** The service replays UsageStats resume/pause events, so it knows the foreground app however long
the user stays in it, and treats a screen-off device as having no foreground app. It runs only while a
configuration is active and the permissions are granted.

## Develop

```sh
npm install
npm run specs   # regenerate nitrogen/ after editing src/specs
npm test        # plugin tests + Swift logic tests
```
