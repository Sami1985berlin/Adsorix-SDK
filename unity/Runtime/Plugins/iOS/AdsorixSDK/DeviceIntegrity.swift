import Foundation

/// A short report on the device, sent with a reward claim: `e` = looks like a simulator, `r` = looks jailbroken, `i` = not installed
/// from a store (side-loaded). The server does not give rewards for claims that report a problem. It is a signal from an honest SDK,
/// not proof: it catches farms of simulators and cheap tools, and it is one of several checks on the server.
///
/// The letters are the ones Android sends. The iOS equivalents: `e` is the simulator build target; `r` is the usual jailbreak files
/// and a write outside the app's sandbox; `i` is the missing App Store receipt in a build that is not a development build.
enum DeviceIntegrity {
    static func report() -> String {
        var letters = ""
        if looksLikeSimulator { letters.append("e") }
        // A simulator shows the Mac's files and its own sandbox rules: the jailbreak checks would only mislead there.
        if !looksLikeSimulator && looksJailbroken() { letters.append("r") }
        if sideLoaded() { letters.append("i") }
        return letters
    }

    static var looksLikeSimulator: Bool {
        #if targetEnvironment(simulator)
        return true
        #else
        return false
        #endif
    }

    /// The rule for `i`, apart from the bundle so that it can be tested. Development builds are never flagged: the Android rule is "a
    /// debuggable build is never flagged", and on iOS a build being developed carries a provisioning profile (or is a debug build).
    /// Re-signed apps also carry a profile, so this finds apps with neither a profile nor a store receipt, not every side-loaded app.
    static func sideLoadedBy(debugBuild: Bool, hasProvisioningProfile: Bool, hasReceipt: Bool) -> Bool {
        if debugBuild || hasProvisioningProfile { return false }
        return !hasReceipt
    }

    static func sideLoaded() -> Bool {
        let bundle = Bundle.main
        // The App Store receipt of a store or TestFlight install; both are files in the bundle, so no network call is needed.
        let receipt = bundle.appStoreReceiptURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        let profile = bundle.path(forResource: "embedded", ofType: "mobileprovision") != nil
        return sideLoadedBy(debugBuild: isDebugBuild, hasProvisioningProfile: profile, hasReceipt: receipt)
    }

    /// True when the app was compiled with the DEBUG flag (the flag is set by the app's build configuration, not by this package).
    static var isDebugBuild: Bool {
        #if DEBUG
        return true
        #else
        return false
        #endif
    }

    private static let jailbreakPaths = [
        "/Applications/Cydia.app", "/Applications/Sileo.app", "/Applications/Zebra.app", "/Applications/blackra1n.app",
        "/Library/MobileSubstrate/MobileSubstrate.dylib", "/Library/MobileSubstrate/DynamicLibraries",
        "/private/var/lib/apt", "/private/var/lib/cydia", "/private/var/stash", "/var/cache/apt", "/var/lib/cydia",
        "/etc/apt", "/var/jb", "/usr/libexec/cydia", "/usr/sbin/frida-server",
    ]

    static func looksJailbroken() -> Bool {
        jailbrokenBy(exists: { FileManager.default.fileExists(atPath: $0) }, canWriteOutsideSandbox: canWriteOutsideSandbox)
    }

    /// The rules apart from the file system, so they can be tested on the development machine.
    static func jailbrokenBy(exists: (String) -> Bool, canWriteOutsideSandbox: () -> Bool) -> Bool {
        jailbreakPaths.contains(where: exists) || canWriteOutsideSandbox()
    }

    /// A sandboxed app cannot create files outside its container; a jailbroken phone often lets it.
    private static func canWriteOutsideSandbox() -> Bool {
        let path = "/private/adsorix-\(UUID().uuidString).txt"
        do {
            try "x".write(toFile: path, atomically: false, encoding: .utf8)
            try? FileManager.default.removeItem(atPath: path)
            return true
        } catch {
            return false
        }
    }
}
