import XCTest
@testable import AdsorixSDK

final class UrlRulesTests: XCTestCase {
    func testAcceptsHttpsAddresses() {
        XCTAssertTrue(UrlRules.baseUrlAllowed("https://ads.adsorix.com", allowInsecure: false))
        XCTAssertTrue(UrlRules.baseUrlAllowed("https://ads.adsorix.com:8443/", allowInsecure: false))
    }

    func testRefusesPlainHttpUnlessAskedForDevelopment() {
        XCTAssertFalse(UrlRules.baseUrlAllowed("http://ads.adsorix.com", allowInsecure: false))
        XCTAssertTrue(UrlRules.baseUrlAllowed("http://localhost:4001", allowInsecure: true))
    }

    func testRefusesWhatIsNotAnAddress() {
        for bad in ["", "ads.adsorix.com", "ftp://ads.adsorix.com", "https://", "javascript:alert(1)", "file:///etc/passwd"] {
            XCTAssertFalse(UrlRules.baseUrlAllowed(bad, allowInsecure: true), bad)
        }
    }

    func testStoresTheAddressWithoutClosingSlash() {
        XCTAssertEqual(UrlRules.normalizedBase(" https://ads.adsorix.com/ "), "https://ads.adsorix.com")
    }

    func testOpensOnlyWebAddressesFromTheAd() {
        XCTAssertTrue(UrlRules.isWebAddress("https://advertiser.example/offer?x=1"))
        for bad in ["javascript:alert(1)", "file:///private/x", "itms-apps://apps.apple.com/app/id1", "tel:123", "https://a b"] {
            XCTAssertFalse(UrlRules.isWebAddress(bad), bad)
        }
    }

    func testComparesHostsNotPrefixes() {
        XCTAssertTrue(UrlRules.sameHost("https://ads.example/rewarded/frame?lang=en", "https://ads.example"))
        XCTAssertFalse(UrlRules.sameHost("https://ads.example.evil.com/", "https://ads.example"))
        XCTAssertFalse(UrlRules.sameHost("https://evil.com/ads.example", "https://ads.example"))
    }
}

final class ConfigRulesTests: XCTestCase {
    func testInitializeRefusesAnInsecureAddress() {
        XCTAssertThrowsError(try Adsorix.initialize(AdsorixConfig(baseUrl: "http://ads.adsorix.com"))) { error in
            XCTAssertEqual((error as? AdsorixError)?.code, .invalidConfig)
        }
    }

    func testInitializeKeepsTheConfigWithoutClosingSlash() throws {
        try Adsorix.initialize(AdsorixConfig(baseUrl: "https://ads.adsorix.com/", deviceChecks: false))
        let config = try Adsorix.config()
        XCTAssertEqual(config.baseUrl, "https://ads.adsorix.com")
        XCTAssertFalse(config.deviceChecks)
        try Adsorix.initialize()
    }

    func testDefaults() {
        let config = AdsorixConfig()
        XCTAssertEqual(config.baseUrl, "https://ads.adsorix.com")
        XCTAssertFalse(config.allowInsecure)
        XCTAssertTrue(config.deviceChecks)
        XCTAssertEqual(config.consent, Consent())
        XCTAssertNil(config.advertisingId)
        XCTAssertEqual(Adsorix.version, "0.2.0")
    }

    func testErrorCodesAreTheOnesAndroidHas() {
        let codes: [AdsorixError.Code] = [.invalidConfig, .noFill, .network, .expired, .notAvailable, .playerFailed]
        XCTAssertEqual(codes.map { $0.rawValue }, ["invalid_config", "no_fill", "network", "expired", "not_available", "player_failed"])
    }
}

final class ValidationTests: XCTestCase {
    func testAcceptsAZoneKeyOfSixteenAlphanumerics() {
        XCTAssertNil(RewardedAd.validate(zoneKey: "ZONEKEY000000001", userId: nil))
        XCTAssertNil(RewardedAd.validate(zoneKey: "abcdefghijklmnop", userId: "player-7"))
    }

    func testRefusesAZoneKeyOfTheWrongShape() {
        for bad in ["", "short", "ZONEKEY0000000011", "ZONEKEY00000000!", "ZONEKEY 00000001", "ZONEKEY000000001\n"] {
            XCTAssertEqual(RewardedAd.validate(zoneKey: bad, userId: nil)?.code, .invalidConfig, bad)
        }
    }

    func testAcceptsTheUserIdsTheServerAccepts() {
        for good in ["a", "player-7", "user_1.2:3@x-y", String(repeating: "a", count: 64)] {
            XCTAssertNil(RewardedAd.validate(zoneKey: "ZONEKEY000000001", userId: good), good)
        }
    }

    func testRefusesAUserIdOfTheWrongShape() {
        for bad in ["", "has space", "slash/", "emoji\u{1F600}", String(repeating: "a", count: 65)] {
            XCTAssertEqual(RewardedAd.validate(zoneKey: "ZONEKEY000000001", userId: bad)?.code, .invalidConfig, bad)
        }
    }

    func testABadZoneKeyIsRefusedOnTheMainThread() {
        // A bad zone key never reaches the network: the answer is invalidConfig, on the main thread, initialised or not.
        let done = expectation(description: "completion")
        RewardedAd.load(zoneKey: "bad", userId: nil) { result in
            XCTAssertTrue(Thread.isMainThread)
            if case .failure(let error) = result { XCTAssertEqual(error.code, .invalidConfig) } else { XCTFail("expected a failure") }
            done.fulfill()
        }
        wait(for: [done], timeout: 5)
    }
}

final class ExpiryTests: XCTestCase {
    func testAnAdIsGoodForTwentyFiveMinutes() {
        let loaded = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertFalse(RewardedAd.expired(loadedAt: loaded, now: loaded))
        XCTAssertFalse(RewardedAd.expired(loadedAt: loaded, now: loaded.addingTimeInterval(25 * 60)))
        XCTAssertTrue(RewardedAd.expired(loadedAt: loaded, now: loaded.addingTimeInterval(25 * 60 + 1)))
    }
}

final class ServeClientTests: XCTestCase {
    private let config = AdsorixConfig(baseUrl: "https://ads.adsorix.com")
    private let goodAd = #"{"id":"r1","format":"video","placement":"rewarded","reward":{"name":"Coins","amount":50,"claim":"https://c/t/r/x","minSeconds":15}}"#
    private let idfa = "38400000-8cf0-11bd-b23e-10b96e40000d"

    private func body(_ config: AdsorixConfig, user: String? = nil) -> [String: Any] {
        let data = ServeClient(config: config, userAgent: "ua").body(zone: "ZONEKEY000000001", app: "com.example.game", user: user)
        return (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any] ?? [:]
    }

    func testAsksWithTheZoneTheAppAndThePlayer() {
        let sent = body(config, user: "player-7")
        XCTAssertEqual(sent["zone"] as? String, "ZONEKEY000000001")
        XCTAssertEqual(sent["app"] as? String, "com.example.game")
        XCTAssertEqual(sent["user"] as? String, "player-7")
        XCTAssertNil(sent["uid"])
    }

    func testSendsTheAdvertisingIdOnlyWithConsent() {
        var withId = config
        withId.advertisingId = idfa
        XCTAssertNil(body(withId)["uid"])
        withId.consent = Consent(advertising: true)
        XCTAssertEqual(body(withId)["uid"] as? String, idfa)
    }

    func testNeverSendsTheAdvertisingIdForAChildOrAnIdThatIsNotOne() {
        var child = config
        child.advertisingId = idfa
        child.consent = Consent(childDirected: true, advertising: true)
        let sent = body(child)
        XCTAssertNil(sent["uid"])
        XCTAssertEqual((sent["consent"] as? [String: Any])?["child"] as? Bool, true)

        for odd in ["not an id!", "00000000-0000-0000-0000-000000000000", "short"] {
            var other = config
            other.advertisingId = odd
            other.consent = Consent(advertising: true)
            XCTAssertNil(body(other)["uid"], odd)
        }
    }

    func testPassesTheConsentStringOn() {
        var withTc = config
        withTc.consent = Consent(gdprApplies: true, tcString: "CPxyz")
        let consent = body(withTc)["consent"] as? [String: Any]
        XCTAssertEqual(consent?["gdpr"] as? Bool, true)
        XCTAssertEqual(consent?["tc"] as? String, "CPxyz")
    }

    func testReadsARewardedAd() {
        guard case .ad(let json, let reward) = ServeClient.parse(goodAd) else { return XCTFail("expected an ad") }
        XCTAssertEqual(reward, Reward(name: "Coins", amount: 50))
        XCTAssertEqual(json, goodAd)
    }

    func testDoesNotShowAnAnswerThatIsNotARewardedAd() {
        for text in [
            #"{"id":"x","format":"banner"}"#,
            #"{"reward":{"name":"Coins","amount":0,"claim":"u"}}"#,
            #"{"reward":{"name":"","amount":5,"claim":"u"}}"#,
            #"{"reward":{"name":"Coins","amount":5}}"#,
        ] {
            guard case .noFill = ServeClient.parse(text) else { return XCTFail("expected no fill for \(text)") }
        }
    }

    func testReportsAnAnswerItCannotRead() {
        for text in ["<html>", "[1,2]", ""] {
            guard case .failure(let error) = ServeClient.parse(text) else { return XCTFail("expected a failure for \(text)") }
            XCTAssertEqual(error.code, .network)
        }
    }

    func testMapsTheStatusOfTheAnswer() {
        guard case .ad = ServeClient.result(status: 200, data: Data(goodAd.utf8)) else { return XCTFail("200 should be an ad") }
        guard case .noFill = ServeClient.result(status: 204, data: Data()) else { return XCTFail("204 should be no fill") }
        guard case .failure(let error) = ServeClient.result(status: 500, data: Data()) else { return XCTFail("500 should fail") }
        XCTAssertEqual(error.code, .network)
    }

    func testTheUserAgentLooksLikeABrowserAndNamesTheSdk() {
        let agent = ServeClient.userAgent(systemVersion: "17.4.1")
        XCTAssertTrue(agent.hasPrefix("Mozilla/5.0 (iPhone; CPU iPhone OS 17_4_1 like Mac OS X)"))
        XCTAssertTrue(agent.hasSuffix("AdsorixSDK/0.2.0"))
    }
}

final class DeviceIntegrityTests: XCTestCase {
    func testRecognisesAJailbrokenPhoneByItsFilesOrByAWriteOutsideTheSandbox() {
        XCTAssertTrue(DeviceIntegrity.jailbrokenBy(exists: { $0 == "/Applications/Cydia.app" }, canWriteOutsideSandbox: { false }))
        XCTAssertTrue(DeviceIntegrity.jailbrokenBy(exists: { _ in false }, canWriteOutsideSandbox: { true }))
        XCTAssertFalse(DeviceIntegrity.jailbrokenBy(exists: { _ in false }, canWriteOutsideSandbox: { false }))
    }

    func testDevelopmentBuildsAreNeverFlaggedAsSideLoaded() {
        XCTAssertFalse(DeviceIntegrity.sideLoadedBy(debugBuild: true, hasProvisioningProfile: false, hasReceipt: false))
        XCTAssertFalse(DeviceIntegrity.sideLoadedBy(debugBuild: false, hasProvisioningProfile: true, hasReceipt: false))
    }

    func testAStoreBuildHasAReceipt() {
        XCTAssertFalse(DeviceIntegrity.sideLoadedBy(debugBuild: false, hasProvisioningProfile: false, hasReceipt: true))
        XCTAssertTrue(DeviceIntegrity.sideLoadedBy(debugBuild: false, hasProvisioningProfile: false, hasReceipt: false))
    }

    func testReportOnlyUsesTheLettersTheServerKnows() {
        XCTAssertTrue(DeviceIntegrity.report().allSatisfy { "eri".contains($0) })
    }
}

final class PlayerRulesTests: XCTestCase {
    private let base = "https://ads.example"

    private func verdict(_ url: String, subframe: Bool = false, chose: Bool = false) -> PlayerRules.Navigation {
        PlayerRules.navigation(to: url, base: base, isSubframe: subframe, visitorChose: chose)
    }

    func testStaysOnThePlayerPageOfTheAdServer() {
        XCTAssertEqual(verdict("https://ads.example/rewarded/frame?lang=de"), .allow)
        XCTAssertEqual(verdict("https://ads.example/other"), .block)
    }

    func testOpensALinkTheVisitorChoseInTheBrowser() {
        XCTAssertEqual(verdict("https://advertiser.example/offer", chose: true), .openInBrowser)
        // Only the same address counts as ours, not one that merely starts with it.
        XCTAssertEqual(verdict("https://ads.example.evil.com/rewarded/frame", chose: true), .openInBrowser)
    }

    func testDropsEveryOtherMoveAway() {
        XCTAssertEqual(verdict("https://advertiser.example/offer"), .block)
        XCTAssertEqual(verdict("javascript:alert(1)", chose: true), .block)
        XCTAssertEqual(verdict("itms-apps://apps.apple.com/app/id1", chose: true), .block)
    }

    func testPartsOfThePageAreNotJudgedAsMovesAway() {
        XCTAssertEqual(verdict("https://cdn.example/clip.mp4", subframe: true), .allow)
    }

    func testBuildsThePlayerAddressInTheVisitorsLanguage() {
        XCTAssertEqual(PlayerRules.playerUrl(base: base, preferredLanguages: ["de-DE", "en"]), "https://ads.example/rewarded/frame?lang=de")
        XCTAssertEqual(PlayerRules.playerUrl(base: base, preferredLanguages: []), "https://ads.example/rewarded/frame?lang=en")
        XCTAssertEqual(PlayerRules.playerUrl(base: base, preferredLanguages: ["&&"]), "https://ads.example/rewarded/frame?lang=en")
    }

    func testBuildsTheScriptThatStartsThePlayer() {
        let script = PlayerRules.playScript(adJson: "{\"a\":\"x\u{2028}y\"}", device: "er!")
        XCTAssertEqual(script, "window.adsorixPlay({\"a\":\"x\\u2028y\"},{\"device\":\"er\"})")
        XCTAssertEqual(PlayerRules.playScript(adJson: "{}", device: ""), "window.adsorixPlay({},{\"device\":\"\"})")
    }

    func testReadsOnlyTheEventsThePlayerSends() {
        XCTAssertEqual(PlayerRules.eventType(of: #"{"type":"reward","name":"Coins","amount":50}"#), "reward")
        XCTAssertEqual(PlayerRules.eventType(of: #"{"type":"close","earned":false}"#), "close")
        XCTAssertNil(PlayerRules.eventType(of: "nonsense"))
        XCTAssertNil(PlayerRules.eventType(of: "[]"))
    }

    func testTheBridgeOffersTheTwoFunctionsOfTheAndroidBridge() {
        XCTAssertTrue(PlayerRules.bridgeScript.contains("onEvent"))
        XCTAssertTrue(PlayerRules.bridgeScript.contains("openUrl"))
        XCTAssertTrue(PlayerRules.bridgeScript.contains("AdsorixNative"))
    }
}
