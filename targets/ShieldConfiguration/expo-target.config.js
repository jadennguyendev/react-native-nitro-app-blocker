/** @type {import('@bacons/apple-targets/app.plugin').ConfigFunction} */
module.exports = (config) => {
  const appGroup = config.ios?.entitlements?.["com.apple.security.application-groups"]?.[0];
  if (!appGroup) throw new Error("[react-native-nitro-app-blocker] ios.appGroup is required");
  return {
    type: "shield-config",
    name: "ShieldConfiguration",
    deploymentTarget: "16.0",
    bundleIdentifier: ".ShieldConfiguration",
    frameworks: ["DeviceActivity", "ManagedSettings", "ManagedSettingsUI"],
    entitlements: {
      "com.apple.developer.family-controls": true,
      "com.apple.security.application-groups": [appGroup],
    },
  };
};
