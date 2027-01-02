import XCTest
import OntideLicenseKit
@testable import CaptureCore

private final class DummyTransport: HTTPTransport, @unchecked Sendable {
    func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        HTTPResponse(statusCode: 500, headers: [:], body: Data())
    }
}

private final class MemoryLicenseStorage: LicenseStorage, @unchecked Sendable {
    private var data: [String: Data] = [:]
    func load(account: String) throws -> Data? { data[account] }
    func save(_ data: Data, account: String) throws { self.data[account] = data }
    func delete(account: String) throws { data.removeValue(forKey: account) }
}

@MainActor
final class LumiCatLicenseTests: XCTestCase {
    func testOfflineGraceSubtitleShowsRemainingDaysInsteadOfFreePrice() {
        let state = LicenseManager.State.offlineGrace(daysRemaining: 7)
        let english = LumiCatLicense.statusSubtitle(for: state, copy: .english)
        let chinese = LumiCatLicense.statusSubtitle(for: state, copy: .chinese)

        XCTAssertTrue(english.contains("7d left"), english)
        XCTAssertFalse(english.contains(LumiCatLicense.priceDisplay), "Offline-grace Pro must never look unpaid")
        XCTAssertTrue(chinese.contains("剩余 7 天"), chinese)
        XCTAssertFalse(chinese.contains(LumiCatLicense.priceDisplay))

        // Free/trial still advertises the one-time price; active Pro does not.
        let free = LumiCatLicense.statusSubtitle(for: .free, copy: .english)
        XCTAssertTrue(free.contains(LumiCatLicense.priceDisplay))
        XCTAssertEqual(LumiCatLicense.statusSubtitle(for: .pro, copy: .english), ProLicenseCopy.english.proActiveSubtitle)
        XCTAssertEqual(LumiCatLicense.statusSubtitle(for: .expired, copy: .chinese), ProLicenseCopy.chinese.expiredSubtitle)
    }

    func testActionTitleAndRevalidateVisibilityPerState() {
        let en = ProLicenseCopy.english
        let zh = ProLicenseCopy.chinese

        XCTAssertEqual(
            LumiCatLicense.actionTitle(for: .free, manageTitle: "Manage", copy: en),
            en.title(appName: LumiCatLicense.appName)
        )
        XCTAssertEqual(LumiCatLicense.actionTitle(for: .offlineGrace(daysRemaining: 3), manageTitle: "Manage", copy: en), "Manage")
        XCTAssertEqual(LumiCatLicense.actionTitle(for: .expired, manageTitle: "管理", copy: zh), "管理")

        XCTAssertFalse(LumiCatLicense.showsRevalidateAction(for: .free))
        XCTAssertFalse(LumiCatLicense.showsRevalidateAction(for: .trial(expiresAt: Date())))
        XCTAssertFalse(LumiCatLicense.showsRevalidateAction(for: .pro))
        XCTAssertTrue(LumiCatLicense.showsRevalidateAction(for: .offlineGrace(daysRemaining: 1)))
        XCTAssertTrue(LumiCatLicense.showsRevalidateAction(for: .expired))
    }

    func testLocalizedErrorMessageIsSingleLanguageAndSuppressesTransientProBlips() {
        let en = ProLicenseCopy.english
        let zh = ProLicenseCopy.chinese

        XCTAssertNil(LumiCatLicense.localizedErrorMessage(for: nil, state: .free, copy: en))
        XCTAssertNil(LumiCatLicense.localizedErrorMessage(for: .network("offline"), state: .pro, copy: en))
        XCTAssertNil(LumiCatLicense.localizedErrorMessage(for: .rateLimited(retryAfter: 5), state: .pro, copy: en))
        XCTAssertNil(LumiCatLicense.localizedErrorMessage(for: .serverError(statusCode: 503), state: .pro, copy: en))

        // Authoritative errors are still shown even while Pro state is cached.
        XCTAssertNotNil(LumiCatLicense.localizedErrorMessage(for: .invalidKey, state: .pro, copy: en))

        let freeNetwork = LumiCatLicense.localizedErrorMessage(for: .network("timeout"), state: .free, copy: en)
        let graceNetwork = LumiCatLicense.localizedErrorMessage(for: .network("timeout"), state: .offlineGrace(daysRemaining: 5), copy: en)
        let expiredNetwork = LumiCatLicense.localizedErrorMessage(for: .network("timeout"), state: .expired, copy: en)
        XCTAssertNotNil(freeNetwork)
        XCTAssertNotNil(graceNetwork)
        XCTAssertNotNil(expiredNetwork)
        XCTAssertNotEqual(freeNetwork, graceNetwork)
        XCTAssertNotEqual(expiredNetwork, graceNetwork)
        XCTAssertTrue(graceNetwork?.contains("grace period") ?? false)
        XCTAssertFalse(expiredNetwork?.contains("remains active") ?? true,
                       "Expired state must never claim Pro is still active")
        XCTAssertTrue(expiredNetwork?.contains("revalidate") ?? false)

        for error: LicenseError in [
            .invalidKey,
            .activationLimitReached,
            .keyDisabledOrExpired,
            .rateLimited(retryAfter: nil),
            .network("x"),
            .serverError(statusCode: 500),
            .invalidResponse,
            .decodingFailed("bad"),
            .notActivated,
            .offlineExpired,
            .tamperedCache,
            .clockRollback
        ] {
            let enMessage = LumiCatLicense.localizedErrorMessage(for: error, state: .free, copy: en)
            let zhMessage = LumiCatLicense.localizedErrorMessage(for: error, state: .free, copy: zh)
            XCTAssertNotNil(enMessage)
            XCTAssertNotNil(zhMessage)
            XCTAssertFalse(enMessage?.contains(" / ") ?? true, "Error must be single-language: \(enMessage ?? "")")
            XCTAssertFalse(zhMessage?.contains(" / ") ?? true, "Error must be single-language: \(zhMessage ?? "")")
            XCTAssertFalse(enMessage?.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) } ?? true,
                           "English error leaked Chinese: \(enMessage ?? "")")
            XCTAssertTrue(zhMessage?.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) } ?? false,
                          "Chinese error is not localized: \(zhMessage ?? "")")
        }
    }

    func testCopyLanguageAndRequestTimeoutConfiguration() {
        XCTAssertEqual(LumiCatLicense.copy(forLanguageCode: "zh-Hans"), .chinese)
        XCTAssertEqual(LumiCatLicense.copy(forLanguageCode: "ZH-Hant"), .chinese)
        XCTAssertEqual(LumiCatLicense.copy(forLanguageCode: "en"), .english)
        XCTAssertEqual(LumiCatLicense.copy(forLanguageCode: "ja"), .english)
        XCTAssertEqual(LumiCatLicense.copy(forLanguageCode: "  "), .current)

        let config = LumiCatLicense.makeURLSessionConfiguration()
        XCTAssertEqual(config.timeoutIntervalForRequest, 12)
        XCTAssertEqual(config.timeoutIntervalForResource, 20)
        XCTAssertFalse(config.waitsForConnectivity)
    }

    func testSanitizedInstanceNameStripsNewlinesCapsLengthAndFallsBack() {
        XCTAssertEqual(
            LumiCatLicense.sanitizedInstanceName(hostName: "  Rex’s\nMacBook  ", fallbackFingerprint: "abcdef123456"),
            "LumiCat · Rex’s MacBook"
        )
        XCTAssertEqual(
            LumiCatLicense.sanitizedInstanceName(hostName: nil, fallbackFingerprint: "abcdef123456"),
            "LumiCat-abcdef12"
        )
        let long = LumiCatLicense.sanitizedInstanceName(hostName: String(repeating: "A", count: 80), fallbackFingerprint: "x")
        XCTAssertEqual(long, "LumiCat · " + String(repeating: "A", count: 36))
    }

    func testManagerUsesBoundedTimeoutTransportAndLicenseConfig() {
        let storage = MemoryLicenseStorage()
        let manager = LumiCatLicense.makeManager(
            transport: DummyTransport(),
            storage: storage,
            deviceFingerprint: "fingerprint-12345678",
            hostName: "Studio Mac"
        )
        XCTAssertEqual(manager.config.productID, LumiCatLicense.productID)
        XCTAssertEqual(manager.config.offlineGraceDays, 30)
        XCTAssertEqual(manager.config.checkoutURL, LumiCatLicense.checkoutURL)
        XCTAssertEqual(manager.instanceName, "LumiCat · Studio Mac")
        XCTAssertEqual(manager.config.provider.providerName, "creem")
    }
}
