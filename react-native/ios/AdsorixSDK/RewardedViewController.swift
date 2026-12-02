import Foundation
import UIKit
import WebKit

/// The rules of the player, apart from UIKit so that they can be tested without a device.
enum PlayerRules {
    enum Navigation: Equatable {
        case allow
        case block
        case openInBrowser
    }

    static let eventHandler = "adsorixEvent"
    static let openUrlHandler = "adsorixOpenUrl"

    /// The player never leaves the ad server's address. A page of another address is never loaded here: if the visitor chose the link
    /// it is opened in the visitor's browser, otherwise (a redirect, a script) it is dropped.
    static func navigation(to url: String, base: String, isSubframe: Bool, visitorChose: Bool) -> Navigation {
        if isSubframe { return .allow }
        let ours = UrlRules.sameHost(url, base)
        if ours { return path(of: url) == path(of: base + "/rewarded/frame") ? .allow : .block }
        return visitorChose && UrlRules.isWebAddress(url) ? .openInBrowser : .block
    }

    private static func path(of url: String) -> String? { URL(string: url)?.path }

    /// The address of the player: the ad server's page `/rewarded/frame`, in the visitor's language (the page knows English and German).
    static func playerUrl(base: String, preferredLanguages: [String]) -> String {
        let language = String((preferredLanguages.first ?? "en").prefix(2)).lowercased().filter { $0.isLetter && $0.isASCII }
        return "\(base)/rewarded/frame?lang=\(language.isEmpty ? "en" : language)"
    }

    /// The script that starts the player with the ad. The answer of the ad server is JSON, which is also a JavaScript value; two
    /// separator characters are the exception.
    static func playScript(adJson: String, device: String) -> String {
        let json = adJson.replacingOccurrences(of: "\u{2028}", with: "\\u2028").replacingOccurrences(of: "\u{2029}", with: "\\u2029")
        let letters = device.filter { "eri".contains($0) }
        return "window.adsorixPlay(\(json),{\"device\":\"\(letters)\"})"
    }

    /// Makes `window.AdsorixNative` (the two functions the player calls) out of the two message handlers of WebKit, before the page runs.
    /// The object cannot be replaced by the page.
    static let bridgeScript = """
    (function () {
      var handlers = window.webkit && window.webkit.messageHandlers;
      if (!handlers || !handlers.\(eventHandler) || !handlers.\(openUrlHandler)) return;
      Object.defineProperty(window, 'AdsorixNative', {
        value: Object.freeze({
          onEvent: function (json) { handlers.\(eventHandler).postMessage(String(json)); },
          openUrl: function (url) { handlers.\(openUrlHandler).postMessage(String(url)); }
        }),
        writable: false,
        configurable: false
      });
    })();
    """

    /// What the player may say: `reward` or `close`. Anything else, or anything that is not JSON, is nothing.
    static func eventType(of json: String) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: Data(json.utf8), options: []),
              let dict = object as? [String: Any] else { return nil }
        return dict["type"] as? String
    }
}

/// Plays the ad. The player is a web page of the ad server (`/rewarded/frame`) in a locked-down `WKWebView`: it may only talk to the
/// app through the two functions of the bridge, it may not leave the ad server's address, and a link the visitor chooses ("learn more")
/// is opened in the visitor's browser, never inside the player. It is shown full screen and cannot be swiped away: the player's own
/// close button ends it, and closing early forfeits the reward.
final class RewardedViewController: UIViewController, WKNavigationDelegate, WKScriptMessageHandler {
    private let ad: RewardedAd
    private let callbacks: ShowCallbacks
    private var webView: WKWebView?
    private var earned = false
    private var finished = false
    private var played = false
    private var idleTimerBefore: Bool?

    private static let background = UIColor(red: 11.0 / 255.0, green: 14.0 / 255.0, blue: 19.0 / 255.0, alpha: 1)

    init(ad: RewardedAd, callbacks: ShowCallbacks) {
        self.ad = ad
        self.callbacks = callbacks
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
        modalTransitionStyle = .crossDissolve
        // No swipe down to leave: the visitor leaves with the close button, so that the end is always reported once.
        isModalInPresentation = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("RewardedViewController is created by the SDK only")
    }

    override var prefersStatusBarHidden: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = RewardedViewController.background

        let configuration = WKWebViewConfiguration()
        // Nothing the player stores outlives it (the Android player switches DOM storage off for the same reason).
        configuration.websiteDataStore = WKWebsiteDataStore.nonPersistent()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false

        // The handlers hold their target weakly: the content controller would otherwise keep this screen alive.
        let proxy = WeakScriptHandler(self)
        let controller = configuration.userContentController
        controller.add(proxy, name: PlayerRules.eventHandler)
        controller.add(proxy, name: PlayerRules.openUrlHandler)
        controller.addUserScript(WKUserScript(source: PlayerRules.bridgeScript, injectionTime: .atDocumentStart, forMainFrameOnly: true))

        let web = WKWebView(frame: view.bounds, configuration: configuration)
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        web.navigationDelegate = self
        web.allowsLinkPreview = false
        web.allowsBackForwardNavigationGestures = false
        web.isOpaque = false
        web.backgroundColor = RewardedViewController.background
        web.scrollView.backgroundColor = RewardedViewController.background
        web.scrollView.bounces = false
        view.addSubview(web)
        webView = web

        guard let url = URL(string: PlayerRules.playerUrl(base: ad.config.baseUrl, preferredLanguages: Locale.preferredLanguages)) else {
            fail("the player address is wrong")
            return
        }
        web.load(URLRequest(url: url))
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // The screen stays on while an ad plays (Android: FLAG_KEEP_SCREEN_ON).
        if idleTimerBefore == nil { idleTimerBefore = UIApplication.shared.isIdleTimerDisabled }
        UIApplication.shared.isIdleTimerDisabled = true
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // The app took the player away (it dismissed it): the end is reported all the same.
        if isBeingDismissed || presentingViewController == nil { finish(error: nil) }
    }

    // MARK: Bridge

    /// What the player may tell the app. Only the player's own page (the main frame at the ad server's address) is heard.
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame,
              let source = message.frameInfo.request.url?.absoluteString,
              UrlRules.sameHost(source, ad.config.baseUrl),
              let body = message.body as? String else { return }
        switch message.name {
        case PlayerRules.eventHandler: handle(body)
        case PlayerRules.openUrlHandler: openExternal(body)
        default: break
        }
    }

    private func handle(_ json: String) {
        if finished { return }
        switch PlayerRules.eventType(of: json) {
        case "reward":
            if !earned {
                earned = true
                callbacks.onUserEarnedReward(ad.reward)
            }
        case "close":
            finish(error: nil)
        default:
            break
        }
    }

    private func openExternal(_ url: String) {
        guard UrlRules.isWebAddress(url), let target = URL(string: url) else { return }
        UIApplication.shared.open(target, options: [:], completionHandler: nil)
    }

    // MARK: Navigation

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard !played, let url = webView.url?.absoluteString, UrlRules.sameHost(url, ad.config.baseUrl) else { return }
        played = true
        let device = ad.config.deviceChecks ? DeviceIntegrity.report() : ""
        webView.evaluateJavaScript(PlayerRules.playScript(adJson: ad.adJson, device: device), completionHandler: nil)
    }

    // The player never leaves the ad server's address: other web pages are opened in the visitor's browser instead.
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
    ) {
        guard let url = navigationAction.request.url?.absoluteString else {
            decisionHandler(.cancel)
            return
        }
        // A link that opens a new window has no target frame: it is judged like the main frame.
        let isSubframe = navigationAction.targetFrame.map { !$0.isMainFrame } ?? false
        let verdict = PlayerRules.navigation(
            to: url,
            base: ad.config.baseUrl,
            isSubframe: isSubframe,
            visitorChose: navigationAction.navigationType == .linkActivated
        )
        switch verdict {
        case .allow:
            decisionHandler(.allow)
        case .block:
            decisionHandler(.cancel)
        case .openInBrowser:
            openExternal(url)
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        loadFailed(error)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        loadFailed(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        // The screen cannot be swiped away, so a dead player must never be left on it: after the reward the visitor just leaves.
        if earned { finish(error: nil) } else { fail("the player stopped working") }
    }

    private func loadFailed(_ error: Error) {
        let ns = error as NSError
        // A navigation that this screen cancelled itself is not a failure.
        if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled { return }
        if ns.domain == "WebKitErrorDomain" && ns.code == 102 { return }
        if !earned { fail("the player could not be loaded (\(ns.localizedDescription))") }
    }

    // MARK: End

    private func fail(_ message: String) {
        finish(error: AdsorixError(.playerFailed, message))
    }

    private func finish(error: AdsorixError?) {
        if finished { return }
        finished = true
        if let before = idleTimerBefore { UIApplication.shared.isIdleTimerDisabled = before }
        tearDown()
        // The next ad may be asked for from inside the callback, so the screen is no longer taken by then.
        ShowSession.end()
        let callbacks = self.callbacks
        let earned = self.earned
        let report = {
            if let error = error { callbacks.onError(error) } else { callbacks.onClosed(earned) }
        }
        if presentingViewController != nil && !isBeingDismissed {
            dismiss(animated: true, completion: report)
        } else {
            report()
        }
    }

    private func tearDown() {
        guard let web = webView else { return }
        web.stopLoading()
        web.navigationDelegate = nil
        let controller = web.configuration.userContentController
        controller.removeScriptMessageHandler(forName: PlayerRules.eventHandler)
        controller.removeScriptMessageHandler(forName: PlayerRules.openUrlHandler)
        controller.removeAllUserScripts()
        web.removeFromSuperview()
        webView = nil
    }

    deinit {
        // Safety net: an ad that vanished without being finished must not block the next one.
        if !finished { ShowSession.end() }
    }
}

/// Holds the screen weakly for WebKit's message handlers.
private final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    private weak var target: WKScriptMessageHandler?

    init(_ target: WKScriptMessageHandler) {
        self.target = target
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}
