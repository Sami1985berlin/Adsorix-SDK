package com.adsorix.reactnative

import com.adsorix.sdk.Adsorix
import com.adsorix.sdk.AdsorixConfig
import com.adsorix.sdk.AdsorixError
import com.adsorix.sdk.Consent
import com.adsorix.sdk.Reward
import com.adsorix.sdk.RewardedAd
import com.facebook.react.bridge.Arguments
import com.facebook.react.bridge.Promise
import com.facebook.react.bridge.ReactApplicationContext
import com.facebook.react.bridge.ReactContextBaseJavaModule
import com.facebook.react.bridge.ReactMethod
import com.facebook.react.bridge.ReadableMap
import com.facebook.react.bridge.UiThreadUtil
import com.facebook.react.bridge.WritableMap
import com.facebook.react.modules.core.DeviceEventManagerModule
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap

/**
 * Connects the JavaScript side to the Adsorix Android SDK: `initialize`, `load` and `show` come in as promises; `adsorixReward`,
 * `adsorixClosed` and `adsorixError` go back as events (each with the id of the ad they are about).
 */
class AdsorixReactNativeModule(private val reactContext: ReactApplicationContext) : ReactContextBaseJavaModule(reactContext) {
    private val ads = ConcurrentHashMap<String, RewardedAd>()

    override fun getName(): String = NAME

    @ReactMethod
    fun initialize(config: ReadableMap, promise: Promise) {
        try {
            val consent = if (config.hasKey("consent") && !config.isNull("consent")) config.getMap("consent") else null
            Adsorix.initialize(
                reactContext.applicationContext,
                AdsorixConfig(
                    baseUrl = config.string("baseUrl") ?: "https://ads.adsorix.com",
                    allowInsecure = config.bool("allowInsecure") ?: false,
                    deviceChecks = config.bool("deviceChecks") ?: true,
                    consent = Consent(
                        gdprApplies = consent?.bool("gdprApplies"),
                        tcString = consent?.string("tcString"),
                        childDirected = consent?.bool("childDirected") ?: false,
                        advertising = consent?.bool("advertising") ?: false,
                    ),
                    advertisingId = config.string("advertisingId"),
                ),
            )
            promise.resolve(null)
        } catch (e: IllegalArgumentException) {
            promise.reject(CODE_INVALID_CONFIG, e.message ?: "invalid configuration", e)
        }
    }

    @ReactMethod
    fun load(zoneKey: String, userId: String?, promise: Promise) {
        // An ad that was loaded and never shown is useless after 25 minutes: do not keep it.
        for ((key, ad) in ads) if (ad.isExpired) ads.remove(key)
        RewardedAd.load(
            reactContext.applicationContext,
            zoneKey,
            userId,
            object : RewardedAd.LoadCallback {
                override fun onLoaded(ad: RewardedAd) {
                    val id = UUID.randomUUID().toString()
                    ads[id] = ad
                    val result = Arguments.createMap().apply {
                        putString("id", id)
                        putString("name", ad.reward.name)
                        putInt("amount", ad.reward.amount)
                    }
                    promise.resolve(result)
                }

                override fun onFailed(error: AdsorixError) {
                    promise.reject(error.code.name, error.message, error)
                }
            },
        )
    }

    @ReactMethod
    fun show(id: String, promise: Promise) {
        // The player opens over the screen the visitor is on, and an activity is only started from the main thread.
        UiThreadUtil.runOnUiThread {
            val host = reactContext.currentActivity
            // Without an activity the ad stays in the table, so that the app can try again once there is one.
            val ad = if (host == null) ads[id] else ads.remove(id)
            when {
                ad == null -> promise.reject(AdsorixError.Code.NOT_AVAILABLE.name, "unknown or already shown ad")
                host == null -> promise.reject(AdsorixError.Code.PLAYER_FAILED.name, "no activity to show the ad over")
                else -> {
                    promise.resolve(null)
                    ad.show(
                        host,
                        object : RewardedAd.ShowCallback {
                            override fun onUserEarnedReward(reward: Reward) {
                                emit("adsorixReward", Arguments.createMap().apply { putString("id", id) })
                            }

                            override fun onClosed(earned: Boolean) {
                                emit("adsorixClosed", Arguments.createMap().apply {
                                    putString("id", id)
                                    putBoolean("earned", earned)
                                })
                            }

                            override fun onError(error: AdsorixError) {
                                emit("adsorixError", Arguments.createMap().apply {
                                    putString("id", id)
                                    putString("code", error.code.name)
                                    putString("message", error.message)
                                })
                            }
                        },
                    )
                }
            }
        }
    }

    /** Required by the event emitter on the JavaScript side; there is nothing to start or stop here. */
    @ReactMethod
    fun addListener(@Suppress("UNUSED_PARAMETER") eventName: String) = Unit

    @ReactMethod
    fun removeListeners(@Suppress("UNUSED_PARAMETER") count: Double) = Unit

    private fun emit(event: String, body: WritableMap) {
        if (!reactContext.hasActiveReactInstance()) return
        reactContext.getJSModule(DeviceEventManagerModule.RCTDeviceEventEmitter::class.java).emit(event, body)
    }

    private fun ReadableMap.string(key: String): String? = if (hasKey(key) && !isNull(key)) getString(key) else null

    private fun ReadableMap.bool(key: String): Boolean? = if (hasKey(key) && !isNull(key)) getBoolean(key) else null

    companion object {
        const val NAME = "AdsorixReactNative"
        private const val CODE_INVALID_CONFIG = "INVALID_CONFIG"
    }
}
