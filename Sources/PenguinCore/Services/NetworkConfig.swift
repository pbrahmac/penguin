import CFNetwork
import Foundation

public struct ProxyResolution: Sendable, Equatable {
    public var urlString: String?
    public var note: String?

    public init(urlString: String? = nil, note: String? = nil) {
        self.urlString = urlString
        self.note = note
    }
}

/// yt-dlp does not read macOS system proxy settings. In Automatic mode Penguin
/// reads the system HTTP/HTTPS/SOCKS proxy and passes `--proxy`. PAC/automatic
/// configuration is not supported in v1.
public enum NetworkConfig {
    public static func effectiveProxy(settings: Settings) -> ProxyResolution {
        switch settings.proxyMode {
        case .none:
            return ProxyResolution()
        case .manual:
            let value = settings.manualProxy?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !value.isEmpty else {
                return ProxyResolution(note: "Manual proxy is selected but no address is set.")
            }
            return ProxyResolution(urlString: value)
        case .automatic:
            return systemProxy()
        }
    }

    public static func systemProxy() -> ProxyResolution {
        guard let raw = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any] else {
            return ProxyResolution()
        }
        if (raw["ProxyAutoConfigEnable"] as? NSNumber)?.boolValue == true {
            return ProxyResolution(note: "This Mac uses an automatic proxy configuration (PAC). PAC isn’t supported; set a manual proxy if downloads fail.")
        }
        if let enabled = raw["HTTPSEnable"] as? NSNumber, enabled.boolValue,
           let host = raw["HTTPSProxy"] as? String, let port = raw["HTTPSPort"] as? NSNumber {
            return ProxyResolution(urlString: "http://\(host):\(port.intValue)")
        }
        if let enabled = raw["HTTPEnable"] as? NSNumber, enabled.boolValue,
           let host = raw["HTTPProxy"] as? String, let port = raw["HTTPPort"] as? NSNumber {
            return ProxyResolution(urlString: "http://\(host):\(port.intValue)")
        }
        if let enabled = raw["SOCKSEnable"] as? NSNumber, enabled.boolValue,
           let host = raw["SOCKSProxy"] as? String, let port = raw["SOCKSPort"] as? NSNumber {
            return ProxyResolution(urlString: "socks5://\(host):\(port.intValue)")
        }
        return ProxyResolution()
    }
}
