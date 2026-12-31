import Foundation
import OntideLicenseKit

/// LumiCat's single source of truth for direct-purchase licensing.
@MainActor
enum LumiCatLicense {
    static let appName = "LumiCat"
    static let productID = "lumicat-pro"
    static let offlineGraceDays = 30

    /// Drop the live Creem checkout URL here when it is ready.
    static let checkoutURL = URL(string: "https://ontide.dev/apps/lumicat/#pro")!

    static var copy: ProLicenseCopy {
        switch LocalizationManager.shared.currentLanguage {
        case .chinese, .traditionalChinese:
            return .chinese
        default:
            return .english
        }
    }

    static func makeManager() -> LicenseManager {
        LicenseManager(
            config: LicenseConfiguration(
                productID: productID,
                checkoutURL: checkoutURL,
                offlineGraceDays: offlineGraceDays,
                provider: CreemLicenseProvider(environment: .production)
            )
        )
    }
}
