/** @type {import('@bacons/apple-targets/app.plugin').ConfigFunction} */
module.exports = (config) => {
  const appGroup = config.ios?.entitlements?.["com.apple.security.application-groups"]?.[0];
  if (!appGroup) throw new Error("[react-native-nitro-app-blocker] ios.appGroup is required");
  return {
    type: "device-activity-monitor",
    name: "DeviceActivityMonitor",
    deploymentTarget: "16.0",
    bundleIdentifier: ".DeviceActivityMonitor",
    frameworks: ["DeviceActivity", "ManagedSettings"],
    entitlements: {
      "com.apple.developer.family-controls": true,
      "com.apple.security.application-groups": [appGroup],
    },
  };
};
