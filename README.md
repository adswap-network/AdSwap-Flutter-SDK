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
      ref: 1.0.2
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
