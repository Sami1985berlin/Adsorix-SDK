package com.adsorix.sdk

import android.content.Context

/**
 * Entry point. Call [initialize] once, for example in `Application.onCreate`, then load and show ads with [RewardedAd].
 *
 * ```kotlin
 * Adsorix.initialize(this, AdsorixConfig())
 * RewardedAd.load(this, "YOUR_ZONE_KEY", userId = "player-7", callback = object : RewardedAd.LoadCallback { ... })
 * ```
 */
object Adsorix {
    const val VERSION = "0.2.0"

    @Volatile
    private var current: AdsorixConfig? = null

    /** Sets up the SDK. The address must be https (or http with [AdsorixConfig.allowInsecure]). */
    @JvmStatic
    fun initialize(@Suppress("UNUSED_PARAMETER") context: Context, config: AdsorixConfig = AdsorixConfig()) {
        require(UrlRules.baseUrlAllowed(config.baseUrl, config.allowInsecure)) { "baseUrl must be an https address" }
        current = config.copy(baseUrl = config.baseUrl.trimEnd('/'))
    }

    internal fun config(): AdsorixConfig =
        current ?: throw AdsorixError(AdsorixError.Code.INVALID_CONFIG, "Adsorix.initialize was not called")
}

/** The address rules, apart from Android so that they can be tested on the development machine. */
internal object UrlRules {
    fun baseUrlAllowed(url: String, allowInsecure: Boolean): Boolean {
        val lower = url.trim().lowercase()
        if (lower.startsWith("https://")) return hostOf(lower) != null
        return allowInsecure && lower.startsWith("http://") && hostOf(lower) != null
    }

    private fun hostOf(url: String): String? =
        Regex("^https?://([^/:?#@]+)(:\\d{1,5})?(/.*)?$").find(url)?.groupValues?.get(1)?.takeIf { it.isNotBlank() }

    /** The visitor-chosen link of an ad (the "learn more" button) is only ever opened if it is a plain web address. */
    fun isWebAddress(url: String): Boolean = Regex("^https?://[^\\s]+$", RegexOption.IGNORE_CASE).matches(url)

    fun sameHost(a: String, b: String): Boolean {
        val host = { u: String -> hostOf(u.lowercase()) }
        val left = host(a)
        return left != null && left == host(b)
    }
}
