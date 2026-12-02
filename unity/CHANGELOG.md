# Changelog

## 0.2.0

First release of the Unity package (the version matches the Android, iOS, Flutter and React Native SDKs).

- `Adsorix.Initialize(AdsorixConfig)`, `RewardedAd.Load(zoneKey, userId, onLoaded, onFailed)` and `ad.Show(onEarned, onClosed, onError)`.
- `AdsorixConfig`, `Consent`, `Reward` and `AdsorixError` with the six codes of the other SDKs.
- Android: bridge to the Kotlin SDK through JNI (the `.aar` is built from `android/` and put into `Runtime/Plugins/Android`).
- iOS: Swift and Objective-C++ bridge to the Swift SDK (sources copied into `Runtime/Plugins/iOS/AdsorixSDK`).
- Editor and play mode: a stub that answers a fake reward after a delay and says so in the console (`AdsorixStub`).
- Editor window "Adsorix > Check setup" and a build-time warning list.
- Preview: not yet run on a device or in the Unity editor.
