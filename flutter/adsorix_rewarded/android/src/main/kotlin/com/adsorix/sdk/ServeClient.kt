package com.adsorix.sdk

import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.util.Locale
import org.json.JSONException
import org.json.JSONObject

/** What the ad server answered to a request for an ad. */
internal sealed interface ServeResult {
    /** An ad: [json] is the answer as the player wants it, [reward] what it gives. */
    data class Ad(val json: String, val reward: Reward) : ServeResult

    data object NoFill : ServeResult

    data class Failure(val error: AdsorixError) : ServeResult
}

/**
 * Asks the ad server for a rewarded ad: `POST {baseUrl}/v1/serve` with the zone, this app's package name, who is watching and what
 * the visitor agreed to. Blocking: call it from a background thread.
 */
internal class ServeClient(private val config: AdsorixConfig, private val userAgent: String) {
    fun body(zone: String, app: String, user: String?): String {
        val consent = JSONObject().apply {
            config.consent.gdprApplies?.let { put("gdpr", it) }
            config.consent.tcString?.let { put("tc", it) }
            if (config.consent.childDirected) put("child", true)
        }
        return JSONObject().apply {
            put("zone", zone)
            put("app", app)
            if (user != null) put("user", user)
            // The advertising ID identifies a person across apps: it only goes out when the visitor agreed, and never for a child.
            val id = config.advertisingId
            if (id != null && config.consent.advertising && !config.consent.childDirected && ID_FORMAT.matches(id)) put("uid", id)
            put("consent", consent)
        }.toString()
    }

    fun fetch(zone: String, app: String, user: String?): ServeResult {
        val connection = try {
            URL(config.baseUrl + "/v1/serve").openConnection() as HttpURLConnection
        } catch (e: IOException) {
            return ServeResult.Failure(AdsorixError(AdsorixError.Code.NETWORK, "bad address", e))
        }
        return try {
            connection.requestMethod = "POST"
            connection.connectTimeout = 8_000
            connection.readTimeout = 10_000
            connection.instanceFollowRedirects = false
            connection.doOutput = true
            connection.setRequestProperty("content-type", "application/json")
            connection.setRequestProperty("accept", "application/json")
            connection.setRequestProperty("user-agent", userAgent)
            connection.setRequestProperty("accept-language", Locale.getDefault().toLanguageTag())
            connection.outputStream.use { it.write(body(zone, app, user).toByteArray(Charsets.UTF_8)) }
            when (val status = connection.responseCode) {
                200 -> parse(connection.inputStream.use { it.readBytes().toString(Charsets.UTF_8) })
                204 -> ServeResult.NoFill
                else -> ServeResult.Failure(AdsorixError(AdsorixError.Code.NETWORK, "the ad server answered $status"))
            }
        } catch (e: IOException) {
            ServeResult.Failure(AdsorixError(AdsorixError.Code.NETWORK, "the ad server could not be reached", e))
        } finally {
            connection.disconnect()
        }
    }

    companion object {
        private val ID_FORMAT = Regex("^[A-Za-z0-9_-]{8,64}$")

        fun parse(text: String): ServeResult = try {
            val json = JSONObject(text)
            val reward = json.optJSONObject("reward")
            val name = reward?.optString("name").orEmpty()
            val amount = reward?.optInt("amount", 0) ?: 0
            val claim = reward?.optString("claim").orEmpty()
            if (reward == null || name.isEmpty() || amount <= 0 || claim.isEmpty()) {
                ServeResult.NoFill // an answer that is not a rewarded ad is not shown
            } else {
                ServeResult.Ad(text, Reward(name, amount))
            }
        } catch (e: JSONException) {
            ServeResult.Failure(AdsorixError(AdsorixError.Code.NETWORK, "the ad server's answer could not be read", e))
        }
    }
}
