import Foundation

/// What the app tells the SDK once, when it starts (see `Adsorix.initialize`).
public struct AdsorixConfig: Equatable {
    /// Address of the Adsorix ad server. Must be https; plain http is only accepted with `allowInsecure` (development).
    public var baseUrl: String

    /// Accept an http `baseUrl`. Never switch this on in a released app.
    public var allowInsecure: Bool

    /// Tell the server whether this looks like a simulator, a jailbroken phone or a side-loaded app when a reward is claimed. The
    /// server does not give rewards for such claims. Switch off only for tests on a simulator.
    public var deviceChecks: Bool

    /// What the visitor agreed to. Without `Consent.advertising` no advertising identifier is ever sent.
    public var consent: Consent

    /// The advertising identifier (IDFA), if the app has it. It is only sent with `Consent.advertising`; the SDK itself never reads
    /// it. Pass it only after the visitor allowed tracking in the App Tracking Transparency prompt, which is the app's job.
    public var advertisingId: String?

    public init(
        baseUrl: String = "https://ads.adsorix.com",
        allowInsecure: Bool = false,
        deviceChecks: Bool = true,
        consent: Consent = Consent(),
        advertisingId: String? = nil
    ) {
        self.baseUrl = baseUrl
        self.allowInsecure = allowInsecure
        self.deviceChecks = deviceChecks
        self.consent = consent
        self.advertisingId = advertisingId
    }
}

/// The visitor's choices. `gdprApplies` and `tcString` are the IAB TCF values when the app has a consent platform; `childDirected`
/// must be true for an app aimed at children (nothing that recognises the visitor is used then).
public struct Consent: Equatable {
    public var gdprApplies: Bool?
    public var tcString: String?
    public var childDirected: Bool

    /// The visitor agreed to be recognised for advertising (this is what allows the advertising ID to be sent).
    public var advertising: Bool

    public init(gdprApplies: Bool? = nil, tcString: String? = nil, childDirected: Bool = false, advertising: Bool = false) {
        self.gdprApplies = gdprApplies
        self.tcString = tcString
        self.childDirected = childDirected
        self.advertising = advertising
    }
}

/// What a rewarded ad gives, as set for the placement in the Adsorix panel.
public struct Reward: Equatable {
    public let name: String
    public let amount: Int

    public init(name: String, amount: Int) {
        self.name = name
        self.amount = amount
    }
}

/// Why something did not work. `message` is for developers (logs), not for visitors.
public struct AdsorixError: Error, CustomStringConvertible {
    /// The raw values are the codes the Flutter plugin hands to Dart (the same as on Android, in lower case).
    public enum Code: String {
        /// The SDK was not initialised, or the zone or address is wrong.
        case invalidConfig = "invalid_config"

        /// There is no ad for this visitor right now (or a limit was reached). Try again later.
        case noFill = "no_fill"

        /// The ad server could not be reached or answered something unexpected.
        case network = "network"

        /// The ad was loaded too long ago; load a new one.
        case expired = "expired"

        /// The ad was shown already, or another ad is on the screen.
        case notAvailable = "not_available"

        /// The player could not be opened or failed to load.
        case playerFailed = "player_failed"
    }

    public let code: Code
    public let message: String
    public let underlying: Error?

    public init(_ code: Code, _ message: String, underlying: Error? = nil) {
        self.code = code
        self.message = message
        self.underlying = underlying
    }

    public var description: String { "AdsorixError(\(code.rawValue): \(message))" }
}

extension AdsorixError: LocalizedError {
    public var errorDescription: String? { message }
}
