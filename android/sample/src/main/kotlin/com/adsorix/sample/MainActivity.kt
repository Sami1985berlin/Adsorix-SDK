package com.adsorix.sample

import android.app.Activity
import android.graphics.Typeface
import android.os.Bundle
import android.view.Gravity
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import com.adsorix.sdk.Adsorix
import com.adsorix.sdk.AdsorixConfig
import com.adsorix.sdk.AdsorixError
import com.adsorix.sdk.Reward
import com.adsorix.sdk.RewardedAd

/**
 * A tiny game: watching a rewarded ad gives coins. It shows the whole integration in one screen:
 * [Adsorix.initialize], [RewardedAd.load], [RewardedAd.show] and the three callbacks.
 *
 * The address of the ad server, the placement and the player's id can be passed as intent extras (`baseUrl`, `zone`, `user`), which is
 * how the tests drive it; the defaults are for an ad server on the development machine (10.0.2.2 is the computer as the emulator sees it).
 */
class MainActivity : Activity() {
    private var coins = 0
    private var loaded: RewardedAd? = null
    private lateinit var status: TextView
    private lateinit var wallet: TextView
    private lateinit var load: Button
    private lateinit var show: Button

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val baseUrl = intent.getStringExtra("baseUrl") ?: "http://10.0.2.2:4001"
        val zone = intent.getStringExtra("zone") ?: "YOUR_ZONE_KEY_16"
        val user = intent.getStringExtra("user") ?: "player-1"
        Adsorix.initialize(
            this,
            AdsorixConfig(
                baseUrl = baseUrl,
                allowInsecure = baseUrl.startsWith("http://"), // only for the development machine
                deviceChecks = intent.getBooleanExtra("deviceChecks", true),
            ),
        )

        wallet = TextView(this).apply { textSize = 28f; typeface = Typeface.DEFAULT_BOLD; contentDescription = "wallet" }
        status = TextView(this).apply { textSize = 16f; contentDescription = "status" }
        load = Button(this).apply { text = "Load an ad"; contentDescription = "load" }
        show = Button(this).apply { text = "Watch ad for coins"; isEnabled = false; contentDescription = "show" }
        setContentView(
            LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                gravity = Gravity.CENTER
                setPadding(48, 48, 48, 48)
                addView(wallet)
                addView(status)
                addView(load)
                addView(show)
            },
        )
        render("Load an ad to begin.")

        load.setOnClickListener {
            load.isEnabled = false
            render("Loading...")
            RewardedAd.load(
                this,
                zone,
                user,
                object : RewardedAd.LoadCallback {
                    override fun onLoaded(ad: RewardedAd) {
                        loaded = ad
                        show.isEnabled = true
                        load.isEnabled = true
                        render("Ready: ${ad.reward.amount} ${ad.reward.name}")
                    }

                    override fun onFailed(error: AdsorixError) {
                        load.isEnabled = true
                        render("No ad: ${error.code}")
                    }
                },
            )
        }
        show.setOnClickListener {
            val ad = loaded ?: return@setOnClickListener
            loaded = null
            show.isEnabled = false
            ad.show(
                this,
                object : RewardedAd.ShowCallback {
                    override fun onUserEarnedReward(reward: Reward) {
                        coins += reward.amount
                        render("Earned ${reward.amount} ${reward.name}")
                    }

                    override fun onClosed(earned: Boolean) {
                        render(if (earned) "Thanks! Coins: $coins" else "Closed early, no reward.")
                    }

                    override fun onError(error: AdsorixError) {
                        render("Error: ${error.code}")
                    }
                },
            )
        }
    }

    private fun render(message: String) {
        status.text = message
        wallet.text = "Coins: $coins"
    }
}
