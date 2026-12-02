package com.adsorix.sdk

import android.app.Activity
import android.os.Bundle
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

/** The screen the tests show ads over. */
class TestHostActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(android.widget.TextView(this).apply { text = "host" })
    }
}

/** Waits for something that happens on another thread, and fails with a clear message when it does not. */
fun <T> awaitValue(seconds: Long = 15, message: String, read: () -> T?): T {
    val end = System.nanoTime() + TimeUnit.SECONDS.toNanos(seconds)
    while (System.nanoTime() < end) {
        read()?.let { return it }
        Thread.sleep(50)
    }
    throw AssertionError("timed out after ${seconds}s waiting for: $message")
}

/** Records everything a rewarded ad tells the app, in order. */
class Recorder : RewardedAd.ShowCallback {
    val events = CopyOnWriteArrayList<String>()
    val errors = CopyOnWriteArrayList<AdsorixError>()
    override fun onUserEarnedReward(reward: Reward) {
        events += "reward:${reward.amount}:${reward.name}"
    }

    override fun onClosed(earned: Boolean) {
        events += "closed:$earned"
    }

    override fun onError(error: AdsorixError) {
        errors += error
        events += "error:${error.code}"
    }
}

class RewardedAdInstrumentedTest {
    private val context get() = InstrumentationRegistry.getInstrumentation().targetContext
    private lateinit var server: StubAdServer
    private var scenario: ActivityScenario<TestHostActivity>? = null

    @Before
    fun setUp() {
        server = StubAdServer()
        server.serve = { StubAnswer(200, "application/json", StubAdServer.rewardedAd()) }
        configure()
    }

    @After
    fun tearDown() {
        RewardedActivity.current?.let { activity -> activity.runOnUiThread { activity.finish() } }
        awaitValue(seconds = 5, message = "the previous ad is gone") { if (RewardedActivity.current == null) true else null }
        ShowSession.end()
        scenario?.close()
        server.close()
    }

    private fun configure(deviceChecks: Boolean = true) {
        Adsorix.initialize(context, AdsorixConfig(baseUrl = server.baseUrl, allowInsecure = true, deviceChecks = deviceChecks))
    }

    private fun load(zone: String = "ZONEKEY000000001", user: String? = "player-7"): RewardedAd {
        val loaded = CopyOnWriteArrayList<RewardedAd>()
        val failed = CopyOnWriteArrayList<AdsorixError>()
        RewardedAd.load(context, zone, user, object : RewardedAd.LoadCallback {
            override fun onLoaded(ad: RewardedAd) {
                loaded += ad
            }

            override fun onFailed(error: AdsorixError) {
                failed += error
            }
        })
        return awaitValue(message = "the ad to load") {
            failed.firstOrNull()?.let { throw AssertionError("the ad could not be loaded: $it ${it.cause}") }
            loaded.firstOrNull()
        }
    }

    private fun loadFailure(zone: String = "ZONEKEY000000001", user: String? = "player-7"): AdsorixError {
        val failed = CopyOnWriteArrayList<AdsorixError>()
        RewardedAd.load(context, zone, user, object : RewardedAd.LoadCallback {
            override fun onLoaded(ad: RewardedAd) = Unit
            override fun onFailed(error: AdsorixError) {
                failed += error
            }
        })
        return awaitValue(message = "the load to fail") { failed.firstOrNull() }
    }

    private fun show(ad: RewardedAd, recorder: Recorder) {
        val opened = CountDownLatch(1)
        scenario = ActivityScenario.launch(TestHostActivity::class.java)
        scenario!!.onActivity { host ->
            ad.show(host, recorder)
            opened.countDown()
        }
        assertTrue(opened.await(5, TimeUnit.SECONDS))
    }

    private fun player(): RewardedActivity = awaitValue(message = "the player on the screen") { RewardedActivity.current }

    @Test
    fun asksTheAdServerLikeABrowserWithTheZoneTheAppAndThePlayer() {
        val ad = load()
        assertEquals(Reward("Coins", 50), ad.reward)
        val request = server.requests.single { it.path == "/v1/serve" }
        assertEquals("POST", request.method)
        assertTrue(request.headers["user-agent"]!!.startsWith("Mozilla/5.0"))
        assertTrue(request.headers["user-agent"]!!.contains("AdsorixSDK/${Adsorix.VERSION}"))
        assertEquals("application/json", request.headers["content-type"])
        val body = JSONObject(request.body)
        assertEquals("ZONEKEY000000001", body.getString("zone"))
        assertEquals(context.packageName, body.getString("app"))
        assertEquals("player-7", body.getString("user"))
        assertFalse(body.has("uid"))
    }

    @Test
    fun saysWhyThereIsNoAd() {
        server.serve = { StubAnswer(204) }
        assertEquals(AdsorixError.Code.NO_FILL, loadFailure().code)
        server.serve = { StubAnswer(500) }
        assertEquals(AdsorixError.Code.NETWORK, loadFailure().code)
        server.serve = { StubAnswer(200, "application/json", """{"format":"banner"}""") }
        assertEquals(AdsorixError.Code.NO_FILL, loadFailure().code)
        server.serve = { StubAnswer(200, "text/html", "<html>") }
        assertEquals(AdsorixError.Code.NETWORK, loadFailure().code)
        Adsorix.initialize(context, AdsorixConfig(baseUrl = "http://127.0.0.1:1", allowInsecure = true))
        assertEquals(AdsorixError.Code.NETWORK, loadFailure().code)
    }

    @Test
    fun refusesAZoneOrAUserThatCannotBeRight() {
        assertEquals(AdsorixError.Code.INVALID_CONFIG, loadFailure(zone = "short").code)
        assertEquals(AdsorixError.Code.INVALID_CONFIG, loadFailure(user = "has space").code)
        assertEquals(AdsorixError.Code.INVALID_CONFIG, loadFailure(user = "x".repeat(65)).code)
        assertTrue(server.requests.none { it.path == "/v1/serve" })
    }

    @Test
    fun playsTheAdTellsTheAppOnceAndReportsTheClose() {
        val recorder = Recorder()
        show(load(), recorder)
        val seen = awaitValue(message = "the player to receive the ad") { server.recorded().firstOrNull() }
        assertTrue(seen, seen.contains("id=ad-1") && seen.contains("amount=50"))
        awaitValue(message = "the reward") { if (recorder.events.contains("reward:50:Coins")) true else null }
        player().evaluate("finish()")
        awaitValue(message = "the close") { if (recorder.events.contains("closed:true")) true else null }
        assertEquals(listOf("reward:50:Coins", "closed:true"), recorder.events.toList())
        awaitValue(message = "the player to go") { if (RewardedActivity.current == null) true else null }
    }

    @Test
    fun reportsWhatKindOfDeviceThisIsWithTheClaim() {
        val recorder = Recorder()
        show(load(), recorder)
        val seen = awaitValue(message = "the player to receive the ad") { server.recorded().firstOrNull() }
        val device = Regex("device=([^&]*)").find(seen)!!.groupValues[1]
        // This runs on an emulator: the report must say so; on a real phone it is empty.
        assertEquals(DeviceIntegrity.looksLikeEmulator(), device.contains('e'))
        assertEquals(DeviceIntegrity.report(context), device)
    }

    @Test
    fun staysSilentAboutTheDeviceWhenTheAppSwitchesTheChecksOff() {
        configure(deviceChecks = false)
        show(load(), Recorder())
        val seen = awaitValue(message = "the player to receive the ad") { server.recorded().firstOrNull() }
        assertEquals("device=", Regex("device=[^&]*").find(seen)!!.value)
    }

    @Test
    fun leavingBeforeTheEndGivesNoReward() {
        server.autoReward = false
        val recorder = Recorder()
        show(load(), recorder)
        awaitValue(message = "the player to receive the ad") { server.recorded().firstOrNull() }
        val activity = player()
        activity.runOnUiThread { @Suppress("DEPRECATION") activity.onBackPressed() }
        awaitValue(message = "the close") { if (recorder.events.contains("closed:false")) true else null }
        assertEquals(listOf("closed:false"), recorder.events.toList())
    }

    @Test
    fun anAdIsShownOnceAndOnlyOneAtATime() {
        server.autoReward = false
        val ad = load()
        val second = load() // loading waits for the main thread, so it cannot be done inside onActivity
        val first = Recorder()
        show(ad, first)
        player()
        val again = Recorder()
        scenario!!.onActivity { host -> ad.show(host, again) }
        assertEquals(AdsorixError.Code.NOT_AVAILABLE, again.errors.single().code)
        val other = Recorder()
        scenario!!.onActivity { host -> second.show(host, other) }
        awaitValue(message = "the refusal") { other.errors.firstOrNull() }
        assertEquals(AdsorixError.Code.NOT_AVAILABLE, other.errors.single().code)
        assertTrue(first.events.isEmpty())
    }

    @Test
    fun refusesAnAdThatWasLoadedTooLongAgo() {
        val fresh = load()
        val stale = RewardedAd(fresh.adJson, fresh.reward, fresh.config, System.currentTimeMillis() - RewardedAd.EXPIRES_AFTER_MILLIS - 1000)
        assertTrue(stale.isExpired)
        val recorder = Recorder()
        scenario = ActivityScenario.launch(TestHostActivity::class.java)
        scenario!!.onActivity { host -> stale.show(host, recorder) }
        assertEquals(AdsorixError.Code.EXPIRED, recorder.errors.single().code)
        assertNull(RewardedActivity.current)
    }

    @Test
    fun ignoresWhatThePlayerCannotBeTrustedWith() {
        server.autoReward = false
        val recorder = Recorder()
        show(load(), recorder)
        awaitValue(message = "the player to receive the ad") { server.recorded().firstOrNull() }
        player().evaluate("hostile()")
        Thread.sleep(500)
        // Unreadable messages, unknown kinds and links that are not web addresses change nothing: no reward, no close, still playing.
        assertTrue(recorder.events.isEmpty())
        assertNotNull(RewardedActivity.current)
    }

    @Test
    fun keepsThePlayerOnTheAdServer() {
        server.autoReward = false
        show(load(), Recorder())
        awaitValue(message = "the player to receive the ad") { server.recorded().firstOrNull() }
        val activity = player()
        for (target in listOf("${server.baseUrl}/elsewhere", "https://evil.example/phish")) {
            activity.evaluate("location.href = '$target'")
            Thread.sleep(600)
        }
        val url = CopyOnWriteArrayList<String>()
        activity.evaluate("location.pathname") { url += it.orEmpty() }
        assertEquals("\"/rewarded/frame\"", awaitValue(message = "the address") { url.firstOrNull() })
        assertTrue(server.requests.none { it.path.startsWith("/elsewhere") })
    }
}
