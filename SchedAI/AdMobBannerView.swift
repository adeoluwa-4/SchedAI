import SwiftUI
import Combine
import GoogleMobileAds
import UserMessagingPlatform

@MainActor
final class AdMobController: ObservableObject {
    @Published private(set) var canRequestAds = false
    private var hasStartedAds = false

    func start() async {
        do {
            try await ConsentInformation.shared.requestConsentInfoUpdate(with: RequestParameters())
            try await ConsentForm.loadAndPresentIfRequired(from: nil)
        } catch {
            // A previous valid consent decision can still permit ads if refreshing fails.
            print("AdMob consent update failed: \(error.localizedDescription)")
        }

        guard ConsentInformation.shared.canRequestAds else { return }
        startAdsIfNeeded()
    }

    private func startAdsIfNeeded() {
        guard !hasStartedAds else { return }
        hasStartedAds = true
        Self.applyRequestConfiguration()
        MobileAds.shared.start()
        canRequestAds = true
    }

    /// SchedAI does not request App Tracking Transparency, so every ad request is
    /// non-personalized and limited to content suitable for the app's 4+ rating.
    static func applyRequestConfiguration() {
        let configuration = MobileAds.shared.requestConfiguration
        configuration.maxAdContentRating = .general
        configuration.publisherPrivacyPersonalizationState = .disabled
    }

    /// True when Google's consent framework requires an in-app way to change ad choices
    /// (for example, for users in the EEA, UK, or Switzerland).
    static var privacyOptionsRequired: Bool {
        ConsentInformation.shared.privacyOptionsRequirementStatus == .required
    }

    static func presentPrivacyOptions() async throws {
        try await ConsentForm.presentPrivacyOptionsForm(from: nil)
    }

    static let reportAdURL: URL = {
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = "schedaisupport@gmail.com"
        components.queryItems = [
            URLQueryItem(name: "subject", value: "Report an ad"),
            URLQueryItem(name: "body", value: "Describe the ad and when you saw it:\n\n")
        ]
        return components.url ?? URL(string: "mailto:schedaisupport@gmail.com")!
    }()
}

struct AdMobBannerView: View {
    let adUnitID: String

    var body: some View {
        BannerViewContainer(
            adSize: AdSizeBanner,
            adUnitID: adUnitID
        )
        .frame(width: 320, height: 50)
        .frame(maxWidth: .infinity)
        .accessibilityLabel("Advertisement")
    }
}

private struct BannerViewContainer: UIViewRepresentable {
    let adSize: AdSize
    let adUnitID: String

    func makeUIView(context: Context) -> BannerView {
        let banner = BannerView(adSize: adSize)
        banner.adUnitID = adUnitID
        AdMobController.applyRequestConfiguration()
        banner.load(Request())
        return banner
    }

    func updateUIView(_ banner: BannerView, context: Context) {}
}
