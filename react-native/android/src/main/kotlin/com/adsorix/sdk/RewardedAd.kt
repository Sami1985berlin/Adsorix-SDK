package com.adsorix.sdk

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.webkit.WebSettings
import java.util.concurrent.Executors

/**
 * A rewarded ad: the visitor chooses to watch it and gets something in return.
 *
 * ```kotlin
 * RewardedAd.load(context, "ZONE_KEY", userId = "player-7", callback = object : RewardedAd.LoadCallback {
 *     override fun onLoaded(ad: RewardedAd) = ad.show(activity, object : RewardedAd.ShowCallback {
 *         override fun onUserEarnedReward(reward: Reward) { /* show it to the player */ }
 *         override fun onClosed(earned: Boolean) {}
 *         override fun onError(error: AdsorixError) {}
 *     })
 *     override fun onFailed(error: AdsorixError) {}
 * })
 * ```
 *
 * [ShowCallback.onUserEarnedReward] tells the app so that the visitor sees it. If the placement has a callback address, Adsorix also
 * tells **your server** with a signed call: that is the one to trust before giving anything of value.
 */
class RewardedAd internal constructor(
    internal val adJson: String,
    val reward: Reward,
    internal val config: AdsorixConfig,
    private val loadedAtMillis: Long,
) {
    interface LoadCallback {
        fun onLoaded(ad: RewardedAd)
        fun onFailed(error: AdsorixError)
    }

    interface ShowCallback {
        /** The ad was watched; the visitor has earned [reward]. Called once, before the visitor closes the ad. */
        fun onUserEarnedReward(reward: Reward)

        /** The ad is gone from the screen. [earned] says whether the reward was earned. */
        fun onClosed(earned: Boolean)

        fun onError(error: AdsorixError)
    }

    private var shown = false

    /** An ad can be used for 25 minutes after it was loaded (the links in it are good for 30). */
    val isExpired: Boolean get() = System.currentTimeMillis() - loadedAtMillis > EXPIRES_AFTER_MILLIS

    /** Opens the player over [activity]. An ad can be shown once. */
    fun show(activity: Activity, callback: ShowCallback) {
        when {
            isExpired -> callback.onError(AdsorixError(AdsorixError.Code.EXPIRED, "this ad was loaded too long ago, load a new one"))
            shown || !ShowSession.begin(this, callback) ->
                callback.onError(AdsorixError(AdsorixError.Code.NOT_AVAILABLE, "this ad was shown already, or another one is on the screen"))
            else -> {
                shown = true
                try {
                    activity.startActivity(Intent(activity, RewardedActivity::class.java))
                } catch (e: RuntimeException) {
                    ShowSession.end()
                    callback.onError(AdsorixError(AdsorixError.Code.PLAYER_FAILED, "the player could not be opened", e))
                }
            }
        }
    }

    companion object {
        internal const val EXPIRES_AFTER_MILLIS = 25 * 60 * 1000L
        private val USER_ID = Regex("^[A-Za-z0-9_.:@-]{1,64}$")
        private val worker = Executors.newSingleThreadExecutor { runnable -> Thread(runnable, "adsorix-load").apply { isDaemon = true } }
        private val main = Handler(Looper.getMainLooper())

        /**
         * Asks for an ad. [userId] is who is playing, in your own system: it comes back to your server with the reward, so it can say who
         * to give it to (letters, digits and `_ . : @ -`, up to 64 characters). It is required when the placement calls your server.
         */
        @JvmStatic
        fun load(context: Context, zoneKey: String, userId: String?, callback: LoadCallback) {
            val config = try {
                Adsorix.config()
            } catch (e: AdsorixError) {
                callback.onFailed(e)
                return
            }
            if (!ZONE_KEY.matches(zoneKey) || (userId != null && !USER_ID.matches(userId))) {
                callback.onFailed(AdsorixError(AdsorixError.Code.INVALID_CONFIG, "the zone key or the user id has the wrong shape"))
                return
            }
            val app = context.applicationContext
            val agent = userAgent(app)
            worker.execute {
                val result = try {
                    ServeClient(config, agent).fetch(zoneKey, app.packageName, userId)
                } catch (e: Throwable) {
                    // Whatever goes wrong, the app hears about it: a silent failure would leave it waiting for ever.
                    ServeResult.Failure(AdsorixError(AdsorixError.Code.NETWORK, "the request failed: ${e.javaClass.simpleName}", e))
                }
                main.post {
                    when (result) {
                        is ServeResult.Ad -> callback.onLoaded(RewardedAd(result.json, result.reward, config, System.currentTimeMillis()))
                        ServeResult.NoFill -> callback.onFailed(AdsorixError(AdsorixError.Code.NO_FILL, "there is no ad for now"))
                        is ServeResult.Failure -> callback.onFailed(result.error)
                    }
                }
            }
        }

        private val ZONE_KEY = Regex("^[0-9A-Za-z]{16}$")

        /** Like a browser, because ad servers do not answer programs. */
        private fun userAgent(context: Context): String =
            runCatching { WebSettings.getDefaultUserAgent(context) }.getOrDefault("Mozilla/5.0 (Linux; Android)") + " AdsorixSDK/" + Adsorix.VERSION
    }
}

/** The one ad that is on the screen, handed to the activity that plays it. */
internal object ShowSession {
    @Volatile
    private var active: Pair<RewardedAd, RewardedAd.ShowCallback>? = null

    @Synchronized
    fun begin(ad: RewardedAd, callback: RewardedAd.ShowCallback): Boolean {
        if (active != null) return false
        active = ad to callback
        return true
    }

    fun current(): Pair<RewardedAd, RewardedAd.ShowCallback>? = active

    @Synchronized
    fun end() {
        active = null
    }
}
