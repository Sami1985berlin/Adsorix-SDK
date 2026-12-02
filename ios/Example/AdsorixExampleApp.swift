import AdsorixSDK
import SwiftUI
import UIKit

// A whole sample in one file: add it to a new SwiftUI app target that depends on the AdsorixSDK package.
// Use the test zone key of a rewarded placement from the Adsorix panel in place of the one below.

@main
struct AdsorixExampleApp: App {
    init() {
        // Once, when the app starts. For a local ad server use AdsorixConfig(baseUrl: "http://localhost:4001", allowInsecure: true).
        do {
            try Adsorix.initialize(AdsorixConfig())
        } catch {
            print("Adsorix is not set up: \(error)")
        }
    }

    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

struct ContentView: View {
    @State private var status = "Tap the button to load an ad."
    @State private var coins = 0
    @State private var busy = false

    var body: some View {
        VStack(spacing: 16) {
            Text("Coins: \(coins)").font(.title)
            Text(status).multilineTextAlignment(.center)
            Button("Watch an ad for coins") { loadAndShow() }
                .disabled(busy)
        }
        .padding()
    }

    private func loadAndShow() {
        guard let presenter = Self.topViewController() else {
            status = "There is no screen to show the ad over."
            return
        }
        busy = true
        status = "Loading..."
        RewardedAd.load(zoneKey: "YOURZONEKEY00000", userId: "player-7") { result in
            switch result {
            case .failure(let error):
                busy = false
                status = "No ad: \(error.code.rawValue)"
            case .success(let ad):
                status = "Showing..."
                ad.show(
                    from: presenter,
                    onUserEarnedReward: { reward in
                        // Show it to the player at once. Give anything of value only when your server has the signed call.
                        coins += reward.amount
                        status = "Earned \(reward.amount) \(reward.name)."
                    },
                    onClosed: { earned in
                        busy = false
                        if !earned { status = "The ad was closed early: no reward." }
                    },
                    onError: { error in
                        busy = false
                        status = "Could not show the ad: \(error.code.rawValue)"
                    }
                )
            }
        }
    }

    /// The screen the ad is shown over.
    private static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }
}
