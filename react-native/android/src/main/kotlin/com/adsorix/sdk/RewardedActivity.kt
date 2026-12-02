package com.adsorix.sdk

import android.annotation.SuppressLint
import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.view.ViewGroup
import android.view.WindowManager
import android.webkit.JavascriptInterface
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import androidx.annotation.VisibleForTesting
import java.util.Locale
import org.json.JSONObject

/**
 * Plays the ad. The player is a web page of the ad server (`/rewarded/frame`) in a locked-down WebView: it may only talk to the app
 * through the two functions of [Bridge], it may not leave the ad server's address, and a link the visitor chooses ("learn more") is
 * opened in the visitor's browser, never inside the player.
 */
class RewardedActivity : Activity() {
    private var webView: WebView? = null
    private var earned = false
    private var finished = false
    private var played = false

    @SuppressLint("SetJavaScriptEnabled", "AddJavascriptInterface")
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val session = ShowSession.current()
        if (session == null) {
            finish()
            return
        }
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        val (ad, _) = session
        val base = ad.config.baseUrl
        val view = WebView(this)
        webView = view
        view.settings.apply {
            javaScriptEnabled = true
            mediaPlaybackRequiresUserGesture = false
            domStorageEnabled = false
            allowFileAccess = false
            allowContentAccess = false
            javaScriptCanOpenWindowsAutomatically = false
            setSupportMultipleWindows(false)
            mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
            cacheMode = WebSettings.LOAD_DEFAULT
        }
        view.setBackgroundColor(0xFF0B0E13.toInt())
        view.addJavascriptInterface(Bridge(), "AdsorixNative")
        view.webViewClient = object : WebViewClient() {
            override fun onPageFinished(webView: WebView, url: String) {
                if (played || !UrlRules.sameHost(url, base)) return
                played = true
                val device = if (ad.config.deviceChecks) DeviceIntegrity.report(this@RewardedActivity) else ""
                val meta = JSONObject().put("device", device).toString()
                // The answer of the ad server is JSON, which is also a JavaScript value; two separator characters are the exception.
                val json = ad.adJson.replace("\u2028", "\\u2028").replace("\u2029", "\\u2029")
                webView.evaluateJavascript("window.adsorixPlay($json,$meta)", null)
            }

            // The player never leaves the ad server's address: other web pages are opened in the visitor's browser instead.
            override fun shouldOverrideUrlLoading(webView: WebView, request: WebResourceRequest): Boolean {
                if (!request.isForMainFrame) return false
                val url = request.url.toString()
                val ours = UrlRules.sameHost(url, base)
                if (!ours) openExternal(url)
                return !(ours && request.url.path == Uri.parse("$base/rewarded/frame").path)
            }

            override fun onReceivedError(webView: WebView, request: WebResourceRequest, error: WebResourceError) {
                if (request.isForMainFrame && !earned) fail("the player could not be loaded (${error.description})")
            }
        }
        setContentView(FrameLayout(this).apply {
            setBackgroundColor(0xFF0B0E13.toInt())
            addView(view, ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
        })
        current = this
        view.loadUrl("$base/rewarded/frame?lang=${Locale.getDefault().language}")
    }

    /** What the player may tell the app. Anything else it sends is ignored. */
    private inner class Bridge {
        @JavascriptInterface
        fun onEvent(json: String) {
            runOnUiThread { handle(json) }
        }

        @JavascriptInterface
        fun openUrl(url: String) {
            runOnUiThread { openExternal(url) }
        }
    }

    private fun handle(json: String) {
        if (finished) return
        val type = runCatching { JSONObject(json).optString("type") }.getOrDefault("")
        when (type) {
            "reward" -> if (!earned) {
                earned = true
                ShowSession.current()?.let { (ad, callback) -> callback.onUserEarnedReward(ad.reward) }
            }
            "close" -> finishWith(null)
        }
    }

    private fun openExternal(url: String) {
        if (!UrlRules.isWebAddress(url)) return
        runCatching { startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
    }

    private fun fail(message: String) {
        finishWith(AdsorixError(AdsorixError.Code.PLAYER_FAILED, message))
    }

    private fun finishWith(error: AdsorixError?) {
        if (finished) return
        finished = true
        val callback = ShowSession.current()?.second
        ShowSession.end()
        if (error != null) callback?.onError(error) else callback?.onClosed(earned)
        finish()
    }

    @Deprecated("Deprecated in Java")
    override fun onBackPressed() {
        // The visitor can always leave; leaving early forfeits the reward.
        finishWith(null)
    }

    override fun onDestroy() {
        if (current === this) current = null
        finishWith(null)
        webView?.apply {
            stopLoading()
            removeJavascriptInterface("AdsorixNative")
            destroy()
        }
        webView = null
        super.onDestroy()
    }

    /** Runs a script in the player (tests drive the player this way). */
    @VisibleForTesting
    internal fun evaluate(script: String, onResult: (String?) -> Unit = {}) {
        runOnUiThread { webView?.evaluateJavascript(script) { onResult(it) } }
    }

    companion object {
        @Volatile
        @VisibleForTesting
        internal var current: RewardedActivity? = null
    }
}
