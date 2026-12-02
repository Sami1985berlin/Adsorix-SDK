require "json"

package = JSON.parse(File.read(File.join(__dir__, "package.json")))

Pod::Spec.new do |s|
  s.name         = "AdsorixReactNative"
  s.version      = package["version"]
  s.summary      = package["description"]
  s.homepage     = package["repository"]["url"].sub(/\.git$/, "")
  s.license      = { :type => "Proprietary", :file => "LICENSE" }
  s.authors      = { "Adsorix" => "support@adsorix.com" }
  s.platforms    = { :ios => "13.0" }
  s.source       = { :git => package["repository"]["url"], :tag => "react-native-v#{s.version}" }

  # ios/AdsorixSDK holds the Swift sources of the Adsorix iOS SDK (copied there by tools/sync-native.mjs); they are built together
  # with the module, so the module needs no `import` for them.
  s.source_files = "ios/**/*.{h,m,mm,swift}"
  s.frameworks   = "UIKit", "WebKit"
  s.swift_version = "5.0"

  if respond_to?(:install_modules_dependencies, true)
    install_modules_dependencies(s)
  else
    s.dependency "React-Core"
  end
end
