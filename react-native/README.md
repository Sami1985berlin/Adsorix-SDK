# @adsorix/react-native

Rewarded ads from Adsorix for React Native apps, on Android and iOS. The app asks the ad server for an ad, shows it full screen in a locked-down WebView, and is told when the visitor has earned the reward. Your own server is told with a signed call, which is the part to trust.

Version 0.2.0. Written for the classic bridge: the native module is a plain module with promise methods and an event emitter, and needs no codegen. Whether it also works with the new architecture (through React Native's interop layer) has **not been tested**.

## Status: what was run and what was only written

| Part | State |
| --- | --- |
| TypeScript wrapper (`src/index.ts`) | Run here: `npx tsc --noEmit` is clean, `npx jest` passes (48 tests: validation, error mapping, expiry, event flow), `npm run build` produces `lib/`. |
| Android module (`android/`, Kotlin) | Preview: written and re-read for compile errors, **not yet built and not yet run on a device**. |
| iOS module (`ios/`, Swift, Objective-C, podspec) | Preview: written and re-read for compile errors, **not yet built and not yet run on a device or simulator** (no macOS here). |

Treat the native parts as a preview until they have been built in a real app (see "Try it" below).

## Install

The package is published to GitHub Packages (npm) of the SDK repository, and every release has the package file attached.

<!-- REPOSITORY ADDRESS: the address of this repository (the one place in this file; repository.url in package.json is the other one in this package). -->
```sh
# Option 1: the GitHub npm registry. Add these lines to the .npmrc of your app, then install.
#   @adsorix:registry=https://npm.pkg.github.com
#   //npm.pkg.github.com/:_authToken=<token with read:packages>
npm install @adsorix/react-native

# Option 2: the file attached to the release (https://github.com/hostpika/Adsorix-SDK/releases)
npm install ./adsorix-react-native-0.2.0.tgz

# Option 3: from a clone of the repository
git clone https://github.com/hostpika/Adsorix-SDK.git
npm install ./adsorix-sdk/react-native
```

Then:

```sh
# iOS only
cd ios && pod install
```

Android needs nothing more: autolinking adds the module, and the module's manifest adds the internet permission and the player activity (`com.adsorix.sdk.RewardedActivity`). Rebuild the app after installing (a Metro reload is not enough, the package has native code).

The native sources of the Android and iOS SDKs are already inside the package (options 1 and 2). In a clone (option 3) run `node tools/sync-native.mjs` in the repository root first if the folders `android/src/main/kotlin/com/adsorix/sdk` and `ios/AdsorixSDK` are empty. Metro does not follow symlinks: with option 3 prefer `npm pack` and install the file.

Requirements: React Native 0.71 or newer, Android `minSdk` 21, iOS 13.

The Kotlin sources of the Android SDK (`android/src/main/kotlin/com/adsorix/sdk/`) and the Swift sources of the iOS SDK (`ios/AdsorixSDK/`) in this package are copies, made by `tools/sync-native.mjs` in the repository. Do not edit them here.

## Use

```ts
import { initialize, loadRewarded, AdsorixError } from '@adsorix/react-native';

// Once, when the app starts.
await initialize({});

// When the player can choose to watch an ad.
const ad = await loadRewarded('YOUR_ZONE_KEY', 'player-7');
ad.onUserEarnedReward((reward) => console.log(`+${reward.amount} ${reward.name}`));
const result = await ad.show(); // settles when the visitor closes the ad
if (result.earned) {
  // result.reward is { name, amount }
}
```

### API

- `initialize(config?)`: `baseUrl` (default `https://ads.adsorix.com`, must be https), `allowInsecure` (http for development only), `deviceChecks` (default `true`), `consent`, `advertisingId`.
- `loadRewarded(zoneKey, userId?)` returns a `RewardedAdHandle` with `reward`, `isExpired`, `onUserEarnedReward(listener)` (returns a function that removes the listener) and `show()`.
- `show()` resolves with `{ earned: boolean; reward?: Reward }`. It rejects with an `AdsorixError`.
- `AdsorixError.code` is one of `INVALID_CONFIG`, `NO_FILL`, `NETWORK`, `EXPIRED`, `NOT_AVAILABLE`, `PLAYER_FAILED` (the same six as in the native SDKs).

Rules, the same as in the native SDKs and checked in JavaScript before native code is called:

- The zone key is 16 letters or digits. The user id is letters, digits and `_ . : @ -`, up to 64 characters. It is required when the placement calls your server.
- An ad can be used for 25 minutes after it was loaded (`isExpired`, and `show()` rejects with `EXPIRED`). An ad can be shown once, and only one ad can be on the screen: otherwise `show()` rejects with `NOT_AVAILABLE`.
- `NO_FILL` is normal (no ad for this visitor right now): try again later.

### Example: a game screen

```tsx
import React, { useCallback, useEffect, useRef, useState } from 'react';
import { Button, Text, View } from 'react-native';
import { AdsorixError, initialize, loadRewarded, RewardedAdHandle } from '@adsorix/react-native';

const ZONE_KEY = 'YOUR_ZONE_KEY'; // 16 characters, from the Adsorix panel
const PLAYER_ID = 'player-7'; // who is playing, in your own system

export function GameScreen() {
  const [coins, setCoins] = useState(0);
  const [adReady, setAdReady] = useState(false);
  const ad = useRef<RewardedAdHandle | null>(null);

  const prepareAd = useCallback(async () => {
    try {
      ad.current = await loadRewarded(ZONE_KEY, PLAYER_ID);
      setAdReady(true);
    } catch (e) {
      ad.current = null;
      setAdReady(false); // NO_FILL and NETWORK are normal: the button stays hidden until the next try
    }
  }, []);

  useEffect(() => {
    initialize({}).then(prepareAd, (e) => console.warn(e));
  }, [prepareAd]);

  const watchAd = async () => {
    const current = ad.current;
    if (!current) return;
    ad.current = null;
    setAdReady(false);
    // Show the reward at once. The server of the game gets the signed call and is the one to trust.
    current.onUserEarnedReward((reward) => setCoins((c) => c + reward.amount));
    try {
      await current.show();
    } catch (e) {
      if (e instanceof AdsorixError) console.warn(e.code, e.message);
    }
    prepareAd(); // the next ad
  };

  return (
    <View>
      <Text>Coins: {coins}</Text>
      {adReady && <Button title="Watch ad for 50 coins" onPress={watchAd} />}
    </View>
  );
}
```

## Consent

Pass what the visitor agreed to in `initialize`:

```ts
await initialize({
  consent: { gdprApplies: true, tcString: '<IAB TCF string>', advertising: true },
  advertisingId: advertisingIdFromYourApp,
});
```

- `gdprApplies` and `tcString` are the IAB TCF values when the app has a consent platform.
- `advertisingId` (the Google advertising ID on Android, the IDFA on iOS) is sent only when `consent.advertising` is `true`, and never when `consent.childDirected` is `true`. The package never reads the advertising ID itself: the app passes it. On iOS, ask for App Tracking Transparency permission first, and pass the IDFA only if the visitor allowed it.
- Set `consent.childDirected: true` for an app aimed at children. Nothing that recognises the visitor is used then.
- `deviceChecks` (default `true`) adds a short report to a reward claim: looks like an emulator or simulator, looks rooted or jailbroken, side-loaded app. The server does not give rewards for such claims. It is never raised for a debuggable build. Switch it off only for tests on an emulator.

## Trust the signed call, not the screen

`onUserEarnedReward` and `result.earned` run on the visitor's phone, so they are for the screen: show the coins, play a sound. A modified app can fake them. When the placement has a callback address, Adsorix calls **your server** with a signed request when the reward is really earned, and that call carries the `userId` you passed to `loadRewarded`. Check the signature there and give the reward (coins, lives, content) from your server only. Never give anything of value only because the app said so.

## The player is locked down

The ad is a page of the ad server (`/rewarded/frame`) in a WebView that may only load the ad server's host, cannot navigate away, and talks to the app through two functions only. A link the visitor chooses ("learn more") opens in the system browser.

## Try it (first time on a device)

1. Create a React Native app (`npx @react-native-community/cli init Trial`), install this package as above.
2. In the repository root run `node tools/sync-native.mjs` so the native sources are in place.
3. Android: `npx react-native run-android`. iOS: `cd ios && pod install`, then `npx react-native run-ios`.
4. Call `initialize` and `loadRewarded` with a zone key of a test placement, and report any build error: the native parts have not been compiled yet.

## Contents

- `src/index.ts`: the TypeScript wrapper. `__tests__/`: its tests (`npm test`).
- `android/`: Kotlin module `com.adsorix.reactnative` (`AdsorixReactNativeModule`, `AdsorixReactNativePackage`), Gradle files and manifest.
- `ios/`: `AdsorixReactNative.swift`, `AdsorixReactNative.m` (the `RCT_EXTERN_MODULE` declaration) and `../AdsorixReactNative.podspec`.

## Development

```sh
npm install
npx tsc --noEmit
npx jest
npm run build
```

See `LICENSE` and `CHANGELOG.md`.
