import Foundation

/// What the ad server answered to a request for an ad.
enum ServeResult {
    /// An ad: `json` is the answer as the player wants it, `reward` what it gives.
    case ad(json: String, reward: Reward)
    case noFill
    case failure(AdsorixError)
}

/// Asks the ad server for a rewarded ad: `POST {baseUrl}/v1/serve` with the zone, this app's bundle identifier, who is watching and
/// what the visitor agreed to. The answer comes back on a background queue.
final class ServeClient {
    private let config: AdsorixConfig
    private let userAgent: String

    init(config: AdsorixConfig, userAgent: String) {
        self.config = config
        self.userAgent = userAgent
    }

    /// The request body as JSON.
    func body(zone: String, app: String, user: String?) -> Data {
        var consent: [String: Any] = [:]
        if let gdpr = config.consent.gdprApplies { consent["gdpr"] = gdpr }
        if let tc = config.consent.tcString { consent["tc"] = tc }
        if config.consent.childDirected { consent["child"] = true }

        var body: [String: Any] = ["zone": zone, "app": app]
        if let user = user { body["user"] = user }
        // The advertising ID identifies a person across apps: it only goes out when the visitor agreed, and never for a child.
        if let id = config.advertisingId, config.consent.advertising, !config.consent.childDirected, ServeClient.usableAdvertisingId(id) {
            body["uid"] = id
        }
        body["consent"] = consent
        return (try? JSONSerialization.data(withJSONObject: body, options: [])) ?? Data("{}".utf8)
    }

    func fetch(zone: String, app: String, user: String?, completion: @escaping (ServeResult) -> Void) {
        guard let url = URL(string: config.baseUrl + "/v1/serve") else {
            completion(.failure(AdsorixError(.network, "bad address")))
            return
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.httpMethod = "POST"
        request.httpBody = body(zone: zone, app: app, user: user)
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue("application/json", forHTTPHeaderField: "accept")
        request.setValue(userAgent, forHTTPHeaderField: "user-agent")
        request.setValue(Locale.preferredLanguages.first ?? "en", forHTTPHeaderField: "accept-language")

        // An ephemeral session keeps no cookies or cache; the delegate refuses redirects, as the Android client does.
        let delegate = NoRedirects()
        let session = URLSession(configuration: .ephemeral, delegate: delegate, delegateQueue: nil)
        let task = session.dataTask(with: request) { data, response, error in
            session.finishTasksAndInvalidate()
            if let error = error {
                completion(.failure(AdsorixError(.network, "the ad server could not be reached", underlying: error)))
                return
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            completion(ServeClient.result(status: status, data: data ?? Data()))
        }
        task.resume()
    }

    /// What an answer means: 200 is read, 204 is no ad, anything else is a failure.
    static func result(status: Int, data: Data) -> ServeResult {
        switch status {
        case 200:
            guard let text = String(data: data, encoding: .utf8) else {
                return .failure(AdsorixError(.network, "the ad server's answer could not be read"))
            }
            return parse(text)
        case 204:
            return .noFill
        default:
            return .failure(AdsorixError(.network, "the ad server answered \(status)"))
        }
    }

    static func parse(_ text: String) -> ServeResult {
        guard let object = try? JSONSerialization.jsonObject(with: Data(text.utf8), options: []),
              let json = object as? [String: Any] else {
            return .failure(AdsorixError(.network, "the ad server's answer could not be read"))
        }
        let reward = json["reward"] as? [String: Any]
        let name = reward?["name"] as? String ?? ""
        let amount = (reward?["amount"] as? NSNumber)?.intValue ?? 0
        let claim = reward?["claim"] as? String ?? ""
        if reward == nil || name.isEmpty || amount <= 0 || claim.isEmpty {
            return .noFill // an answer that is not a rewarded ad is not shown
        }
        return .ad(json: text, reward: Reward(name: name, amount: amount))
    }

    /// An advertising id has the shape of an id. iOS hands out all zeros when the visitor refused tracking: that is no id either.
    static func usableAdvertisingId(_ id: String) -> Bool {
        UrlRules.matches("^[A-Za-z0-9_-]{8,64}\\z", id) && !UrlRules.matches("^[0-]+\\z", id)
    }

    /// Like a browser, because ad servers do not answer programs.
    static func userAgent(systemVersion: String) -> String {
        let underscored = systemVersion.replacingOccurrences(of: ".", with: "_")
        return "Mozilla/5.0 (iPhone; CPU iPhone OS \(underscored) like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148 AdsorixSDK/\(Adsorix.version)"
    }
}

private final class NoRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
