/** @type {import('@bacons/apple-targets/app.plugin').ConfigFunction} */
module.exports = (config) => {
  const appGroup = config.ios?.entitlements?.["com.apple.security.application-groups"]?.[0];
  if (!appGroup) throw new Error("[react-native-nitro-app-blocker] ios.appGroup is required");
  return {
    type: "shield-action",
    name: "ShieldAction",
    deploymentTarget: "16.0",
    bundleIdentifier: ".ShieldAction",
    frameworks: ["DeviceActivity", "ManagedSettings", "ManagedSettingsUI", "UserNotifications"],
    entitlements: {
      "com.apple.developer.family-controls": true,
      "com.apple.security.application-groups": [appGroup],
    },
  };
};
