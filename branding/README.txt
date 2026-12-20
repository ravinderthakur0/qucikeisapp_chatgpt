QUICKIES OFFICIAL BRAND ASSETS

Original design: Untitled - August 27, 2025 at 12.58.40-2 (6).png
Original dimensions: 1080x1080
Brand background: #A71313
Colour space: sRGB

ANDROID
Merge Android/res/ into the active Flutter Android
app/src/main/res/ directory.

Manifest:
android:icon="@mipmap/ic_launcher"
android:roundIcon="@mipmap/ic_launcher_round"

Notification resource:
@drawable/ic_stat_quickies

Use the adaptive launcher icon for the native Android
splash, or integrate the optional splash artwork
through the existing launch theme as appropriate.
Do not change Android applicationId or signing.

IOS AND IPADOS
Use the Modern AppIcon.appiconset in current Xcode.
Legacy AppIcon.appiconset is an alternative only.
Never merge both sets into the same asset catalogue.
Include LaunchLogo.imageset only if needed by the
existing launch storyboard.

The default App Store image is opaque RGB.
Dark appearance uses transparent background.
Tinted appearance uses grayscale.

STORES
Upload the separately generated store icons.
Do not upload adaptive layers as store icons.

WEB
Merge manifest-icons.json into the existing manifest.
Do not replace unrelated manifest configuration.

No app source, certificates, credentials, Firebase
configuration or production package identity changed.

Verify the actual compiled Android and iOS builds,
including circular and themed icon appearances,
before store submission.
