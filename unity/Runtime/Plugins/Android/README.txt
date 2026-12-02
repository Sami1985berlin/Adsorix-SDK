Adsorix Android library for Unity
=================================

This folder must contain adsorix-sdk.aar (and its adsorix-sdk.aar.meta, which is already here: do not delete it, a Unity package from
git ignores a plugin without it). The .aar is the Kotlin SDK of this repository (android/adsorix-sdk), built once by the maintainer of the
repository and committed here. Nothing else is needed on the Unity side: the library has its own AndroidManifest.xml (INTERNET permission
and the RewardedActivity), and library manifests are merged by Gradle automatically.

Build it (Android Studio or a JDK 17 and the Android SDK installed, from the root of the repository):

    cd android
    ./gradlew :adsorix-sdk:assembleRelease
    cp adsorix-sdk/build/outputs/aar/adsorix-sdk-release.aar ../unity/Runtime/Plugins/Android/adsorix-sdk.aar

The version of the .aar must be the version of this package (0.2.0): the C# code calls the Kotlin classes by name and signature, and a
mismatch is reported at run time ("does not match this package").

What a game needs besides the .aar
----------------------------------

1. Kotlin standard library. The SDK is written in Kotlin and an .aar does not carry its dependencies. In the game, either

   - use the External Dependency Manager for Unity (EDM4U): Editor/AdsorixDependencies.xml of this package declares what is needed and
     it is picked up by "Assets > External Dependency Manager > Android Resolver > Force Resolve"; or
   - switch on Project Settings > Player > Publishing Settings > "Custom Main Gradle Template" and add to its dependencies block

         implementation 'org.jetbrains.kotlin:kotlin-stdlib:1.9.24'
         implementation 'androidx.annotation:annotation:1.9.1'

2. Minimum API level 21 (Unity 2021.3 itself needs 22 or higher, so this is met).

3. If "Minify" is switched on for release builds (Project Settings > Player > Publishing Settings), keep the SDK. The C# code reaches it
   through JNI by name, which a code shrinker cannot see. Switch on "Custom Proguard File" and add to it

         -keep class com.adsorix.sdk.** { *; }

Check it
--------

Menu "Adsorix > Check setup" in the Unity editor lists what is missing for the build target you have selected.

Threads
-------

The Kotlin SDK calls back on the Android UI thread. Unity runs its scripts on another thread, so the C# side puts every callback in a
queue and runs it on the Unity main thread, in order, during the next frame. While the ad is open, Unity is paused by Android: the
"reward earned" callback therefore reaches the game when the player has closed the ad (just before the "closed" callback). The server
callback does not wait for that and is the one to trust.
