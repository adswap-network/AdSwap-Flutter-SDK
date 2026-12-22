# AdSwap SDK for Flutter

Official Flutter package for the **[AdSwap Network](https://adswap.dev)**. Exchange mobile ad impressions organically and scale your app for free.

## Installation

Add `adswap_network` to your `pubspec.yaml`:

```yaml
dependencies:
  flutter:
    sdk: flutter
  adswap_network:
    git:
      url: https://github.com/adswap-network/AdSwap-Flutter-SDK.git
      ref: 1.1.2
```

Fetch dependencies:

```bash
flutter pub get
```

## Quick Start

### 1. Initialize

Initialize early in your `main.dart` using your Publisher ID from the [AdSwap Developer Console](https://adswap.dev/login-cross.html?mode=signup):

```dart
import 'package:flutter/material.dart';
import 'package:adswap_network/adswap_network.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AdSwap.initialize(publisherId: "PUB-YOUR-ID");
  runApp(const MyApp());
}
```

### 2. Display Banner

```dart
AdSwapBanner(
  category: "any", // Case-sensitive lowercase string ("finance", "games_action", etc.)
  bgColor: "transparent",
  titleColor: "ffffff",
  descColor: "cccccc",
)
```

### 3. Display Interstitial

```dart
AdSwap.showInterstitial(
  context,
  category: "any",
  onAdClosed: () {
    // Resume app logic here
  },
);
```

## Documentation

- [Full Integration Guide & API Reference](https://adswap.dev/docs.html)
- [Flutter Specific SDK Guide](https://adswap.dev/flutter-cross-promotion-sdk.html)

## What the SDK handles for you

No extra code is needed for any of this:

- **Viewability**: a banner impression counts only after 2 continuous seconds with
  at least 55% of the banner really on screen. The SDK measures it (scrolling,
  covered routes, inactive tabs, app in background). Pass `visibleFraction` only
  if your banner is painted somewhere else than its layout position, or is covered
  by widgets that do not clip it (floating bars).
- **No ad**: the banner takes no space until an ad is drawn (`onLoaded` /
  `onFailed`). `onAdClosed` of an interstitial is ALWAYS called exactly once, also
  when offline, on no fill, on broken media or after the load timeout.
- **Clicks** open in the system browser.

## Changelog

### 1.1.0

- Fixed: the `adswap.netlify.app` redirect opened the browser instead of the ad.
- Fixed: an interstitial that never loaded left an invisible, non-dismissible screen.
- Fixed: off-screen banners could be counted as viewed.
- Fixed: events lost when the ad was closed before the 60 s batch.
- Fixed: ad clicks doing nothing on Android 11+.
- Fixed: `platform` sent as `flutter` instead of `android` / `ios`.
- Videos play inline.

Requires the AdSwap web core 3.0 for viewability and media failures.


## Native Assets v1

Use the opt-in entry point:

```text
AdSwapNative(layout: layout, height: 240)
```

Pass a publisher-owned HTML template. Bind SDK-provided fields with `data-adswap-asset="title"`, `description`, `image`, or `logo`, and mark an optional button with `data-adswap-click`. The shared WebView renderer owns the Ad label, info dialog, report dialog, and destination navigation. Existing banner and interstitial entry points are unchanged. Native Assets requires the updated AdSwap hosted page and Worker.

## Optional Flutter host integration

Existing AdSwapNative(layout: ..., height: ...) calls work without custom HTML documents.
The hosted page uses the same Flutter info and confirmation dialogs as Banner.
Provide brightness to update document.documentElement.dataset.theme (light/dark)
without loading a second ad. For a WebView drawn above the scroll viewport,
pass a ValueNotifier<double?> as headerFade. After layout or scrolling, set its
value to the viewport top minus the slot top in logical pixels, or null to
clear. The standard host applies an 18px fade. Keep visibility reporting
separate. No automatic knowledge of an app's overlays is assumed.

Use documentBuilder only for trusted application documents. Never pass user
or advertiser HTML to this callback. It replaces the standard page and must
initialize the official Core and Native module, preserve their controls and
visibility contract, forward loaded/failed status to AdSwapFlutter, and
implement window.setAdHeaderFade(offset) if a custom fade is needed.
Use layout for ordinary templates. No ad campaign or publisher ID is bundled.
