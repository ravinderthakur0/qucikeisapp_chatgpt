# Quickies support and publishing checklist

All content stays free. The APK and unsigned IPA workflows default to payments off. Both support an optional sandbox build. No payment product, billing account, external configuration, server deployment or store release was activated.

## Products to reserve on both stores

The support screen offers up to six one-time tips at prices returned by the store. Missing products are omitted. With no available products or verifier, the screen shows “Tips unavailable.” Use the same IDs in Play Console and App Store Connect. The numeric suffix is a product identifier. Confirm regional prices in the store consoles. Only the store's localized price is offered for a real purchase.

| Play product ID | Apple product ID | Type | Target USD |
| --- | --- | --- | ---: |
| quickies_tip_1 | quickies_tip_1 | Consumable | 1 |
| quickies_tip_2 | quickies_tip_2 | Consumable | 2 |
| quickies_tip_5 | quickies_tip_5 | Consumable | 5 |
| quickies_tip_10 | quickies_tip_10 | Consumable | 10 |
| quickies_tip_50 | quickies_tip_50 | Consumable | 50 |
| quickies_tip_100 | quickies_tip_100 | Consumable | 100 |
| quickies_bronze_monthly | quickies_bronze_monthly | Reserved only | 2.99 |
| quickies_silver_monthly | quickies_silver_monthly | Reserved only | 4.99 |
| quickies_gold_monthly | quickies_gold_monthly | Reserved only | 9.99 |

- [ ] Leave all monthly IDs inactive. Support alone has no defined recurring customer value under [Apple 3.1.2](https://developer.apple.com/app-store/review/guidelines/) and [Google subscriptions policy](https://support.google.com/googleplay/android-developer/answer/9900533). Activation needs owner-approved ongoing value, store review, terms and privacy disclosures, a monthly Play base plan and Apple subscription group, cross-device restoration, server lifecycle notifications, renewal, expiration, refund and cancellation handling, and an app update. The current verifier rejects subscriptions.
- [ ] Confirm optional developer support with each store before activation. Apple permits tips under 3.1.1. Check [Google's guidance on contributions](https://support.google.com/googleplay/android-developer/answer/10281818) for the developer's exact business model. Do not classify developer support as charitable giving.

## Play internal testing

The Android test APK uses the separate integration package. For the existing Play listing, use the [Play bundle workflow](.github/workflows/quickies-play-bundle.yml) on main with an unused version code greater than all previous uploads. It requires the protected quickies-play-upload environment and the pinned upload certificate. It creates a signed Quickies.aab for com.aistudio.quickiesnews.krxvpz with test ads and sandbox verification. Download the artifact, extract it and upload the AAB to an internal testing draft. The workflow does not publish to Play.

Create the products after Play recognizes the billing permission. Keep real purchases disabled. Confirm the verifier and App Check work, then install from the internal testing track using a license tester. Use test payment methods only.

## Owner configuration

1. Verify the legal business, tax forms, payout currency, beneficiary account, identity and payment agreements in each console. Complete Play merchant payments setup and Apple's Paid Apps Agreement, banking and tax setup. Enter financial data only in the consoles.
2. Confirm the production identifiers and signing. The current Flutter builds use migration IDs. Android testing adds .finaltest. Preserve the approved production Android package and upload key. Confirm iOS bundle ID, Apple team, In-App Purchase capability, signing and provisioning. Do not use this test APK as an upgrade or upload the unsigned IPA.
3. Create the six one-time products, use single quantity and a single active price per storefront, localize names and descriptions and add review screenshots. Set availability. Submit Apple's first purchases with the app version. Configure Play license testers, internal testing and Apple sandbox users.
4. Register the corresponding Firebase apps and App Check providers (Play Integrity and App Attest or DeviceCheck). Verify the correct application ID and signing certificates. Keep test and production environments separate. Use a dedicated verifier service identity with the minimum required database and Play permissions. Enable Android Publisher API and grant Play order verification and consumption access.
5. Obtain owner approval before deployments, billing changes or enabling paid services. With Node 22 and the functions lockfile, prepare only verifySupport in us-central1. Use the existing named database. Set the environment below outside Git. Keep support_receipts private to the server. It stores transaction digests and fulfillment status. Never log raw proofs. Review privacy policy, retention and refund reconciliation before launch.

| Server environment variable | Value |
| --- | --- |
| QUICKIES_BILLING_MODE | sandbox or production, one per environment |
| QUICKIES_ANDROID_APP_ID / QUICKIES_IOS_APP_ID | App Check Firebase app IDs for allowed apps |
| QUICKIES_PLAY_PACKAGE | Exact Play application ID |
| QUICKIES_APPLE_BUNDLE | Exact iOS bundle identifier |
| QUICKIES_APPLE_NUMBER | Numeric App Store Connect Apple ID |
| QUICKIES_APPLE_ROOTS | Comma-separated base64 DER certificates from [Apple PKI](https://www.apple.com/certificateauthority/) for the StoreKit signing chain. Verify the roots and monitor rotation. |

Google uses application default credentials. Apple's official library verifies StoreKit 2 signed transactions with online certificate checks. No private Apple signing key belongs in Flutter or the repository. Server-side Play consumption follows verification and the idempotent ledger write. StoreKit finish follows server verification. A consumable grants no permanent entitlement. “Check unfinished purchases” retries outstanding orders, never repurchases a completed tip.

6. Only after server readiness, supply private build configuration through CI. Set QUICKIES_BILLING_MODE to match the server, QUICKIES_VERIFY_URL to the approved callable URL https://us-central1-quickiesnewsapp.cloudfunctions.net/verifySupport and the existing QUICKIES_FIREBASE_APP_ID, QUICKIES_FIREBASE_API_KEY and QUICKIES_FIREBASE_SENDER_ID client configuration. Restrict the client API key to the registered app and required APIs. Never bundle service keys or financial credentials. The existing client pins quickiesnewsapp. To use another Firebase project for isolated testing, adjust the project and endpoint pins together in a dedicated test build. Never use production data in automated tests.
7. Publish the reviewed web-links/public/quickies-support.json at https://quickies.online/quickies-support.json only with owner approval. Confirm public DNS, HTTPS and correct hosting. Change each named charity path on its reviewed HTTPS host or set the value to false to suppress the link after a successful configuration fetch. Offline fallback uses bundled destinations. A different host or organization requires app review and an allowlist change. Check final redirects, fees, country eligibility and charity status regularly. Set android and ios only after confirming official live store URLs. The share fallback is https://quickies.online/.
8. Charities collect directly in the external browser. Check [Apple 3.2.1 and 3.2.2](https://developer.apple.com/app-store/review/guidelines/) and [Play payments](https://support.google.com/googleplay/android-developer/answer/9858738) in each launch territory. Keep the app free. Review charity names and links with the organizations where required. The support page shows localized store prices. Users choose a charity separately and confirm donations on its website. No pooling, forwarding, commission or donation receipt from Quickies.

## Verification before release

- [ ] Use Play license tests and Apple sandbox or TestFlight on signed devices. Verify prices in CAD and another currency, cancellation, declined and pending orders, approval after relaunch, interruption after verification, retries, duplicates, empty products, rejected App Check and invalid or revoked proofs. Confirm one ledger entry per purchase, Play consumption, StoreKit finish and repeat purchases only after user action.
- [ ] Verify lost-connectivity recovery before Play's acknowledgement deadline. Reconcile refunds and monitor verification failures. Verify both themes, native share on phones and iPad, every charity destination. Verify migration and saved data on real devices.
- [ ] Obtain explicit approval for production configuration and publishing. Confirm store review and payout readiness, then perform a supervised production purchase and reconciliation only with authorization. Monitor failures and refunds. To stop new checkout, disable new sales in the consoles while keeping verification available for unfinished purchases.

For a Google Play license test, select `billing_test` in the manual Quickies integration download workflow. Install the resulting test APK on a device with a Play license tester account. Its exact application ID and one-time products must be registered in Play Console. Confirm that checkout displays a test payment method.

For Apple, enable `billing_test` in the iPhone workflow. Sign the build with the registered bundle and entitlements before testing on a device with an Apple sandbox account. The unsigned artifact alone cannot run. Both test builds require the sandbox verifier and App Check. On Android, a sandbox flag cannot turn a real payment into a test payment. Cancel checkout if Play does not identify it as a test.
