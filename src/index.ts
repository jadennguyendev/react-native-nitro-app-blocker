import { NitroModules } from 'react-native-nitro-modules';

import type { AppBlocker } from './specs/app-blocker.nitro';

export type {
  Authorization,
  BlockConfiguration,
  BlockItem,
  BlockItemType,
  InstalledApp,
  ShieldText,
} from './specs/app-blocker.nitro';

const native = NitroModules.createHybridObject<AppBlocker>('AppBlocker');
const pendingUnlockListeners = new Set<() => void>();

export const appBlocker = {
  getAuthorization: () => native.getAuthorization(),
  requestAuthorization: () => native.requestAuthorization(),
  /** iOS: opens the Screen Time picker seeded with the current selection. Resolves `undefined` on cancel. */
  presentPicker: () => native.presentPicker(),
  /** Android: launcher apps to choose from. Rejects on iOS. */
  getInstalledApps: () => native.getInstalledApps(),
  setConfiguration: native.setConfiguration.bind(native),
  getConfiguration: () => native.getConfiguration(),
  clear: () => native.clear(),
  /** Lifts shields until `minutes` of blocked-app foreground use is spent, or local midnight. */
  grantUsageBudget: (minutes: number) => native.grantUsageBudget(minutes),
  relock: () => native.relock(),
  getRemainingUsageSeconds: () => native.getRemainingUsageSeconds(),
  /** True once after the user tapped the shield's primary button. */
  consumePendingUnlock: () => native.consumePendingUnlock(),
  setShieldText: native.setShieldText.bind(native),
  addPendingUnlockListener(listener: () => void): { remove: () => void } {
    pendingUnlockListeners.add(listener);
    if (pendingUnlockListeners.size === 1) {
      native.setPendingUnlockListener(() => pendingUnlockListeners.forEach((l) => l()));
    }
    return {
      remove: () => {
        pendingUnlockListeners.delete(listener);
        if (pendingUnlockListeners.size === 0) native.setPendingUnlockListener(undefined);
      },
    };
  },
};
