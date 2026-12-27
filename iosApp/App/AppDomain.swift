import Foundation
import SwiftUI

/// 糖心 Vlog 的 7 条接口线路选择。
enum AppDomain {
    static let preferenceKey = "domain_name"
    static let selectedBaseURLKey = "selectedBaseUrl"

    /// 糖心Vlog 接口线路：txxkl7s60j.com 作为入口（其 system/info 会返回当前最新 domains，运行时会自动切换）
    static let options: [(host: String, url: String, suffix: LocalizedStringKey)] = [
        ("txxkl7s60j.com", "https://txxkl7s60j.com", "默认线路"),
        ("5cvr3h.x91qr0.com", "https://5cvr3h.x91qr0.com", "线路 2"),
        ("bm95qw.ulogbml.com", "https://bm95qw.ulogbml.com", "线路 3"),
        ("7eza4j.ucdo215.com", "https://7eza4j.ucdo215.com", "线路 4"),
        ("nd8x5a.snfh6q2a.com", "https://nd8x5a.snfh6q2a.com", "线路 5"),
        ("r2sku9.u04pjge.com", "https://r2sku9.u04pjge.com", "线路 6"),
        ("36vfyc.renzlt8l.com", "https://36vfyc.renzlt8l.com", "线路 7"),
    ]

    static let defaultBaseURL = "https://txxkl7s60j.com"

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
        URLComponents(string: currentHomeURL)?.host?.lowercased() ?? "txxkl7s60j.com"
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
