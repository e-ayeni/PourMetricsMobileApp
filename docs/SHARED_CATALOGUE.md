# Shared liquor catalogue in Flutter

Updated 20 November 2026. The backend repository's `SHARED_CATALOGUE.md` is the full source,
licensing, architecture and operations reference. `SYSTEM_DESIGN.md` records the wider product.

## What venues see

Inventory → Add Product or the liquor-library icon opens the supplied PourMetrics library.
The starter has 24 bottle-size variants, 26 verified OFF barcode records and 21 available pictures.
It prioritizes common brands for Nigerian venues; it is not a complete list of Nigeria packaging,
local brands or every size. Actual bottle/size checks remain necessary.

A shared entry holds identity/size and credited images. A configured business product holds the
venue/business's private price, cost, pour and calibration settings. A unique shared association
means different sourced barcodes for the same variant resolve to the same configured product.

Business Admins select Set up for this business. AddProductScreen fetches and locks the shared
identity and sends catalogueProductId through manual/direct or guided calibration setup. Density
is cleared for explicit entry; no public image supplies a measured tare/density or private price.
On save the screen returns the new business product to the library/receiving caller. For gaps,
Admins can choose Add manually. Existing legacy products are not silently merged.

Receivers can browse but cannot create business pricing/calibration. A barcode not known locally
opens the shared library and optional OFF lookup. Configured products show Use this product.
An unconfigured product tells non-admin staff to ask the business Admin to complete setup first.
Physical product/size confirmation and individual QR sticker linking remain separate actions.
Selecting by name for an unknown/unreadable barcode still requires an explanation in the receipt.

## Sources, pictures and accounts

Open Food Facts reads need no account or API key. Calls go through the backend's validated,
rate-limited lookup; the app contains no provider credentials. Contributing public photos/product
corrections would require an authenticated contribution flow, which is not implemented here.

The backend starter is available independently of OFF outages. The app supports explicit library
search and existing manual setup if an external lookup fails. Receiving still needs connectivity;
it uses the existing duplicate-safe pending confirmation storage rather than a generic offline queue.

CatalogueImage displays the image, credit, licence and an external source link. It is used in the
library, business setup, receiving and product detail. Missing/failed photos show a neutral bottle
icon. url_launcher opens attribution links; only HTTPS source/image URLs are accepted by the widget.

Product data and pictures can have different providers. Platform admins can replace a community
photo with an approved manufacturer/distributor or licensed packshot without misattributing it to
OFF. NIQ Brandbank is a candidate for licensed professional imagery; Nigeria SKU coverage and rights
need provider confirmation. No commercial feed/subscription has been purchased.

An AI-cleaned image is visibly marked. Backend approval requires original-photo URL, source, credit,
licence and a permission reference, and stores a full change audit. Preserve bottle silhouette,
label/brand text, ABV, cap and volume markings. This release does not call an AI image editor and
has not edited the 21 starter photos. OFF image derivatives retain applicable CC-BY-SA credits.

## Code and API

- `features/catalogue/data/catalogue_repository.dart`: shared search/detail/barcode lookup and current role.
- `features/catalogue/presentation/catalogue_screen.dart`: browsing, source review, business setup/select.
- `features/catalogue/presentation/catalogue_image.dart`: image fallback and licence/source credit.
- Route `/inventory/catalogue`; AddProductScreen accepts `catalogueId` in the existing setup route.
- GET `/catalogue?search=...&page=1`, GET `/catalogue/{id}`, GET `/catalogue/barcode/{code}`.
- Existing create/calibration requests now optionally carry `catalogueProductId`.
- Business-product/receiving responses add imageSourceUrl, imageLicence, imageAttribution and imageKind.
- Public `/catalogue/export` contains licensed reference data, never business prices/calibration/stock.

Tests cover staff restrictions, source credits, unknown-barcode search, external outages, explicit
community-record labelling, shared setup payload/private configuration and receiving resolution.

```sh
flutter test
flutter analyze lib/features/catalogue lib/features/receiving lib/features/inventory/presentation/add_product_screen.dart
flutter build apk --debug
flutter build ios --simulator
```

Deploy the backend's SharedLiquorCatalogue migration before this client. Test real Nigerian bottle
barcodes, source images/packaging and scale calibration before pilot acceptance.

## Image information and rights visibility (21 November 2026)

Catalogue, product-setup and receiving images use the shared CatalogueImage widget. Required image
credits are accessible through **Image info**, which opens a sheet with contributor credit, licence,
source and licence-terms links, plus an AI modification notice where applicable. Missing API flags
retain credits. An explicitly approved `imageAttributionRequired: false` omits the control; only the
backend platform rights-review flow can authorize this. Open Food Facts derivatives retain credits.
Image/source links accept HTTPS without embedded credentials. Image failures keep the neutral bottle
placeholder and do not block receiving.

The core repository now includes a local BiRefNet preparation tool and three pilot before/after
sheets in `catalogue-assets/pilots/`, documented in `tools/catalogue_images/README.md`. It runs outside
the mobile app and sends no photos to an AI API. Native cutout RGB is checked against originals;
white-canvas previews are proportionally resampled. Johnnie Walker 700 ml is ready for human review;
Hennessy 1000 ml and Smirnoff 700 ml require better source photographs for professional publication.
No pilot image has been published or substituted into existing catalogue/business snapshots.

Validation: 33 Flutter tests pass; focused analysis of CatalogueImage and its tests reports no issues.

## QR count follow-through (30 November 2026)

Received bottle QR labels now identify bottles in Bluetooth opening/closing counts. Product barcode
lookup is still a receiving/setup operation; counting scans the individual PourMetrics sticker.
Prepared counts support local stable acceptance, durable retries and background reconciliation.
See [SCALE_TESTING.md](SCALE_TESTING.md) for setup, temporary debug credentials and physical validation.
