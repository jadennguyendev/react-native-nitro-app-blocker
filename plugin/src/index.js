const fs = require("fs");
const path = require("path");

const { APP_GROUP_INFO_KEY, requireFromApp, syncTargets } = require("./targets");

// ─── iOS ──────────────────────────────────────────────────────────────────────

function withUserDefaultsReason(privacyManifests = {}) {
  const TYPE = "NSPrivacyAccessedAPICategoryUserDefaults";
  const REASON = "1C8F.1";
  const types = (privacyManifests.NSPrivacyAccessedAPITypes ?? []).map((t) => ({
    ...t,
    NSPrivacyAccessedAPITypeReasons: [...(t.NSPrivacyAccessedAPITypeReasons ?? [])],
  }));
  const existing = types.find((t) => t.NSPrivacyAccessedAPIType === TYPE);
  if (!existing) types.push({ NSPrivacyAccessedAPIType: TYPE, NSPrivacyAccessedAPITypeReasons: [REASON] });
  else if (!existing.NSPrivacyAccessedAPITypeReasons.includes(REASON)) existing.NSPrivacyAccessedAPITypeReasons.push(REASON);
  return { ...privacyManifests, NSPrivacyAccessedAPITypes: types };
}

function withAppBlockerIOS(config, ios) {
  if (!ios.appGroup) throw new Error("[react-native-nitro-app-blocker] ios.appGroup is required");

  const entitlements = config.ios?.entitlements ?? {};
  const otherGroups = (entitlements["com.apple.security.application-groups"] ?? []).filter((g) => g !== ios.appGroup);
  config = {
    ...config,
    ios: {
      ...config.ios,
      entitlements: {
        ...entitlements,
        "com.apple.developer.family-controls": true,
        "com.apple.security.application-groups": [ios.appGroup, ...otherGroups],
      },
      infoPlist: { ...config.ios?.infoPlist, [APP_GROUP_INFO_KEY]: ios.appGroup },
      privacyManifests: withUserDefaultsReason(config.ios?.privacyManifests),
    },
  };

  const projectRoot = config._internal?.projectRoot;
  if (projectRoot) syncTargets(projectRoot, ios);

  return requireFromApp("@bacons/apple-targets/app.plugin")(config, {});
}

// ─── Android ──────────────────────────────────────────────────────────────────

function androidStrings(config, android) {
  const overlay = android.overlay ?? {};
  const scheme = Array.isArray(config.scheme) ? config.scheme[0] : config.scheme;
  const entries = {
    expo_app_blocker_scheme: scheme ?? config.android?.package?.replace(/\./g, "-"),
    expo_app_blocker_overlay_background: overlay.backgroundColor ?? "#FFFFFF",
    expo_app_blocker_overlay_title_color: overlay.titleColor ?? "#111111",
    expo_app_blocker_overlay_text_color: overlay.textColor ?? "#737373",
    expo_app_blocker_service_title: android.serviceNotification?.title ?? "App blocker",
    expo_app_blocker_service_text: android.serviceNotification?.text ?? "Watching for blocked apps",
  };
  return Object.entries(entries)
    .filter(([, value]) => value != null)
    .map(([name, value]) => ({ $: { name, translatable: "false" }, _: String(value) }));
}

function withAppBlockerAndroid(config, android) {
  const { AndroidConfig, withDangerousMod, withStringsXml } = requireFromApp("expo/config-plugins");
  config = withStringsXml(config, (config) => {
    config.modResults = AndroidConfig.Strings.setStringItem(androidStrings(config, android), config.modResults);
    return config;
  });

  const drawables = {
    expo_app_blocker_overlay_icon: android.overlay?.icon,
    expo_app_blocker_notification_icon: android.notificationIcon,
  };
  return withDangerousMod(config, [
    "android",
    (config) => {
      const drawableDir = path.join(config.modRequest.platformProjectRoot, "app", "src", "main", "res", "drawable");
      for (const [name, source] of Object.entries(drawables)) {
        if (!source) continue;
        const from = path.resolve(config.modRequest.projectRoot, source);
        if (!fs.existsSync(from)) throw new Error(`[react-native-nitro-app-blocker] Android icon not found: ${from}`);
        fs.mkdirSync(drawableDir, { recursive: true });
        fs.copyFileSync(from, path.join(drawableDir, `${name}.png`));
      }
      return config;
    },
  ]);
}

// ─── Entry ────────────────────────────────────────────────────────────────────

function withAppBlocker(config, options = {}) {
  if (options.ios) config = withAppBlockerIOS(config, options.ios);
  if (options.android) config = withAppBlockerAndroid(config, options.android);
  return config;
}

module.exports = requireFromApp("expo/config-plugins").createRunOncePlugin(
  withAppBlocker,
  "react-native-nitro-app-blocker",
  require("../../package.json").version
);
