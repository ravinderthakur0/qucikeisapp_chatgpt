import GoogleMobileAds
import SwiftUI

@MainActor
final class DemoAdLoader: NSObject, ObservableObject, NativeAdLoaderDelegate {
    @Published private(set) var ad: NativeAd?
    private var loader: AdLoader?

    func load() {
        #if DEBUG
        guard loader == nil, ad == nil else { return }
        loader = AdLoader(adUnitID: "ca-app-pub-3940256099942544/3986624511", rootViewController: nil,
                          adTypes: [.native], options: nil)
        loader?.delegate = self
        loader?.load(Request())
        #endif
    }

    func adLoader(_ adLoader: AdLoader, didReceive nativeAd: NativeAd) { ad = nativeAd }
    func adLoader(_ adLoader: AdLoader, didFailToReceiveAdWithError error: Error) {
        #if DEBUG
        NSLog("Quickies demo ad failed: %@", error.localizedDescription)
        #endif
    }
}

struct DemoNativeAdCard: UIViewRepresentable {
    let ad: NativeAd

    func makeUIView(context: Context) -> NativeAdView {
        let view = NativeAdView()
        let layout = UIStackView()
        layout.axis = .vertical
        layout.spacing = 12
        layout.translatesAutoresizingMaskIntoConstraints = false
        let label = UILabel()
        label.text = "Advertisement"
        label.font = .preferredFont(forTextStyle: .caption1)
        let attribution = UIView()
        label.translatesAutoresizingMaskIntoConstraints = false
        attribution.addSubview(label)
        let choices = AdChoicesView()
        choices.translatesAutoresizingMaskIntoConstraints = false
        attribution.addSubview(choices)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: attribution.leadingAnchor),
            label.centerYAnchor.constraint(equalTo: attribution.centerYAnchor),
            choices.trailingAnchor.constraint(equalTo: attribution.trailingAnchor),
            choices.topAnchor.constraint(equalTo: attribution.topAnchor),
            attribution.heightAnchor.constraint(greaterThanOrEqualToConstant: 26)
        ])
        view.adChoicesView = choices
        let media = MediaView()
        media.heightAnchor.constraint(greaterThanOrEqualToConstant: 130).isActive = true
        let headline = UILabel()
        headline.font = .preferredFont(forTextStyle: .title2)
        headline.numberOfLines = 2
        let body = UILabel()
        body.font = .preferredFont(forTextStyle: .body)
        body.numberOfLines = 3
        let callToAction = UIButton(type: .system)
        callToAction.isUserInteractionEnabled = false
        callToAction.heightAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
        [attribution, media, headline, body, callToAction].forEach(layout.addArrangedSubview)
        view.addSubview(layout)
        NSLayoutConstraint.activate([
            layout.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            layout.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            layout.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            layout.topAnchor.constraint(greaterThanOrEqualTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            layout.bottomAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12)
        ])
        view.mediaView = media
        view.headlineView = headline
        view.bodyView = body
        view.callToActionView = callToAction
        return view
    }

    func updateUIView(_ view: NativeAdView, context: Context) {
        guard view.nativeAd !== ad else { return }
        (view.headlineView as? UILabel)?.text = ad.headline
        (view.bodyView as? UILabel)?.text = ad.body
        (view.callToActionView as? UIButton)?.setTitle(ad.callToAction, for: .normal)
        view.callToActionView?.isHidden = ad.callToAction == nil
        view.mediaView?.mediaContent = ad.mediaContent
        view.nativeAd = ad
    }
}
