require "json"

package = JSON.parse(File.read(File.join(__dir__, "package.json")))

Pod::Spec.new do |s|
  s.name         = "NitroAppBlocker"
  s.version      = package["version"]
  s.summary      = package["description"]
  s.homepage     = package["homepage"]
  s.license      = package["license"]
  s.authors      = "react-native-nitro-app-blocker contributors"
  s.platforms    = { :ios => "16.0" }
  s.source       = { :git => package["repository"]["url"], :tag => s.version.to_s }

  s.source_files = ["ios/*.swift", "ios/Shared/*.swift"]
  s.exclude_files = "ios/Package.swift"
  s.frameworks   = ["FamilyControls", "ManagedSettings", "DeviceActivity"]

  load "nitrogen/generated/ios/NitroAppBlocker+autolinking.rb"
  add_nitrogen_files(s)

  s.dependency "React-jsi"
  s.dependency "React-callinvoker"
  install_modules_dependencies(s)
end
