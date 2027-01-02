import Foundation
import OntideLicenseKit

/// LumiCat's single source of truth for direct-purchase licensing.
@MainActor
enum LumiCatLicense {
    static let appName = "LumiCat"
    static let productID = "prod_3vddqOaYniwnLlALXZElHa"
    static let priceDisplay = "$14.99"
    static let offlineGraceDays = 30
    static let requestTimeoutSeconds: TimeInterval = 12
    static let resourceTimeoutSeconds: TimeInterval = 20

    static let checkoutURL = URL(string: "https://www.creem.io/payment/prod_3vddqOaYniwnLlALXZElHa")!

    nonisolated static func copy(forLanguageCode code: String?) -> ProLicenseCopy {
        guard let normalized = code?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !normalized.isEmpty else {
            return .current
        }
        return normalized.hasPrefix("zh") ? .chinese : .english
    }

    static var copy: ProLicenseCopy {
        copy(forLanguageCode: UserDefaults.standard.string(forKey: "appLanguage") ?? Locale.preferredLanguages.first)
    }

    nonisolated static func makeURLSessionConfiguration() -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = requestTimeoutSeconds
        configuration.timeoutIntervalForResource = resourceTimeoutSeconds
        configuration.waitsForConnectivity = false
        return configuration
    }

    nonisolated static func sanitizedInstanceName(hostName: String?, fallbackFingerprint: String) -> String {
        let cleaned = (hostName ?? "")
            .components(separatedBy: .newlines)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            return "\(appName)-\(fallbackFingerprint.prefix(8))"
        }
        let capped = String(cleaned.prefix(36))
        return "\(appName) · \(capped)"
    }

    nonisolated static func statusSubtitle(for state: LicenseManager.State, copy: ProLicenseCopy) -> String {
        switch state {
        case .pro:
            return copy.proActiveSubtitle
        case .offlineGrace(let daysRemaining):
            return copy.language == .chinese
                ? "Pro 离线可用（剩余 \(daysRemaining) 天），联网后可重新验证。"
                : "Pro active offline (\(daysRemaining)d left). Connect to the internet to revalidate."
        case .expired:
            return copy.expiredSubtitle
        case .free, .trial:
            return "\(copy.subtitle) · \(priceDisplay)"
        }
    }

    nonisolated static func actionTitle(
        for state: LicenseManager.State,
        manageTitle: String,
        copy: ProLicenseCopy
    ) -> String {
        switch state {
        case .free, .trial:
            return copy.title(appName: appName)
        case .pro, .offlineGrace, .expired:
            return manageTitle
        }
    }

    nonisolated static func showsRevalidateAction(for state: LicenseManager.State) -> Bool {
        switch state {
        case .offlineGrace, .expired:
            return true
        case .free, .trial, .pro:
            return false
        }
    }

    /// Formats a single-language notice for Settings -> Pro, suppressing transient
    /// background network blips while `.pro` trust is still fresh.
    nonisolated static func localizedErrorMessage(
        for error: LicenseError?,
        state: LicenseManager.State,
        copy: ProLicenseCopy
    ) -> String? {
        guard let error else { return nil }
        if case .pro = state {
            switch error {
            case .network, .rateLimited, .serverError:
                return nil
            default:
                break
            }
        }
        let isChinese = copy.language == .chinese
        switch error {
        case .invalidKey:
            return isChinese
                ? "许可证密钥无效，请检查后重试。"
                : "Invalid license key. Please check the key and try again."
        case .activationLimitReached:
            return isChinese
                ? "该许可证已达到设备激活上限，请先在旧设备上释放席位。"
                : "This license key has reached its device activation limit. Deactivate an older Mac first."
        case .keyDisabledOrExpired:
            return isChinese
                ? "该许可证已被停用、退款或已过期。"
                : "This license key has been disabled, refunded or expired."
        case .rateLimited:
            return isChinese
                ? "验证请求过于频繁，请稍后再试。"
                : "Too many validation requests. Please try again in a moment."
        case .network:
            switch state {
            case .offlineGrace:
                return isChinese
                    ? "网络暂不可用，离线宽限期内仍可继续使用 Pro。"
                    : "Network unavailable. Pro remains active during the offline grace period."
            case .expired:
                return isChinese
                    ? "无法连接许可证服务器，请联网重新验证并恢复 Pro。"
                    : "Could not reach the license server. Connect to the internet to revalidate and restore Pro."
            case .free, .trial, .pro:
                return isChinese
                    ? "无法连接许可证服务器，请检查网络后重试。"
                    : "Could not reach the license server. Check your connection and try again."
            }
        case .serverError(let statusCode):
            return isChinese
                ? "许可证服务器暂时不可用（\(statusCode)），请稍后重试。"
                : "The license server returned an error (\(statusCode)). Please try again later."
        case .invalidResponse, .decodingFailed:
            return isChinese
                ? "许可证服务器返回了异常响应，请稍后重试。"
                : "The license server returned an unexpected response. Please try again later."
        case .notActivated:
            return isChinese
                ? "此设备尚未激活许可证。"
                : "No license is activated on this Mac."
        case .offlineExpired:
            return copy.expiredSubtitle
        case .tamperedCache:
            return isChinese
                ? "本地许可证缓存校验失败，请重新输入密钥激活。"
                : "Local license verification failed. Please reactivate your license key."
        case .clockRollback:
            return isChinese
                ? "检测到系统时间被回拨，请联网重新验证许可证。"
                : "System clock rollback detected. Connect to the internet to revalidate."
        case .unsupported(let detail):
            return detail
        }
    }

    static func makeManager(
        transport: HTTPTransport? = nil,
        storage: LicenseStorage? = nil,
        deviceFingerprint: String? = nil,
        hostName: String? = Host.current().localizedName,
        now: @escaping () -> Date = Date.init
    ) -> LicenseManager {
        let resolvedTransport = transport ?? URLSessionHTTPTransport(
            session: URLSession(configuration: makeURLSessionConfiguration())
        )
        let fingerprint = deviceFingerprint ?? DeviceFingerprint.current()
        return LicenseManager(
            config: LicenseConfiguration(
                productID: productID,
                checkoutURL: checkoutURL,
                offlineGraceDays: offlineGraceDays,
                provider: CreemLicenseProvider(
                    environment: .production,
                    transport: resolvedTransport,
                    now: now
                )
            ),
            storage: storage,
            deviceFingerprint: fingerprint,
            instanceName: sanitizedInstanceName(hostName: hostName, fallbackFingerprint: fingerprint),
            now: now
        )
    }
}
