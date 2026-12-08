const fs = require("fs");
const path = require("path");

const requireFromApp = (mod) => {
  try {
    return require(mod);
  } catch {
    return require(require.resolve(mod, { paths: [process.cwd()] }));
  }
};

const PACKAGE_ROOT = path.resolve(__dirname, "..", "..");
const APP_GROUP_INFO_KEY = "AppBlockerAppGroup";
const TARGETS = {
  DeviceActivityMonitor: "device-activity-monitor",
  ShieldAction: "shield-action",
  ShieldConfiguration: "shield-config",
};

function hexToRgb(hex) {
  const h = String(hex).replace("#", "");
  if (!/^[0-9a-fA-F]{6}$/.test(h)) throw new Error(`[react-native-nitro-app-blocker] Invalid color "${hex}", expected #RRGGBB`);
  return [0, 2, 4].map((i) => (parseInt(h.slice(i, i + 2), 16) / 255).toFixed(3));
}

function swiftString(value) {
  return String(value)
    .replace(/\\/g, "\\\\")
    .replace(/"/g, '\\"')
    .replace(/\n/g, "\\n")
    .replace(/\r/g, "\\r");
}

const BLUR_STYLES = new Set([
  "systemUltraThinMaterial", "systemThinMaterial", "systemMaterial", "systemThickMaterial", "systemChromeMaterial",
  "systemUltraThinMaterialLight", "systemThinMaterialLight", "systemMaterialLight", "systemThickMaterialLight",
  "systemChromeMaterialLight", "systemUltraThinMaterialDark", "systemThinMaterialDark", "systemMaterialDark",
  "systemThickMaterialDark", "systemChromeMaterialDark", "regular", "prominent", "light", "dark", "extraLight",
]);

function placeholderValues(ios) {
  const shield = ios.shield ?? {};
  const notification = ios.notification ?? {};
  const strings = {
    SHIELD_TITLE_PLACEHOLDER: shield.title ?? "Hold on!",
    SHIELD_SUBTITLE_PLACEHOLDER: shield.subtitle ?? "{appName} is blocked.",
    SHIELD_PRIMARY_BUTTON_PLACEHOLDER: shield.primaryButtonLabel ?? "Open App",
    SHIELD_SECONDARY_BUTTON_PLACEHOLDER: shield.secondaryButtonLabel === null ? "" : shield.secondaryButtonLabel ?? "Not now",
    SHIELD_TEMP_UNLOCK_TITLE_PLACEHOLDER: shield.tempUnlockTitle ?? "Almost there!",
    SHIELD_TEMP_UNLOCK_SUBTITLE_PLACEHOLDER: shield.tempUnlockSubtitle ?? "The shield is lifting. Try again in a moment.",
    SHIELD_TEMP_UNLOCK_BUTTON_PLACEHOLDER: shield.tempUnlockButtonLabel ?? "OK",
    NOTIFICATION_TITLE_PLACEHOLDER: notification.title ?? "App blocked",
    NOTIFICATION_BODY_PLACEHOLDER: notification.body ?? "Tap to return to the app.",
    NOTIFICATION_LINK_PLACEHOLDER: notification.link ?? "/unlock",
  };
  const values = Object.fromEntries(Object.entries(strings).map(([k, v]) => [`"${k}"`, `"${swiftString(v)}"`]));

  const colors = {
    PRIMARY: shield.primaryButtonColor ?? "#FB6107",
    TITLE: shield.titleColor ?? "#111111",
    SUBTITLE: shield.subtitleColor ?? "#737373",
    BUTTON_LABEL: shield.primaryButtonLabelColor ?? shield.titleColor ?? "#FFFFFF",
  };
  for (const [name, hex] of Object.entries(colors)) {
    const [r, g, b] = hexToRgb(hex);
    Object.assign(values, {
      [`SHIELD_${name}_R_PLACEHOLDER`]: r,
      [`SHIELD_${name}_G_PLACEHOLDER`]: g,
      [`SHIELD_${name}_B_PLACEHOLDER`]: b,
    });
  }

  if (shield.backgroundColor) {
    const [r, g, b] = hexToRgb(shield.backgroundColor);
    values.SHIELD_BG_COLOR_PLACEHOLDER = `UIColor(red: ${r}, green: ${g}, blue: ${b}, alpha: 1.0)`;
  } else {
    values.SHIELD_BG_COLOR_PLACEHOLDER = "nil";
  }
  const blur = shield.backgroundBlurStyle ?? (shield.backgroundColor ? null : "systemThickMaterial");
  if (blur && !BLUR_STYLES.has(blur)) throw new Error(`[react-native-nitro-app-blocker] Unknown backgroundBlurStyle "${blur}"`);
  values.SHIELD_BLUR_STYLE_PLACEHOLDER = blur ? `.${blur}` : "nil";
  return values;
}

function substitute(source, values) {
  let out = source;
  for (const [key, value] of Object.entries(values)) out = out.split(key).join(value);
  const leftover = out.match(/[A-Z_]+_PLACEHOLDER/);
  if (leftover) throw new Error(`[react-native-nitro-app-blocker] Unreplaced placeholder ${leftover[0]}`);
  return out;
}

function writeTargetInfoPlist(targetDir, type, appGroup) {
  const plist = requireFromApp("@expo/plist").default;
  const file = path.join(targetDir, "Info.plist");
  const info = fs.existsSync(file)
    ? plist.parse(fs.readFileSync(file, "utf8"))
    : requireFromApp("@bacons/apple-targets/build/target").getTargetInfoPlistForType(type);
  info[APP_GROUP_INFO_KEY] = appGroup;
  fs.writeFileSync(file, plist.build(info));
}

/** Writes build-ready extension sources into `<project>/targets`. Runs at config evaluation so
 *  `@bacons/apple-targets` sees final files on the first prebuild. */
function syncTargets(projectRoot, ios) {
  const values = placeholderValues(ios);
  const sharedDir = path.join(PACKAGE_ROOT, "ios", "Shared");
  const shared = fs.readdirSync(sharedDir).filter((f) => f.endsWith(".swift"));

  for (const [name, type] of Object.entries(TARGETS)) {
    const srcDir = path.join(PACKAGE_ROOT, "targets", name);
    const destDir = path.join(projectRoot, "targets", name);
    fs.mkdirSync(destDir, { recursive: true });

    for (const file of fs.readdirSync(destDir)) {
      if (file.endsWith(".swift")) fs.rmSync(path.join(destDir, file));
    }
    for (const file of fs.readdirSync(srcDir)) {
      const content = fs.readFileSync(path.join(srcDir, file), "utf8");
      fs.writeFileSync(path.join(destDir, file), file.endsWith(".swift") ? substitute(content, values) : content);
    }
    for (const file of shared) fs.copyFileSync(path.join(sharedDir, file), path.join(destDir, file));
    writeTargetInfoPlist(destDir, type, ios.appGroup);
  }

  const icon = ios.shield?.icon;
  if (icon) {
    const iconPath = path.resolve(projectRoot, icon);
    if (!fs.existsSync(iconPath)) throw new Error(`[react-native-nitro-app-blocker] ios.shield.icon not found: ${iconPath}`);
    const assets = path.join(projectRoot, "targets", "ShieldConfiguration", "assets");
    fs.mkdirSync(assets, { recursive: true });
    fs.copyFileSync(iconPath, path.join(assets, "shield-icon.png"));
  }
}

module.exports = { APP_GROUP_INFO_KEY, requireFromApp, syncTargets };
