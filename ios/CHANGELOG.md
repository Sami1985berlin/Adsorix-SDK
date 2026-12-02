# Changelog

## 0.2.0

* First release of the iOS SDK (preview: not yet run on a device).
* Rewarded ads: `Adsorix.initialize`, `RewardedAd.load` (completion and async/await) and `show(from:)`, with the same rules and error codes as the Android SDK.
* Player in a locked-down `WKWebView`, full screen, with the same two-function bridge as on Android.
* Device report (simulator, jailbreak signs, side-loaded) that is never sent as a problem for development builds.
