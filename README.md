# Adsorix SDK

Rewarded ads for apps and websites, from the Adsorix ad network. The player chooses to watch a full-screen ad, the app is told when the reward is earned, and **your server** is told with a signed call: that call is the one to trust before giving anything of value.

Documentation with a step-by-step guide for every platform: https://adsorix.com/en/sdk (Deutsch: https://adsorix.com/de/sdk).

| Platform | Folder | Status | Get it |
|---|---|---|---|
| Android (Kotlin, Java) | [`android/`](android) | **Available**: unit tests, tested on an emulator | Maven package from GitHub Packages, or the `.aar` of a [release](https://github.com/hostpika/Adsorix-SDK/releases) |
| Flutter | [`flutter/adsorix_rewarded/`](flutter/adsorix_rewarded) | **Available on Android** (analysis, tests, built into a sample app); iOS: preview | git dependency in `pubspec.yaml` |
| Web | [`web/`](web) | **Available** | one script tag |
| iOS (Swift) | [`ios/`](ios) | **Preview**: written, logic tests exist, not yet compiled or run on a device | Swift Package Manager, from the address of this repository |
| React Native | [`react-native/`](react-native) | **Preview**: the TypeScript part is tested (48 tests); the native parts are not yet built or run on a device | npm package `@adsorix/react-native` (GitHub Packages, or the file of a release) |
| Unity | [`unity/`](unity) | **Preview**: the C# logic is tested; the Android and iOS bridges are not yet run in Unity | Unity Package Manager, git address with `?path=/unity` |

**Preview** means the code is complete and was read through carefully, but it has not been run on a device. Try a preview package in a test app first, and tell us what you find.

## Install in one minute

```kotlin
// Android: settings.gradle.kts, repositories { ... } and app/build.gradle.kts
maven {
    url = uri("https://maven.pkg.github.com/hostpika/Adsorix-SDK")
    credentials { username = "<github user>"; password = "<token with read:packages>" }
}
implementation("com.adsorix:adsorix-sdk:0.2.0")
```

```yaml
# Flutter: pubspec.yaml
dependencies:
  adsorix_rewarded:
    git:
      url: https://github.com/hostpika/Adsorix-SDK.git
      path: flutter/adsorix_rewarded
      ref: v0.2.0
```

```swift
// iOS: Xcode > File > Add Package Dependencies, paste https://github.com/hostpika/Adsorix-SDK.git
```

```sh
# React Native: use the file of the latest release, or the registry
npm install ./adsorix-react-native-0.2.0.tgz
```

```json
// Unity: Packages/manifest.json
"com.adsorix.sdk": "https://github.com/hostpika/Adsorix-SDK.git?path=/unity#v0.2.0"
```

Every folder has its own README with the complete usage, the consent rules and a sample.

## What every SDK does the same way

- `initialize` once, `load(zoneKey, userId)`, then `show`; the callbacks say `earned`, `closed` and the error (`INVALID_CONFIG`, `NO_FILL`, `NETWORK`, `EXPIRED`, `NOT_AVAILABLE`, `PLAYER_FAILED`).
- The zone key is the 16-character key of a **rewarded** placement of your app (or website) in the Adsorix panel. The user id is who is playing, in your own system; it comes back to your server with the reward.
- An ad is good for 25 minutes, can be shown once, and only one ad is on the screen at a time.
- The advertising ID is only sent with the player's consent and never in an app for children; the SDK never reads it by itself.
- Fake devices (emulator, rooted or jailbroken, side-loaded) are reported to the server, which does not reward them.

## For developers of the SDK

The Kotlin sources (`android/`) and the Swift sources (`ios/`) are written once. The Flutter plugin, the React Native module and the Unity package each contain a **copy**, so every package builds from a plain checkout or from its own archive:

```sh
node tools/sync-native.mjs           # copy the sources into the packages
node tools/sync-native.mjs --check   # CI: fail if a copy is out of date
node unity/Tools~/generate-meta.mjs  # Unity needs a .meta file for every copied file
```

Checks:

```sh
cd android && ./gradlew :adsorix-sdk:testDebugUnitTest :adsorix-sdk:assembleRelease
cd flutter/adsorix_rewarded && flutter analyze && flutter test
cd react-native && npm install && npx tsc --noEmit && npx jest
```

The Android library for Unity is `unity/Runtime/Plugins/Android/adsorix-sdk.aar`; rebuild it with `./gradlew :adsorix-sdk:assembleRelease` and copy `android/adsorix-sdk/build/outputs/aar/adsorix-sdk-release.aar` there when the Android code changes.

A release is a tag `vX.Y.Z`: a release pipeline (not included in this repository; set one up in GitHub Actions)  publishes the Android library to GitHub Packages (Maven) and the React Native package to GitHub Packages (npm), and attaches both as files to the GitHub release. Flutter, iOS and Unity are installed straight from the tag.

## Licence

MIT, see [LICENSE](LICENSE).
