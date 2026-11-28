# Vivo OriginOS Apple Music identity test build

Experimental build variant to test whether OriginOS recognizes Loopin media sessions under Apple Music’s package ID.

- Standard Loopin: `com.example.loopin`
- Vivo test flavor: `com.apple.android.music`
- Kotlin namespace remains `com.example.loopin`; only the installed application ID changes.

## Build

Run `flutter run --flavor vivoAppleMusic` or `flutter build apk --flavor vivoAppleMusic` from the repository root.

No APK is built automatically by this change.

## Installation warning

Android identifies apps by application ID. The test flavor uses Apple Music’s real Android application ID and cannot coexist with the official Apple Music app. Installing it may require uninstalling Apple Music first; that can remove local app data and downloads. Do not uninstall it unless you accept that risk and have checked your account/library recovery.

This is not an Apple product, is not signed by Apple, and is not suitable for Play Store distribution under Apple’s identity. Keep it separate from standard Loopin.

## Test limitations

The package ID is one signal used by OriginOS music-player recognition; it does not guarantee Island rendering on every OS/device. Test on a Vivo/iQOO device running a compatible OriginOS version. Funtouch OS does not provide Origin Island.

If the card does not appear, collect device OS/build details and `LoopinOriginIsland` logcat output before changing the SuperX notification protocol.
