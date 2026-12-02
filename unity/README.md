# Adsorix Rewarded Ads for Unity

Rewarded ads for Android and iOS games, from the Adsorix ad network. The game asks for an ad, shows it full screen, and is told when the
player earned the reward. Your own server is told too, with a signed call (see "Trust the server, not the screen").

Package `com.adsorix.sdk`, version 0.2.0, Unity 2021.3 or newer.

> **Status: preview.** The platform-neutral C# (rules, types) was compiled and tested on a development machine. The Unity-specific code, the
> Android bridge and the iOS bridge were written and re-read carefully, but **have not been run in Unity or on a device yet**
> (details at the end).

## Install

<!-- REPLACE THE ADDRESS HERE: this is the only place in this README that names the repository. -->
Add this line to `Packages/manifest.json` of your game, in `dependencies`:

```json
"com.adsorix.sdk": "https://github.com/hostpika/Adsorix-SDK.git?path=/unity#v0.2.0"
```

(The same text can be pasted in Unity under Window > Package Manager > + > Add package from git URL. `#v0.2.0` pins a release; leave it out
for the latest. A private repository needs git to be able to log in to GitHub on the machine, for example with a credential manager or an
access token.)

Then, per platform:

- **Android.** The package needs `adsorix-sdk.aar` in `Runtime/Plugins/Android/` (the Kotlin SDK of this repository). The repository maintainer
  builds it and commits it; if it is missing, follow `Runtime/Plugins/Android/README.txt` in the package. Your game also needs the Kotlin
  standard library in its Gradle build: install the External Dependency Manager for Unity (the package declares what is needed), or add it to
  a custom main Gradle template. Both ways, and a shrinker rule for release builds, are written down in that same file.
- **iOS.** The package needs the Swift SDK sources in `Runtime/Plugins/iOS/AdsorixSDK/` (copied from `ios/` by `node tools/sync-native.mjs`
  and given their `.meta` files by `node unity/Tools~/generate-meta.mjs`). Set Target minimum iOS Version to 13.0 or higher. Unity builds the
  Swift files together with the Xcode project it makes.
- Run **Adsorix > Check setup** in the Unity editor: it lists what is missing for the build target you selected and what to do about it. The
  same list is printed as warnings when you build.

To try the sample: Package Manager > Adsorix Rewarded Ads > Samples > Import.

## Use

```csharp
using AdsorixSDK;

// Once, on the Unity main thread, early (for example in Awake of the first scene).
Adsorix.Initialize(new AdsorixConfig());

RewardedAd.Load("YOUR_ZONE_KEY", "player-7",
    ad => ad.Show(
        reward => ShowCoins(reward.Amount),      // the player earned it: show it
        earned => { /* the ad is gone; earned says whether the reward was earned */ },
        error => Debug.LogWarning(error)),
    error => Debug.LogWarning(error));           // NO_FILL, NETWORK, ...
```

- `Adsorix.Initialize(AdsorixConfig)` throws an `AdsorixError` (`INVALID_CONFIG`) when the address is not https. `AdsorixConfig` has
  `BaseUrl` (default `https://ads.adsorix.com`), `AllowInsecure`, `DeviceChecks`, `Consent` and `AdvertisingId`.
- The zone key is 16 letters and digits, from the Adsorix panel. The user id is who is playing in your own system: letters, digits and
  `_ . : @ -`, up to 64 characters; it is required when the placement calls your server.
- An ad is valid for 25 minutes after `Load` (`ad.IsExpired`), can be shown once, and only one ad can be on the screen. Otherwise `Show`
  reports `EXPIRED` or `NOT_AVAILABLE`.
- `AdsorixError.Code` is one of `InvalidConfig`, `NoFill`, `Network`, `Expired`, `NotAvailable`, `PlayerFailed`; `CodeName` gives the text
  used by every Adsorix SDK (`INVALID_CONFIG`, `NO_FILL`, `NETWORK`, `EXPIRED`, `NOT_AVAILABLE`, `PLAYER_FAILED`).
- All callbacks run on the Unity main thread. While the ad is open Android and iOS pause the game, so a callback that arrives meanwhile
  reaches the game when the ad is closed, in order (earned, then closed).
- The ad is played in a locked-down web view of the native SDK: it only talks to the app through two bridge functions, it cannot navigate away from the ad server's address, and a link the
  player chooses opens in the system browser.

## Consent

```csharp
Adsorix.Initialize(new AdsorixConfig
{
    Consent = new Consent
    {
        GdprApplies = true,          // from your consent platform (IAB TCF), if you have one
        TcString = tcfString,        // the TCF string, if you have it
        ChildDirected = false,       // true for a game aimed at children
        Advertising = playerAgreed,  // the player agreed to be recognised for advertising
    },
    AdvertisingId = advertisingId,   // optional; the SDK never reads it by itself
});
```

- The advertising ID is sent **only** with `Consent.Advertising = true`, and **never** when `ChildDirected` is true. The C# code and the
  native SDK both apply this rule.
- For a game aimed at children set `ChildDirected = true`: nothing that recognises the player is used.
- Device checks (emulator, rooted, side-loaded) are on by default: the server gives no reward for a claim from such a device, and builds
  that are debuggable are never flagged. Switch `DeviceChecks` off only for tests on an emulator.
- Plain http is only for development (`AllowInsecure`); never ship it.

## Trust the server, not the screen

`onEarned` is for the player to see. Anything of value (coins you sell, a level you unlock for good) should be given when **your server**
hears from Adsorix: if the placement has a callback address, Adsorix sends a **signed call** to it, with the user id you passed to `Load`.
Check the signature there. A rewarded screen on a phone can be faked; the signed call from Adsorix's server cannot.

## In the Unity editor

There is no native SDK in the editor, so a **stub** answers instead: after a short delay it reports a made-up reward and logs in the console
that it is a stub (`[Adsorix STUB]`). No ad server is contacted and nothing is shown. Tune it with `AdsorixStub` (`LoadDelaySeconds`,
`WatchSeconds`, `Reward`, `FailNextLoadWith`, `CloseEarly`). On platforms other than Android, iOS and the editor, requests answer
`NOT_AVAILABLE`.

## What was run, and what was not

Run on a Windows development machine (C# compiler of .NET Framework 4, outside the repository):

- The platform-neutral C# (`AdsorixTypes.cs`, `Rules.cs`): error codes and their names, zone key and user id validation, address rules, the
  25 minute expiry, the advertising ID rule. 39 assertions, all passed.
- The Unity-facing logic (`Adsorix`, `RewardedAd`, the main-thread queue, the editor stub) was compiled against a small fake of the
  `UnityEngine` classes it uses and driven frame by frame: load, show, earned before closed, the one-ad-on-screen rule, show-once, NO_FILL,
  closing early, a throwing game callback. 12 checks, all passed. This is a check of the logic, not of Unity itself.

Only written, **preview: not yet run on a device**, and not compiled in Unity:

- The parts that need real Unity classes: the editor window and build check (`Editor/`), the sample, and the hidden GameObject itself.
  They were re-read for compile errors, not compiled.
- The Android bridge (`AndroidBackend.cs`): JNI calls with exact signatures against the Kotlin SDK. Not compiled, not run against the `.aar`.
- The iOS bridge (`AdsorixUnityBridge.swift` and `.mm`, `IosBackend.cs`): not compiled with Xcode. It is written against the names of the
  Android SDK (`Adsorix.initialize`, `RewardedAd.load/show`, `AdsorixError.code/message`); the names were compared by reading with ios/Sources/AdsorixSDK (they match), but nothing was compiled,
  and every place that names it is in the last three functions of the Swift file, so a difference is a three-function fix.
- Delivery of the native callbacks to the Unity main thread, and the pause of the game while the player is open.

## License

See `LICENSE`.
