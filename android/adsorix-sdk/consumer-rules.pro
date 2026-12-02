# The player talks to the app through these two functions; obfuscating them would silence it.
-keepclassmembers class com.adsorix.sdk.RewardedActivity$Bridge {
    @android.webkit.JavascriptInterface <methods>;
}
