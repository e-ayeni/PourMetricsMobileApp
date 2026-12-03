# pour_metrics_mobile_app

PourMetrics operational mobile app for stock receiving, bottle setup and shift counts.

See [shared liquor catalogue](docs/SHARED_CATALOGUE.md) for the supplied product library, source credits and business setup.

See [QR stock receiving](docs/QR_STOCK_RECEIVING.md) for the implemented flow, venue permissions,
receipt recovery, API integration and verification.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Lab: Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Cookbook: Useful Flutter samples](https://docs.flutter.dev/cookbook)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

For the CK809BLE physical-phone handoff, debug-only local LeFu configuration, QR counting and
prepared-count offline/restart tests, see [docs/SCALE_TESTING.md](docs/SCALE_TESTING.md).

### Measured empty-bottle tare

Stock setup now prioritises CK809 stable capture: empty platform → bottle QR → stable-reading vibration → Accept tare. Reasoned manual entry is a fallback. The API saves the individual override with operator/device/accessory evidence and displays history; calibration is blocked during active shifts. Apply the BottleTareMeasurements migration and see [scale testing](docs/SCALE_TESTING.md). Tare calibration requires API confirmation and is separate from durable offline stock-count acceptance.

### Session security (December 2026)

The API and mobile app now enforce 30-minute inactivity and eight-hour maximum sessions. A warning
appears two minutes before expiry. User interaction records foreground activity; BLE callbacks,
refresh and background uploads do not. Active offline counting uses a local inactivity timer capped
at eight hours; expired API access still requires reauthentication. Queued accepted stock records survive sign-out and require
same-user reauthentication before synchronization. Tokens/deadlines use secure storage, not cookies.
See `docs/SCALE_TESTING.md` and the backend repository's `SESSION_SECURITY.md` for the full policy.

### Current Android release build

Version `1.0.0+2` matches the delivered release APK. Rebuild with:

```sh
flutter build apk --release --dart-define=API_BASE_URL=https://api.pourmetrics.uk/api/v1
```

Output: `build/app/outputs/flutter-apk/app-release.apk`. The existing test signing configuration
is retained for upgrades; a dedicated production signing key is still required for store release.


### Product stock workflow updates

Barcode-only venues show the product list; QR and continuous-monitoring venues also
retain a Bottles tab. Product configuration and stock movement controls respect staff
permissions. Opening product checklists can carry forward the last closing count and
later accepted receipts, while quantities remain unmeasured until staff count them.
A prepared offline count grant owns its counting mode, even if business settings change;
accepted evidence stays attached to the original grant until reconciliation.
Catalogue reference weights are labelled as references, with calculated full weights;
Bluetooth measurement remains available for actual empty/full calibration.
