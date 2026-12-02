# adsorix_rewarded

Rewarded ads from Adsorix for Flutter apps (Android and iOS). The visitor chooses to watch an ad in a locked-down full-screen player and earns a reward; your own server is told with a signed call, which is the part to trust.

Version 0.2.0.

> **Status of the iOS side: preview, not yet run on a device.** It was written on a Windows machine, where Swift cannot be built. The Dart side was analysed and tested (see [What was run](#what-was-run)); the Android side is the same as in 0.1.0.

## Install

Add the package from the GitHub repository to `pubspec.yaml`.

```yaml
dependencies:
  adsorix_rewarded:
    git:
      # REPOSITORY ADDRESS (the address of this repository here, and nowhere else in this file)
      url: https://github.com/hostpika/Adsorix-SDK.git
      path: flutter/adsorix_rewarded
      ref: v0.2.0
```

Then `flutter pub get`. iOS needs iOS 13 or newer (CocoaPods; run `pod install` in `ios` if Flutter does not do it for you).

## Use

```dart
import 'package:adsorix_rewarded/adsorix_rewarded.dart';

// Once, when the app starts.
await Adsorix.initialize(const AdsorixConfig());

// Load, then show.
final ad = await RewardedAd.load(zoneKey: 'YOUR_ZONE_KEY', userId: 'player-7');
final earned = await ad.show(
  onUserEarnedReward: (reward) => print('+${reward.amount} ${reward.name}'),
);
print('closed, earned: $earned');
```

- `userId` is who is playing, in your own system (letters, digits and `_ . : @ -`, up to 64 characters). It comes back to your server with the reward. It is required when the placement calls your server.
- The zone key is the 16 letters and digits shown in the Adsorix panel.
- An ad can be shown once and is good for 25 minutes after it was loaded. Only one ad can be on the screen at a time.
- Problems arrive as an `AdsorixException` with one of the codes `invalid_config`, `no_fill`, `network`, `expired`, `not_available`, `player_failed`.
- The player cannot be swiped away on iOS; its close button ends the ad. Closing before the reward is earned forfeits it, and `show` completes with `false`.

## Consent and the advertising ID

```dart
await Adsorix.initialize(AdsorixConfig(
  consent: const Consent(gdprApplies: true, tcString: tcString, advertising: true),
  advertisingId: advertisingId, // only after the visitor agreed
));
```

- `gdprApplies` and `tcString` are the IAB TCF values, if your app has a consent platform.
- `childDirected: true` is required for an app aimed at children. Nothing that recognises the visitor is sent then.
- The advertising ID (GAID on Android, IDFA on iOS) is never read by this plugin. You pass it, and it is only sent with `Consent.advertising` and never for a child-directed app.
- **On iOS the app shows the App Tracking Transparency prompt** (for example with an ATT plugin) and passes the IDFA only if the visitor allowed tracking. Add `NSUserTrackingUsageDescription` to `ios/Runner/Info.plist` in that case.
- For a local `http` ad server during development, set `allowInsecure: true` (and on iOS an App Transport Security exception). Never in a released app.

## Trust the signed call, not the screen

`onUserEarnedReward` lets the app show the reward at once. It runs inside the app, which a cheater controls. If the placement has a callback address, Adsorix calls **your server** with a signed request (with the `userId` you passed): give anything of value only when that call arrives and its signature checks out.

## How it is built

The plugin only opens the player; the player is the web page of the ad server. The native SDKs do the work: `android/` uses the Kotlin sources of `android/adsorix-sdk`, `ios/Classes` holds flat copies of the Swift sources of `ios/Sources/AdsorixSDK`. Both are copied in by `tools/sync-native.mjs`; do not edit the copies by hand.

## What was run

Run on the development machine: `flutter analyze` (no issues) and `flutter test` (5 tests, all passed) in this folder. These cover the Dart side against a stand-in for the native side.

**Not run:** the Swift code of the iOS plugin and the SDK copies (not compiled, no `pod lib lint`, no device), and the Android side again after the 0.2.0 changes.
