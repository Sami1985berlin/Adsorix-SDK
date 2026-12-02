package com.adsorix.adsorix_rewarded

import android.app.Activity
import android.content.Context
import com.adsorix.sdk.Adsorix
import com.adsorix.sdk.AdsorixConfig
import com.adsorix.sdk.AdsorixError
import com.adsorix.sdk.Consent
import com.adsorix.sdk.Reward
import com.adsorix.sdk.RewardedAd
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import java.util.UUID

/**
 * Connects the Dart side to the Adsorix Android SDK: `initialize`, `load` and `show` come in; `onReward`, `onClosed` and `onError`
 * go back (each with the id of the ad they are about).
 */
class AdsorixRewardedPlugin : FlutterPlugin, MethodCallHandler, ActivityAware {
    private lateinit var channel: MethodChannel
    private lateinit var context: Context
    private var activity: Activity? = null
    private val ads = HashMap<String, RewardedAd>()

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "adsorix_rewarded")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        ads.clear()
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding.activity
    }

    override fun onDetachedFromActivityForConfigChanges() {
        activity = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        activity = binding.activity
    }

    override fun onDetachedFromActivity() {
        activity = null
    }

    override fun onMethodCall(call: MethodCall, result: Result) {
        when (call.method) {
            "initialize" -> initialize(call, result)
            "load" -> load(call, result)
            "show" -> show(call, result)
            else -> result.notImplemented()
        }
    }

    private fun initialize(call: MethodCall, result: Result) {
        try {
            val consent = call.argument<Map<String, Any?>>("consent") ?: emptyMap()
            Adsorix.initialize(
                context,
                AdsorixConfig(
                    baseUrl = call.argument<String>("baseUrl") ?: "https://ads.adsorix.com",
                    allowInsecure = call.argument<Boolean>("allowInsecure") ?: false,
                    deviceChecks = call.argument<Boolean>("deviceChecks") ?: true,
                    consent = Consent(
                        gdprApplies = consent["gdprApplies"] as Boolean?,
                        tcString = consent["tcString"] as String?,
                        childDirected = consent["childDirected"] as Boolean? ?: false,
                        advertising = consent["advertising"] as Boolean? ?: false,
                    ),
                    advertisingId = call.argument<String>("advertisingId"),
                ),
            )
            result.success(null)
        } catch (e: IllegalArgumentException) {
            result.error("invalid_config", e.message, null)
        }
    }

    private fun load(call: MethodCall, result: Result) {
        val zone = call.argument<String>("zone") ?: return result.error("invalid_config", "zone is missing", null)
        RewardedAd.load(
            context,
            zone,
            call.argument<String>("user"),
            object : RewardedAd.LoadCallback {
                override fun onLoaded(ad: RewardedAd) {
                    val id = UUID.randomUUID().toString()
                    ads[id] = ad
                    result.success(mapOf("id" to id, "name" to ad.reward.name, "amount" to ad.reward.amount))
                }

                override fun onFailed(error: AdsorixError) {
                    result.error(codeOf(error), error.message, null)
                }
            },
        )
    }

    private fun show(call: MethodCall, result: Result) {
        val id = call.argument<String>("id")
        val ad = id?.let { ads.remove(it) }
        val host = activity
        if (id == null || ad == null) return result.error("not_available", "unknown or already shown ad", null)
        if (host == null) return result.error("player_failed", "no activity to show the ad over", null)
        result.success(null)
        ad.show(
            host,
            object : RewardedAd.ShowCallback {
                override fun onUserEarnedReward(reward: Reward) {
                    channel.invokeMethod("onReward", mapOf("id" to id))
                }

                override fun onClosed(earned: Boolean) {
                    channel.invokeMethod("onClosed", mapOf("id" to id, "earned" to earned))
                }

                override fun onError(error: AdsorixError) {
                    channel.invokeMethod("onError", mapOf("id" to id, "code" to codeOf(error), "message" to error.message))
                }
            },
        )
    }

    private fun codeOf(error: AdsorixError): String = error.code.name.lowercase()
}
