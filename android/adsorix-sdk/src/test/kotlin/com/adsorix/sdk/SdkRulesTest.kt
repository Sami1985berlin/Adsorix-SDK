package com.adsorix.sdk

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class UrlRulesTest {
    @Test
    fun acceptsHttpsAddresses() {
        assertTrue(UrlRules.baseUrlAllowed("https://ads.adsorix.com", false))
        assertTrue(UrlRules.baseUrlAllowed("https://ads.adsorix.com:8443/", false))
    }

    @Test
    fun refusesPlainHttpUnlessAskedForDevelopment() {
        assertFalse(UrlRules.baseUrlAllowed("http://ads.adsorix.com", false))
        assertTrue(UrlRules.baseUrlAllowed("http://10.0.2.2:4001", true))
    }

    @Test
    fun refusesWhatIsNotAnAddress() {
        for (bad in listOf("", "ads.adsorix.com", "ftp://ads.adsorix.com", "https://", "javascript:alert(1)", "file:///etc/passwd")) {
            assertFalse(bad, UrlRules.baseUrlAllowed(bad, true))
        }
    }

    @Test
    fun opensOnlyWebAddressesFromTheAd() {
        assertTrue(UrlRules.isWebAddress("https://advertiser.example/offer?x=1"))
        for (bad in listOf("intent://scan/#Intent;scheme=zxing;end", "javascript:alert(1)", "file:///sdcard/x", "market://details?id=a", "https://a b")) {
            assertFalse(bad, UrlRules.isWebAddress(bad))
        }
    }

    @Test
    fun comparesHostsNotPrefixes() {
        assertTrue(UrlRules.sameHost("https://ads.example/rewarded/frame?lang=en", "https://ads.example"))
        assertFalse(UrlRules.sameHost("https://ads.example.evil.com/", "https://ads.example"))
        assertFalse(UrlRules.sameHost("https://evil.com/ads.example", "https://ads.example"))
    }
}

class DeviceIntegrityTest {
    private fun emulator(fingerprint: String = "google/raven/raven:14/UQ1A.240205.002/11269751:user/release-keys", hardware: String = "raven") =
        DeviceIntegrity.emulatorBy(fingerprint, "Pixel 6 Pro", "Google", "google", "raven", "raven", hardware)

    @Test
    fun recognisesAStockEmulator() {
        assertTrue(emulator(fingerprint = "google/sdk_gphone64_x86_64/emu64xa:15/AE3A.240806.043/12960925:userdebug/dev-keys", hardware = "ranchu"))
        assertTrue(emulator(hardware = "goldfish"))
        assertTrue(DeviceIntegrity.emulatorBy("generic/x", "Android SDK built for x86", "Google", "generic", "generic_x86", "sdk", "ranchu"))
        assertTrue(DeviceIntegrity.emulatorBy("a/b", "Genymotion Phone", "Genymotion", "Android", "vbox86p", "vbox86p", "vbox86"))
    }

    @Test
    fun doesNotMistakeARealPhone() {
        assertFalse(emulator())
        assertFalse(DeviceIntegrity.emulatorBy("samsung/dm1qxxx/dm1q:14/UP1A/S911:user/release-keys", "SM-S911B", "samsung", "samsung", "dm1q", "dm1qxxx", "qcom"))
    }

    @Test
    fun recognisesARootedPhoneByTestKeysOrSuBinary() {
        assertTrue(DeviceIntegrity.rootedBy("release-keys,test-keys") { false })
        assertTrue(DeviceIntegrity.rootedBy("release-keys") { it == "/system/xbin/su" })
        assertFalse(DeviceIntegrity.rootedBy("release-keys") { false })
        // A file system that refuses to answer is not a sign of anything.
        assertFalse(DeviceIntegrity.rootedBy("release-keys") { throw SecurityException("no") })
    }
}

class ServeClientTest {
    private val config = AdsorixConfig(baseUrl = "https://ads.adsorix.com")
    private val client = ServeClient(config, "Mozilla/5.0 test")
    private val goodAd = """{"id":"r1","format":"video","placement":"rewarded","reward":{"name":"Coins","amount":50,"claim":"https://c/t/r/x","minSeconds":15}}"""

    @Test
    fun asksWithTheZoneTheAppAndThePlayer() {
        val body = JSONObject(client.body("ZONEKEY000000001", "com.example.game", "player-7"))
        assertEquals("ZONEKEY000000001", body.getString("zone"))
        assertEquals("com.example.game", body.getString("app"))
        assertEquals("player-7", body.getString("user"))
        assertFalse(body.has("uid"))
    }

    @Test
    fun sendsTheAdvertisingIdOnlyWithConsent() {
        val id = "38400000-8cf0-11bd-b23e-10b96e40000d"
        assertFalse(JSONObject(ServeClient(config.copy(advertisingId = id), "ua").body("z", "a", null)).has("uid"))
        val agreed = config.copy(advertisingId = id, consent = Consent(advertising = true))
        assertEquals(id, JSONObject(ServeClient(agreed, "ua").body("z", "a", null)).getString("uid"))
    }

    @Test
    fun neverSendsTheAdvertisingIdForAChildOrAnIdThatIsNotOne() {
        val id = "38400000-8cf0-11bd-b23e-10b96e40000d"
        val child = config.copy(advertisingId = id, consent = Consent(advertising = true, childDirected = true))
        val body = JSONObject(ServeClient(child, "ua").body("z", "a", null))
        assertFalse(body.has("uid"))
        assertTrue(body.getJSONObject("consent").getBoolean("child"))
        val odd = config.copy(advertisingId = "not an id!", consent = Consent(advertising = true))
        assertFalse(JSONObject(ServeClient(odd, "ua").body("z", "a", null)).has("uid"))
    }

    @Test
    fun passesTheConsentStringOn() {
        val withTc = config.copy(consent = Consent(gdprApplies = true, tcString = "CPxyz"))
        val consent = JSONObject(ServeClient(withTc, "ua").body("z", "a", null)).getJSONObject("consent")
        assertTrue(consent.getBoolean("gdpr"))
        assertEquals("CPxyz", consent.getString("tc"))
    }

    @Test
    fun readsARewardedAd() {
        val result = ServeClient.parse(goodAd) as ServeResult.Ad
        assertEquals(Reward("Coins", 50), result.reward)
        assertEquals(goodAd, result.json)
    }

    @Test
    fun doesNotShowAnAnswerThatIsNotARewardedAd() {
        assertTrue(ServeClient.parse("""{"id":"x","format":"banner"}""") is ServeResult.NoFill)
        assertTrue(ServeClient.parse("""{"reward":{"name":"Coins","amount":0,"claim":"u"}}""") is ServeResult.NoFill)
        assertTrue(ServeClient.parse("""{"reward":{"name":"","amount":5,"claim":"u"}}""") is ServeResult.NoFill)
        assertTrue(ServeClient.parse("""{"reward":{"name":"Coins","amount":5}}""") is ServeResult.NoFill)
    }

    @Test
    fun reportsAnAnswerItCannotRead() {
        val failure = ServeClient.parse("<html>") as ServeResult.Failure
        assertEquals(AdsorixError.Code.NETWORK, failure.error.code)
    }
}
