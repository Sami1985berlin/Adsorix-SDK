#
# To learn more about a Podspec see http://guides.cocoapods.org/syntax/podspec.html.
# Run `pod lib lint adsorix_rewarded.podspec` to validate before publishing.
#
# Repository address: the one place to the address of this repository.
repository = 'https://github.com/hostpika/Adsorix-SDK'

Pod::Spec.new do |s|
  s.name             = 'adsorix_rewarded'
  s.version          = '0.2.0'
  s.summary          = 'Rewarded ads from Adsorix for Flutter apps.'
  s.description      = <<-DESC
Rewarded ads from Adsorix: the visitor watches an ad in a locked-down player and earns a reward; your server is told with a signed call.
                       DESC
  s.homepage         = repository
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'Adsorix' => repository }
  s.source           = { :path => '.' }
  # Classes holds the plugin and flat copies of the Swift package sources (ios/Sources/AdsorixSDK) so that CocoaPods compiles them.
  s.source_files     = 'Classes/**/*.swift'
  s.dependency 'Flutter'
  s.platform         = :ios, '13.0'
  s.frameworks       = 'UIKit', 'WebKit'

  # Flutter.framework does not contain an i386 slice.
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  s.swift_version    = '5.0'
end
