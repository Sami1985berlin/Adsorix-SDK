// Connects Unity (through AdsorixUnityBridge.mm) to the Adsorix Swift SDK, whose sources are copied next to this file into
// Plugins/iOS/AdsorixSDK/ and compile into the same module, so there is no `import AdsorixSDK` here.
//
// Everything that touches the Swift SDK is in the three `sdk...` functions at the bottom, written against the same names as the Android
// SDK: Adsorix.initialize(_:), AdsorixConfig, Consent, Reward, RewardedAd.load(zoneKey:userId:completion:) with Result, and
// ad.show(from:onUserEarnedReward:onClosed:onError:), AdsorixError with `code` (invalidConfig, noFill, network, expired, notAvailable,
// playerFailed) and `message`. If the iOS SDK spells one of them differently, change it there and nowhere else.
//
// Answers go back to Unity as small JSON texts through `emitter` (set by the .mm file, which calls UnitySendMessage), always on the main
// thread. The request id comes from the C# side and names the ad on both sides.

import Foundation
import UIKit

@objc(AdsorixUnityBridge)
public final class AdsorixUnityBridge: NSObject {
    private static var emitter: ((String) -> Void)?
    private static var ads: [String: RewardedAd] = [:]

    @objc(setEmitter:)
    public static func setEmitter(_ block: @escaping (String) -> Void) {
        emitter = block
    }

    /// `json` is the ConfigMessage of IosBackend.cs. Returns false when the SDK refuses the configuration.
    @objc(initializeWithJson:)
    public static func configure(json: String) -> Bool {
        guard let data = json.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else { return false }

        func text(_ key: String) -> String? {
            guard let value = object[key] as? String, !value.isEmpty else { return nil }
            return value
        }
        let gdpr = (object["gdpr"] as? Int) ?? -1
        return sdkInitialize(
            baseUrl: text("baseUrl") ?? "https://ads.adsorix.com",
            allowInsecure: (object["allowInsecure"] as? Bool) ?? false,
            deviceChecks: (object["deviceChecks"] as? Bool) ?? true,
            gdprApplies: gdpr < 0 ? nil : gdpr == 1,
            tcString: text("tcString"),
            childDirected: (object["childDirected"] as? Bool) ?? false,
            advertising: (object["advertising"] as? Bool) ?? false,
            advertisingId: text("advertisingId")
        )
    }

    @objc(loadWithId:zoneKey:userId:)
    public static func load(id: String, zoneKey: String, userId: String?) {
        sdkLoad(zoneKey: zoneKey, userId: userId) { result in
            DispatchQueue.main.async {
                switch result {
                case .success(let ad):
                    ads[id] = ad
                    send(["kind": "loaded", "id": id, "name": ad.reward.name, "amount": ad.reward.amount])
                case .failure(let error):
                    send(errorEvent("failed", id, error))
                }
            }
        }
    }

    @objc(showWithId:)
    public static func show(id: String) {
        // An ad can be shown once: take it out of the table either way.
        guard let ad = ads.removeValue(forKey: id) else {
            send(["kind": "error", "id": id, "code": "NOT_AVAILABLE", "message": "unknown or already shown ad"])
            return
        }
        guard let presenter = topViewController() else {
            send(["kind": "error", "id": id, "code": "PLAYER_FAILED", "message": "no view controller to show the ad over"])
            return
        }
        sdkShow(
            ad,
            from: presenter,
            onEarned: { DispatchQueue.main.async { send(["kind": "reward", "id": id]) } },
            onClosed: { earned in DispatchQueue.main.async { send(["kind": "closed", "id": id, "earned": earned]) } },
            onError: { error in DispatchQueue.main.async { send(errorEvent("error", id, error)) } }
        )
    }

    // MARK: - Messages to Unity

    private static func send(_ event: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: event),
              let json = String(data: data, encoding: .utf8)
        else { return }
        emitter?(json)
    }

    private static func errorEvent(_ kind: String, _ id: String, _ error: AdsorixError) -> [String: Any] {
        ["kind": kind, "id": id, "code": codeName(error.code), "message": error.message]
    }

    private static func codeName(_ code: AdsorixError.Code) -> String {
        switch code {
        case .invalidConfig: return "INVALID_CONFIG"
        case .noFill: return "NO_FILL"
        case .network: return "NETWORK"
        case .expired: return "EXPIRED"
        case .notAvailable: return "NOT_AVAILABLE"
        case .playerFailed: return "PLAYER_FAILED"
        }
    }

    /// The view controller on top of Unity's, so that the player covers whatever is showing now.
    private static func topViewController() -> UIViewController? {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
        var top = (windows.first { $0.isKeyWindow } ?? windows.first)?.rootViewController
        while let next = top?.presentedViewController {
            top = next
        }
        return top
    }

    // MARK: - The Swift SDK (the only place that names it)

    private static func sdkInitialize(
        baseUrl: String,
        allowInsecure: Bool,
        deviceChecks: Bool,
        gdprApplies: Bool?,
        tcString: String?,
        childDirected: Bool,
        advertising: Bool,
        advertisingId: String?
    ) -> Bool {
        let consent = Consent(gdprApplies: gdprApplies, tcString: tcString, childDirected: childDirected, advertising: advertising)
        let config = AdsorixConfig(
            baseUrl: baseUrl,
            allowInsecure: allowInsecure,
            deviceChecks: deviceChecks,
            consent: consent,
            advertisingId: advertisingId
        )
        do {
            try Adsorix.initialize(config)
            return true
        } catch {
            return false
        }
    }

    private static func sdkLoad(zoneKey: String, userId: String?, completion: @escaping (Result<RewardedAd, AdsorixError>) -> Void) {
        RewardedAd.load(zoneKey: zoneKey, userId: userId, completion: completion)
    }

    private static func sdkShow(
        _ ad: RewardedAd,
        from presenter: UIViewController,
        onEarned: @escaping () -> Void,
        onClosed: @escaping (Bool) -> Void,
        onError: @escaping (AdsorixError) -> Void
    ) {
        ad.show(from: presenter, onUserEarnedReward: { _ in onEarned() }, onClosed: onClosed, onError: onError)
    }
}
