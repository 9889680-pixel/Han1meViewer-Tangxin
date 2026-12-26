import Foundation
import SwiftUI

/// 糖心 Vlog 的 7 条接口线路选择。
enum AppDomain {
    static let preferenceKey = "domain_name"
    static let selectedBaseURLKey = "selectedBaseUrl"

    /// 糖心Vlog 的 7 条接口线路（与原糖心 App「站点域名」一致）
    static let options: [(host: String, url: String, suffix: LocalizedStringKey)] = [
        ("api.0yhxyky2v099lb9.com", "https://api.0yhxyky2v099lb9.com", "默认线路"),
        ("w5r.ogrj4sml9o.com", "https://w5r.ogrj4sml9o.com", "线路 2"),
        ("voi.w9xntvyv4y.com", "https://voi.w9xntvyv4y.com", "线路 3"),
        ("vtd.mjjvv8hckz.com", "https://vtd.mjjvv8hckz.com", "线路 4"),
        ("2uo.37qq1vajex.com", "https://2uo.37qq1vajex.com", "线路 5"),
        ("jnd.hkcch70le4.com", "https://jnd.hkcch70le4.com", "线路 6"),
        ("k0f.55txli9922.com", "https://k0f.55txli9922.com", "线路 7"),
    ]

    static let defaultBaseURL = "https://api.0yhxyky2v099lb9.com"

    /// 糖心Vlog 官网
    static let officialSiteURL = "https://tx01.me"

    /// 糖心 App 原生播放器请求视频时带的 Referer（反编译 main.dart.js 中的 $.cLu）
    static let mediaReferer = "http://www.qq.com"

    static var selectedPresetURL: String {
        let defaults = UserDefaults.standard
        let selected = defaults.string(forKey: selectedBaseURLKey)
            ?? defaults.string(forKey: preferenceKey)
        return normalizedPresetURL(selected) ?? defaultBaseURL
    }

    static var currentHomeURL: String {
        selectedPresetURL
    }

    static var currentBaseURL: String {
        selectedPresetURL
    }

    static var currentHost: String {
        URLComponents(string: currentHomeURL)?.host?.lowercased() ?? "api.0yhxyky2v099lb9.com"
    }

    static func cookieDomain(_ cookieDomain: String, matches host: String) -> Bool {
        let normalizedCookieDomain = cookieDomain
            .lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
        let normalizedHost = host
            .lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return !normalizedCookieDomain.isEmpty &&
            (normalizedHost == normalizedCookieDomain || normalizedHost.hasSuffix(".\(normalizedCookieDomain)"))
    }

    static func applyPreset(_ url: String) {
        guard let normalized = normalizedPresetURL(url) else { return }
        let defaults = UserDefaults.standard
        defaults.set(normalized, forKey: preferenceKey)
        defaults.set(normalized, forKey: selectedBaseURLKey)
    }

    private static func normalizedPresetURL(_ rawValue: String?) -> String? {
        guard let rawValue else { return nil }
        let trimmed = rawValue.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return options.first { $0.url == trimmed }?.url
    }
}
