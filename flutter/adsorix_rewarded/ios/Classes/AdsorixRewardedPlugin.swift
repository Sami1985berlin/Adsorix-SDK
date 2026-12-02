import Flutter
import UIKit

/// Connects the Dart side to the Adsorix iOS SDK: `initialize`, `load` and `show` come in; `onReward`, `onClosed` and `onError`
/// go back (each with the id of the ad they are about). Same channel, methods and shapes as the Android plugin.
public class AdsorixRewardedPlugin: NSObject, FlutterPlugin {
    private let channel: FlutterMethodChannel
    private var ads: [String: RewardedAd] = [:]

    init(channel: FlutterMethodChannel) {
        self.channel = channel
        super.init()
    }

    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(name: "adsorix_rewarded", binaryMessenger: registrar.messenger())
        let instance = AdsorixRewardedPlugin(channel: channel)
        registrar.addMethodCallDelegate(instance, channel: channel)
    }

    public func detachFromEngine(for registrar: FlutterPluginRegistrar) {
        channel.setMethodCallHandler(nil)
        ads.removeAll()
    }

    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        switch call.method {
        case "initialize": initialize(call, result)
        case "load": load(call, result)
        case "show": show(call, result)
        default: result(FlutterMethodNotImplemented)
        }
    }

    private func initialize(_ call: FlutterMethodCall, _ result: FlutterResult) {
        let arguments = call.arguments as? [String: Any] ?? [:]
        let consent = arguments["consent"] as? [String: Any] ?? [:]
        let config = AdsorixConfig(
            baseUrl: arguments["baseUrl"] as? String ?? "https://ads.adsorix.com",
            allowInsecure: arguments["allowInsecure"] as? Bool ?? false,
            deviceChecks: arguments["deviceChecks"] as? Bool ?? true,
            consent: Consent(
                gdprApplies: consent["gdprApplies"] as? Bool,
                tcString: consent["tcString"] as? String,
                childDirected: consent["childDirected"] as? Bool ?? false,
                advertising: consent["advertising"] as? Bool ?? false
            ),
            advertisingId: arguments["advertisingId"] as? String
        )
        do {
            try Adsorix.initialize(config)
            result(nil)
        } catch let error as AdsorixError {
            result(FlutterError(code: "invalid_config", message: error.message, details: nil))
        } catch {
            result(FlutterError(code: "invalid_config", message: "\(error)", details: nil))
        }
    }

    private func load(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
        let arguments = call.arguments as? [String: Any] ?? [:]
        guard let zone = arguments["zone"] as? String else {
            result(FlutterError(code: "invalid_config", message: "zone is missing", details: nil))
            return
        }
        RewardedAd.load(zoneKey: zone, userId: arguments["user"] as? String) { [weak self] outcome in
            switch outcome {
            case .success(let ad):
                let id = UUID().uuidString
                self?.ads[id] = ad
                result(["id": id, "name": ad.reward.name, "amount": ad.reward.amount])
            case .failure(let error):
                result(FlutterError(code: error.code.rawValue, message: error.message, details: nil))
            }
        }
    }

    private func show(_ call: FlutterMethodCall, _ result: FlutterResult) {
        let arguments = call.arguments as? [String: Any] ?? [:]
        guard let id = arguments["id"] as? String, let ad = ads.removeValue(forKey: id) else {
            result(FlutterError(code: "not_available", message: "unknown or already shown ad", details: nil))
            return
        }
        guard let host = AdsorixRewardedPlugin.frontViewController() else {
            result(FlutterError(code: "player_failed", message: "no screen to show the ad over", details: nil))
            return
        }
        result(nil)
        ad.show(
            from: host,
            onUserEarnedReward: { [weak self] _ in
                self?.channel.invokeMethod("onReward", arguments: ["id": id])
            },
            onClosed: { [weak self] earned in
                self?.channel.invokeMethod("onClosed", arguments: ["id": id, "earned": earned])
            },
            onError: { [weak self] error in
                self?.channel.invokeMethod("onError", arguments: ["id": id, "code": error.code.rawValue, "message": error.message])
            }
        )
    }

    /// The screen of the app that is in front: the key window of the active scene, and whatever is presented over it.
    private static func frontViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        let window = scene?.windows.first { $0.isKeyWindow } ?? scene?.windows.first
        var top = window?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }
}
