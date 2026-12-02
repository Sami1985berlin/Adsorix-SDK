# AdsorixSDK for iOS

Rewarded ads from Adsorix for iOS apps. The app asks the ad server for an ad, shows it full screen in a locked-down `WKWebView`, and is told when the visitor earned the reward. Your own server is told with a signed call: that is the part to trust.

Version 0.2.0. iOS 13 or newer, Swift 5.9 or newer.

> **Status: preview, not yet run on a device.** This package was written on a Windows machine, where Swift cannot be built. Nothing in it has been compiled, and the unit tests have not been run. See [What was run](#what-was-run).

## Install

In Xcode: **File > Add Package Dependencies...**, paste the repository address, choose "Up to Next Major Version" from `0.2.0`, and add the `AdsorixSDK` library to your app target.

<!-- REPOSITORY ADDRESS: the address of this repository (this is the one place in this file) -->
```
https://github.com/hostpika/Adsorix-SDK.git
```

In a `Package.swift`: `.package(url: "https://github.com/hostpika/Adsorix-SDK.git", from: "0.2.0")`. The manifest is in the root of the repository; the same package, for working on the SDK itself, is in `ios/Package.swift`.

## Use

```swift
import AdsorixSDK
import UIKit

// Once, when the app starts.
try Adsorix.initialize(AdsorixConfig())

// Load, then show over the screen that is in front.
RewardedAd.load(zoneKey: "YOUR_ZONE_KEY", userId: "player-7") { result in
    switch result {
    case .failure(let error):
        print("no ad: \(error.code.rawValue)")
    case .success(let ad):
        ad.show(
            from: viewController,
            onUserEarnedReward: { reward in print("+\(reward.amount) \(reward.name)") },
            onClosed: { earned in print("closed, earned: \(earned)") },
            onError: { error in print("could not show: \(error)") }
        )
    }
}
```

With async/await: `let ad = try await RewardedAd.load(zoneKey: "YOUR_ZONE_KEY", userId: "player-7")`.

A complete SwiftUI sample is in [`Example/AdsorixExampleApp.swift`](Example/AdsorixExampleApp.swift).

- `userId` is who is playing, in your own system (letters, digits and `_ . : @ -`, up to 64 characters). It comes back to your server with the reward. It is required when the placement calls your server.
- The zone key is the 16 letters and digits shown in the Adsorix panel.
- An ad can be shown once and is good for 25 minutes after it was loaded; after that `show` reports `expired`.
- Only one ad can be on the screen at a time; a second `show` reports `notAvailable`.
- Callbacks come on the main thread. Call `show` on the main thread.
- The player cannot be swiped away. Its close button ends the ad; closing before the reward is earned forfeits it.

Errors (`AdsorixError.code`): `invalidConfig`, `noFill`, `network`, `expired`, `notAvailable`, `playerFailed` (raw values `invalid_config`, `no_fill`, `network`, `expired`, `not_available`, `player_failed`).

## Consent and the advertising ID

```swift
try Adsorix.initialize(AdsorixConfig(
    consent: Consent(gdprApplies: true, tcString: tcString, childDirected: false, advertising: true),
    advertisingId: idfa   // only after the visitor allowed tracking
))
```

- `Consent.gdprApplies` and `Consent.tcString` are the IAB TCF values, if your app has a consent platform.
- `Consent.childDirected` must be `true` for an app aimed at children. Nothing that recognises the visitor is sent then.
- **The app shows the App Tracking Transparency prompt, not the SDK.** The SDK never reads the IDFA. If you want to pass it, ask with `ATTrackingManager.requestTrackingAuthorization`, and only when the visitor allowed tracking set `advertisingId` and `Consent.advertising`. Without `Consent.advertising` the ID is never sent, and it is never sent for a child-directed app. An all-zero ID (what iOS returns when tracking is refused) is never sent either.
- If you pass the IDFA, add `NSUserTrackingUsageDescription` to your app's `Info.plist` with a plain reason the visitor will understand.

### Info.plist

| Key | When |
| --- | --- |
| `NSUserTrackingUsageDescription` | Only if the app asks for tracking permission to pass the IDFA. |
| `NSAppTransportSecurity` exception | Only for local development against an `http` ad server (together with `allowInsecure: true`). Never in a released app. |

Nothing else is needed: the SDK needs no permissions, no background modes and no `LSApplicationQueriesSchemes`.

## Trust the signed call, not the screen

`onUserEarnedReward` is there so that the player sees the reward at once. It runs inside the app, which a cheater controls. If the placement has a callback address, Adsorix calls **your server** with a signed request (with the `userId` you passed) after the reward was earned: give anything of value only when that call arrives and its signature checks out.

## Device checks

When a reward is claimed the SDK adds a short report (`e` simulator, `r` jailbreak signs, `i` not installed from a store). The server does not reward claims that report a problem. It is a signal from an honest SDK, not proof. Development builds (`DEBUG`, or a build with a provisioning profile) are never flagged as side-loaded. Switch the report off with `deviceChecks: false` for tests on a simulator.

## Security of the player

- Only the ad server's address is loaded. Any other navigation of the player page is cancelled; a link the visitor taps ("Learn more") opens in the system browser, and only if it is a plain `http` or `https` address.
- The two functions `onEvent` and `openUrl` (the same as the Android bridge) are reachable as `window.AdsorixNative`, and only the ad server's own page is heard.
- Nothing the player stores survives it (non-persistent website data), and it cannot open windows on its own.

## What was run

Written and re-read for compile errors on a Windows machine. **Not compiled, not run:** the package, the unit tests (`Tests/AdsorixSDKTests`) and the example. The pure logic (validation, address rules, request body, response parsing, expiry, navigation rules, device rules) is covered by XCTest cases that are ready to run on a Mac:

```sh
xcodebuild test -scheme AdsorixSDK -destination 'platform=iOS Simulator,name=iPhone 15'
```

Still to do on a Mac: build, run the tests, and play a real rewarded ad on a device.
