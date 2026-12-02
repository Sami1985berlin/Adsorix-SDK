import Foundation
import UIKit

/// A rewarded ad: the visitor chooses to watch it and gets something in return.
///
/// ```swift
/// RewardedAd.load(zoneKey: "ZONE_KEY", userId: "player-7") { result in
///     guard case .success(let ad) = result else { return }
///     ad.show(from: viewController,
///             onUserEarnedReward: { reward in /* show it to the player */ },
///             onClosed: { earned in },
///             onError: { error in })
/// }
/// ```
///
/// `onUserEarnedReward` tells the app so that the visitor sees it. If the placement has a callback address, Adsorix also tells **your
/// server** with a signed call: that is the one to trust before giving anything of value.
public final class RewardedAd {
    /// What watching this ad gives.
    public let reward: Reward

    let adJson: String
    let config: AdsorixConfig
    private let loadedAt: Date
    private var shown = false

    init(adJson: String, reward: Reward, config: AdsorixConfig, loadedAt: Date) {
        self.adJson = adJson
        self.reward = reward
        self.config = config
        self.loadedAt = loadedAt
    }

    /// An ad can be used for 25 minutes after it was loaded (the links in it are good for 30).
    public var isExpired: Bool { RewardedAd.expired(loadedAt: loadedAt, now: Date()) }

    static let expiresAfter: TimeInterval = 25 * 60

    static func expired(loadedAt: Date, now: Date) -> Bool {
        now.timeIntervalSince(loadedAt) > expiresAfter
    }

    /// Opens the player over `presenter`. An ad can be shown once. Call it on the main thread; every callback comes on the main thread.
    ///
    /// - Parameters:
    ///   - onUserEarnedReward: The ad was watched; the visitor has earned `reward`. Called once, before the visitor closes the ad.
    ///   - onClosed: The ad is gone from the screen. `earned` says whether the reward was earned.
    ///   - onError: The ad could not be shown, or the player failed. `onClosed` is not called then.
    public func show(
        from presenter: UIViewController,
        onUserEarnedReward: @escaping (Reward) -> Void = { _ in },
        onClosed: @escaping (_ earned: Bool) -> Void = { _ in },
        onError: @escaping (AdsorixError) -> Void = { _ in }
    ) {
        guard Thread.isMainThread else {
            DispatchQueue.main.async {
                self.show(from: presenter, onUserEarnedReward: onUserEarnedReward, onClosed: onClosed, onError: onError)
            }
            return
        }
        if isExpired {
            onError(AdsorixError(.expired, "this ad was loaded too long ago, load a new one"))
            return
        }
        let callbacks = ShowCallbacks(onUserEarnedReward: onUserEarnedReward, onClosed: onClosed, onError: onError)
        if shown || !ShowSession.begin() {
            onError(AdsorixError(.notAvailable, "this ad was shown already, or another one is on the screen"))
            return
        }
        shown = true
        guard presenter.viewIfLoaded?.window != nil else {
            ShowSession.end()
            onError(AdsorixError(.playerFailed, "the player could not be opened: the presenting screen is not visible"))
            return
        }
        // Present from the front-most screen: UIKit ignores a request to present over a screen that is already presenting.
        var top = presenter
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        top.present(RewardedViewController(ad: self, callbacks: callbacks), animated: true)
    }

    private static let worker = DispatchQueue(label: "adsorix-load", qos: .userInitiated)

    /// Asks for an ad. `userId` is who is playing, in your own system: it comes back to your server with the reward, so it can say who
    /// to give it to (letters, digits and `_ . : @ -`, up to 64 characters). It is required when the placement calls your server.
    /// `completion` is called on the main thread.
    public static func load(zoneKey: String, userId: String? = nil, completion: @escaping (Result<RewardedAd, AdsorixError>) -> Void) {
        let config: AdsorixConfig
        do {
            config = try Adsorix.config()
        } catch {
            finish(.failure(error as? AdsorixError ?? AdsorixError(.invalidConfig, "Adsorix.initialize was not called")), completion)
            return
        }
        if let problem = validate(zoneKey: zoneKey, userId: userId) {
            finish(.failure(problem), completion)
            return
        }
        guard let app = Bundle.main.bundleIdentifier, !app.isEmpty else {
            finish(.failure(AdsorixError(.invalidConfig, "the app has no bundle identifier")), completion)
            return
        }
        let agent = ServeClient.userAgent(systemVersion: UIDevice.current.systemVersion)
        worker.async {
            ServeClient(config: config, userAgent: agent).fetch(zone: zoneKey, app: app, user: userId) { result in
                switch result {
                case .ad(let json, let reward):
                    finish(.success(RewardedAd(adJson: json, reward: reward, config: config, loadedAt: Date())), completion)
                case .noFill:
                    finish(.failure(AdsorixError(.noFill, "there is no ad for now")), completion)
                case .failure(let error):
                    finish(.failure(error), completion)
                }
            }
        }
    }

    /// The same as `load(zoneKey:userId:completion:)` for code that uses async/await.
    @available(iOS 13.0, *)
    public static func load(zoneKey: String, userId: String? = nil) async throws -> RewardedAd {
        try await withCheckedThrowingContinuation { continuation in
            load(zoneKey: zoneKey, userId: userId) { result in
                switch result {
                case .success(let ad): continuation.resume(returning: ad)
                case .failure(let error): continuation.resume(throwing: error)
                }
            }
        }
    }

    /// The shape of the zone key and the user id; `nil` when both are fine.
    static func validate(zoneKey: String, userId: String?) -> AdsorixError? {
        let zoneFine = UrlRules.matches("^[0-9A-Za-z]{16}\\z", zoneKey)
        let userFine = userId.map { UrlRules.matches("^[A-Za-z0-9_.:@-]{1,64}\\z", $0) } ?? true
        return zoneFine && userFine ? nil : AdsorixError(.invalidConfig, "the zone key or the user id has the wrong shape")
    }

    /// Whatever goes wrong, the app hears about it on the main thread: a silent failure would leave it waiting for ever.
    private static func finish(_ result: Result<RewardedAd, AdsorixError>, _ completion: @escaping (Result<RewardedAd, AdsorixError>) -> Void) {
        if Thread.isMainThread {
            completion(result)
        } else {
            DispatchQueue.main.async { completion(result) }
        }
    }
}

/// What the app wants to hear while an ad is on the screen.
final class ShowCallbacks {
    let onUserEarnedReward: (Reward) -> Void
    let onClosed: (Bool) -> Void
    let onError: (AdsorixError) -> Void

    init(onUserEarnedReward: @escaping (Reward) -> Void, onClosed: @escaping (Bool) -> Void, onError: @escaping (AdsorixError) -> Void) {
        self.onUserEarnedReward = onUserEarnedReward
        self.onClosed = onClosed
        self.onError = onError
    }
}

/// The rule that only one ad is on the screen at a time.
enum ShowSession {
    private static let lock = NSLock()
    private static var active = false

    static func begin() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if active { return false }
        active = true
        return true
    }

    static func end() {
        lock.lock()
        active = false
        lock.unlock()
    }
}
