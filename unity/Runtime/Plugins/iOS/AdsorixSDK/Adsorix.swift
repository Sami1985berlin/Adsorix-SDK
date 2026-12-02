import Foundation

/// Entry point. Call `initialize` once, for example when the app starts, then load and show ads with `RewardedAd`.
///
/// ```swift
/// try Adsorix.initialize(AdsorixConfig())
/// RewardedAd.load(zoneKey: "YOUR_ZONE_KEY", userId: "player-7") { result in ... }
/// ```
public enum Adsorix {
    public static let version = "0.2.0"

    private static let lock = NSLock()
    private static var current: AdsorixConfig?

    /// Sets up the SDK. The address must be https (or http with `AdsorixConfig.allowInsecure`); otherwise `invalidConfig` is thrown.
    public static func initialize(_ config: AdsorixConfig = AdsorixConfig()) throws {
        guard UrlRules.baseUrlAllowed(config.baseUrl, allowInsecure: config.allowInsecure) else {
            throw AdsorixError(.invalidConfig, "baseUrl must be an https address")
        }
        var stored = config
        stored.baseUrl = UrlRules.normalizedBase(config.baseUrl)
        lock.lock()
        current = stored
        lock.unlock()
    }

    static func config() throws -> AdsorixConfig {
        lock.lock()
        defer { lock.unlock() }
        guard let config = current else {
            throw AdsorixError(.invalidConfig, "Adsorix.initialize was not called")
        }
        return config
    }
}

/// The address rules, apart from UIKit so that they can be tested without a device.
enum UrlRules {
    static func baseUrlAllowed(_ url: String, allowInsecure: Bool) -> Bool {
        let lower = url.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.hasPrefix("https://") { return host(of: lower) != nil }
        return allowInsecure && lower.hasPrefix("http://") && host(of: lower) != nil
    }

    /// The address as it is stored: without spaces and without a closing slash.
    static func normalizedBase(_ url: String) -> String {
        var base = url.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        return base
    }

    static func host(of url: String) -> String? {
        guard let match = firstMatch("^https?://([^/:?#@]+)(:\\d{1,5})?(/.*)?\\z", in: url, options: []),
              let range = Range(match.range(at: 1), in: url) else { return nil }
        let host = String(url[range])
        return host.trimmingCharacters(in: .whitespaces).isEmpty ? nil : host
    }

    /// The visitor-chosen link of an ad (the "learn more" button) is only ever opened if it is a plain web address.
    static func isWebAddress(_ url: String) -> Bool {
        firstMatch("^https?://[^\\s]+\\z", in: url, options: [.caseInsensitive]) != nil
    }

    static func sameHost(_ a: String, _ b: String) -> Bool {
        guard let left = host(of: a.lowercased()) else { return false }
        return left == host(of: b.lowercased())
    }

    static func matches(_ pattern: String, _ text: String) -> Bool {
        firstMatch(pattern, in: text, options: []) != nil
    }

    private static func firstMatch(_ pattern: String, in text: String, options: NSRegularExpression.Options) -> NSTextCheckingResult? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        return regex.firstMatch(in: text, options: [], range: NSRange(location: 0, length: (text as NSString).length))
    }
}
