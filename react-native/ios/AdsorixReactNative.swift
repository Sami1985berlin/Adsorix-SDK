import Foundation
import React
import UIKit

/// Connects the JavaScript side to the Adsorix iOS SDK: `initialize`, `load` and `show` come in as promises; `adsorixReward`,
/// `adsorixClosed` and `adsorixError` go back as events (each with the id of the ad they are about).
///
/// Everything runs on the main queue: the SDK shows its player with UIKit, and one queue keeps the table of loaded ads simple.
@objc(AdsorixReactNative)
final class AdsorixReactNative: RCTEventEmitter {
    private var ads: [String: RewardedAd] = [:]
    private var hasListeners = false

    override static func requiresMainQueueSetup() -> Bool { true }

    @objc var methodQueue: DispatchQueue { DispatchQueue.main }

    override func supportedEvents() -> [String]! { ["adsorixReward", "adsorixClosed", "adsorixError"] }

    override func startObserving() { hasListeners = true }

    override func stopObserving() { hasListeners = false }

    @objc(initialize:resolver:rejecter:)
    func initialize(
        _ config: NSDictionary,
        resolver resolve: @escaping RCTPromiseResolveBlock,
        rejecter reject: @escaping RCTPromiseRejectBlock
    ) {
        let consent = config["consent"] as? [String: Any] ?? [:]
        let sdkConsent = Consent(
            gdprApplies: consent["gdprApplies"] as? Bool,
            tcString: consent["tcString"] as? String,
            childDirected: consent["childDirected"] as? Bool ?? false,
            advertising: consent["advertising"] as? Bool ?? false
        )
        let sdkConfig = AdsorixConfig(
            baseUrl: config["baseUrl"] as? String ?? "https://ads.adsorix.com",
            allowInsecure: config["allowInsecure"] as? Bool ?? false,
            deviceChecks: config["deviceChecks"] as? Bool ?? true,
            consent: sdkConsent,
            advertisingId: config["advertisingId"] as? String
        )
        do {
            try Adsorix.initialize(sdkConfig)
            resolve(nil)
        } catch let error as AdsorixError {
            reject(Self.codeName(error.code), error.message, error)
        } catch {
            reject("INVALID_CONFIG", error.localizedDescription, error)
        }
    }

    @objc(load:userId:resolver:rejecter:)
    func load(
        _ zoneKey: String,
        userId: String?,
        resolver resolve: @escaping RCTPromiseResolveBlock,
        rejecter reject: @escaping RCTPromiseRejectBlock
    ) {
        // An ad that was loaded and never shown is useless after 25 minutes: do not keep it.
        ads = ads.filter { !$0.value.isExpired }
        RewardedAd.load(zoneKey: zoneKey, userId: userId) { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .success(let ad):
                    let id = UUID().uuidString
                    self?.ads[id] = ad
                    resolve(["id": id, "name": ad.reward.name, "amount": ad.reward.amount])
                case .failure(let error):
                    reject(Self.codeName(error.code), error.message, error)
                }
            }
        }
    }

    @objc(show:resolver:rejecter:)
    func show(
        _ adId: String,
        resolver resolve: @escaping RCTPromiseResolveBlock,
        rejecter reject: @escaping RCTPromiseRejectBlock
    ) {
        guard let ad = ads.removeValue(forKey: adId) else {
            reject("NOT_AVAILABLE", "unknown or already shown ad", nil)
            return
        }
        guard let host = Self.topViewController() else {
            reject("PLAYER_FAILED", "no view controller to show the ad over", nil)
            return
        }
        resolve(nil)
        ad.show(
            from: host,
            onUserEarnedReward: { [weak self] _ in
                self?.emit("adsorixReward", ["id": adId])
            },
            onClosed: { [weak self] earned in
                self?.emit("adsorixClosed", ["id": adId, "earned": earned])
            },
            onError: { [weak self] error in
                self?.emit("adsorixError", ["id": adId, "code": Self.codeName(error.code), "message": error.message])
            }
        )
    }

    private func emit(_ name: String, _ body: [String: Any]) {
        guard hasListeners else { return }
        sendEvent(withName: name, body: body)
    }

    /// The names the JavaScript side knows, the same as in the Android SDK: the SDK's raw values (`not_available`) in upper case.
    private static func codeName(_ code: AdsorixError.Code) -> String {
        code.rawValue.uppercased()
    }

    /// The screen the visitor is on: the player opens over whatever is presented there.
    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap { $0.windows }
        var top = (windows.first(where: { $0.isKeyWindow }) ?? windows.first)?.rootViewController
        while let presented = top?.presentedViewController {
            top = presented
        }
        return top
    }
}
