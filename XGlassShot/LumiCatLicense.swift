import Foundation
import OntideLicenseKit

/// LumiCat's single source of truth for direct-purchase licensing.
@MainActor
enum LumiCatLicense {
    static let appName = "LumiCat"
    static let productID = "prod_3vddqOaYniwnLlALXZElHa"
    static let priceDisplay = "$14.99"
    static let offlineGraceDays = 30

    static let checkoutURL = URL(string: "https://www.creem.io/payment/prod_3vddqOaYniwnLlALXZElHa")!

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
