package com.adsorix.sdk

import android.os.Bundle
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import java.util.concurrent.CopyOnWriteArrayList
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test

/**
 * The SDK against the real ad server, collector and worker (the end-to-end suite starts them and passes the address, an app placement
 * and two player ids as instrumentation arguments: `adserver`, `zone`, `user`, `userEmulated`). Without them these tests are skipped.
 *
 * The real player page runs in the WebView; the test presses its buttons. What the servers did with the claims is checked by the
 * suite that started them: the first player's reward must arrive at the publisher's server, the second's (an emulator that reports
 * itself) must not.
 */
class RealAdServerInstrumentedTest {
    private val context get() = InstrumentationRegistry.getInstrumentation().targetContext
    private val args: Bundle get() = InstrumentationRegistry.getArguments()
    private var scenario: ActivityScenario<TestHostActivity>? = null

    @After
    fun tearDown() {
        RewardedActivity.current?.let { activity -> activity.runOnUiThread { activity.finish() } }
        awaitValue(seconds = 5, message = "the previous ad is gone") { if (RewardedActivity.current == null) true else null }
        ShowSession.end()
        scenario?.close()
    }

    private fun watchOneAd(user: String, deviceChecks: Boolean): Recorder {
        val base = args.getString("adserver")
        val zone = args.getString("zone")
        assumeTrue("needs the real servers (instrumentation argument adserver)", base != null && zone != null)
        Adsorix.initialize(context, AdsorixConfig(baseUrl = base!!, allowInsecure = true, deviceChecks = deviceChecks))

        val loaded = CopyOnWriteArrayList<RewardedAd>()
        val failed = CopyOnWriteArrayList<AdsorixError>()
        RewardedAd.load(context, zone!!, user, object : RewardedAd.LoadCallback {
            override fun onLoaded(ad: RewardedAd) {
                loaded += ad
            }

            override fun onFailed(error: AdsorixError) {
                failed += error
            }
        })
        val ad = awaitValue(message = "the real ad server to answer") {
            failed.firstOrNull()?.let { throw AssertionError("the real ad server could not give an ad: $it ${it.cause}") }
            loaded.firstOrNull()
        }
        assertEquals(Reward("Coins", 50), ad.reward)

        val recorder = Recorder()
        scenario = ActivityScenario.launch(TestHostActivity::class.java)
        scenario!!.onActivity { host -> ad.show(host, recorder) }
        val player = awaitValue(message = "the player on the screen") { RewardedActivity.current }
        // The real player shows a button first (its click is also what lets the video play with sound).
        awaitValue(seconds = 30, message = "the start button of the real player") {
            val clicked = CopyOnWriteArrayList<String>()
            player.evaluate(
                "(function(){var b=document.getElementById('start');if(b&&!b.hidden){b.click();return 'clicked';}return 'wait';})()",
            ) { clicked += it.orEmpty() }
            Thread.sleep(300)
            if (clicked.contains("\"clicked\"")) true else null
        }
        awaitValue(seconds = 60, message = "the reward after the ad") { if (recorder.events.contains("reward:50:Coins")) true else null }
        player.evaluate("document.getElementById('close').click()")
        awaitValue(message = "the close") { if (recorder.events.contains("closed:true")) true else null }
        return recorder
    }

    @Test
    fun aRealDeviceReportGivesTheRewardToThePublisherServer() {
        val recorder = watchOneAd(args.getString("user") ?: "android-player", deviceChecks = false)
        assertEquals(listOf("reward:50:Coins", "closed:true"), recorder.events.toList())
    }

    @Test
    fun anEmulatorThatReportsItselfStillSeesTheRewardButThePublisherServerIsNotTold() {
        assumeTrue("needs a player id for this case", args.getString("userEmulated") != null)
        assertTrue("this suite must run on an emulator", DeviceIntegrity.looksLikeEmulator())
        val recorder = watchOneAd(args.getString("userEmulated")!!, deviceChecks = true)
        assertEquals(listOf("reward:50:Coins", "closed:true"), recorder.events.toList())
    }
}
