import type { HybridObject } from 'react-native-nitro-modules';

export type BlockItemType = 'app' | 'category' | 'webDomain';

export interface BlockItem {
  type: BlockItemType;
  token: string;
}

export interface BlockConfiguration {
  items: BlockItem[];
  isActive: boolean;
}

export type Authorization = 'granted' | 'denied' | 'undetermined';

export interface InstalledApp {
  packageName: string;
  name: string;
  iconBase64?: string;
}

export interface ShieldText {
  title: string;
  subtitle: string;
  primaryButton: string;
  secondaryButton?: string;
  notificationTitle: string;
  notificationBody: string;
}

export interface AppBlocker extends HybridObject<{ ios: 'swift'; android: 'kotlin' }> {
  getAuthorization(): Authorization;
  requestAuthorization(): Promise<Authorization>;
  presentPicker(): Promise<BlockItem[] | undefined>;
  getInstalledApps(): Promise<InstalledApp[]>;
  setConfiguration(configuration: BlockConfiguration): Promise<void>;
  getConfiguration(): BlockConfiguration | undefined;
  clear(): Promise<void>;
  grantUsageBudget(minutes: number): Promise<void>;
  relock(): Promise<void>;
  getRemainingUsageSeconds(): number;
  consumePendingUnlock(): boolean;
  setShieldText(text: ShieldText): void;
  setPendingUnlockListener(listener: (() => void) | undefined): void;
}
