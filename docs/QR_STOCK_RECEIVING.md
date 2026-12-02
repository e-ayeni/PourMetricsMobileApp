# Current receiving policy

The delivery/approval rules in [Controlled stock receiving](CONTROLLED_STOCK_RECEIVING.md) supersede unrestricted confirmation described below. New receipts require an independently approved delivery or an independently approved exception.

# QR stock receiving in Flutter

Updated 20 November 2026. The full cross-system design and API contract are in the backend
PourMetrics repository's `SYSTEM_DESIGN.md`; deployment/manual checks are in `STATION_TESTING.md`.

## Staff flow

Select the venue in Shifts. Inventory → Receive Stock opens a dedicated receiving screen:

1. Choose a stock location and enter the delivery/invoice reference.
2. Scan the manufacturer's barcode on the retail bottle. Confirm the product and bottle size.
   Unknown business barcodes can resolve through the supplied shared library and OFF lookup; a
   business Admin completes missing pricing/calibration first. See [shared catalogue](SHARED_CATALOGUE.md).
3. Attach and scan a different pre-issued PourMetrics QR sticker on each physical bottle.
4. Repeat stickers for identical bottles; scan a new manufacturer barcode to change product/size.
5. Review the bottle list, remove mistakes and confirm the sealed, full-bottle receipt.
6. The confirmed result shows the receipt ID, time, bottles and trading-shift inbound status.

The manufacturer's EAN/UPC normally identifies the product/size, shared by many bottles. It is
not the per-bottle identity and does not contain a universal product catalogue. The PourMetrics
QR identifies one physical bottle. Carton/multipack codes and serialized/GS1 2D payloads need
separate interpretation; this release uses the retail EAN/UPC, Code 128 or ITF-14 value.

For an unknown/unreadable barcode, select an existing catalogue product/size and enter a reason.
Unknown codes are saved in the receipt but do not silently update the product's barcode mapping.
An admin must set up a missing product first. Scan source selection is injected for widget testing;
production uses mobile_scanner and supports typed fallback for manufacturer and QR values.

## Permissions

`receivingAccessProvider` resolves current venue capabilities from the API. Inventory hides receiving
and management actions when unavailable. Reopen inventory or use Refresh inventory and access after
an administrator changes a grant. Direct screens check access again. The API remains authoritative.

- Admin: receive and manage permissions at active venues in their business.
- Manager with this venue's management grant: receive and authorize staff in this venue.
- Manager or Viewer with this venue's receiving grant: receive only.
- Manager or Viewer without a grant: cannot receive.

Inventory → Receiving permissions lets business admins delegate management to Manager accounts.
Management implies receiving. Delegated managers cannot create management grants, modify delegated
managers/business admins, or edit another venue. These grants do not grant general Viewer access
to stocktake, pricing or administration endpoints. The receiving catalogue returns identity/size.

For new staff, business admins use Profile → Team to invite a named Manager or Viewer, then grant
receiving for the required venue. Team controls use the backend's Admin/Manager/Viewer enum and
its invite, role-update and deactivation routes. Platform label issuance remains in the web admin.

## Confirmation and accounting

Scanning/staging does not reserve or consume stickers. On confirmation the backend revalidates
current permissions, active product, barcode match, destination and every sticker. One transaction
creates the immutable receipt, bottles, Applied labels and audit. Receipt limit: 200 bottles.
If the destination has a Trading shift, each full bottle creates one Inbound adjustment at the
catalogue volume. Opening/Closing counts block receiving into that location. Receive into another
storage location or finish the count. A version guard prevents receipt/shift-opening roster races.

Before HTTP submission, ReceivingRepository saves the exact UUID command in SQLite CacheStore,
keyed by user and venue. A failed local write prevents submission. Connection/server errors retain
it across app restarts. The screen locks the submitted command and offers identical confirmation
retry; the backend returns the original receipt without duplicate stock. Success clears the local
pending command. Definitive 400/403/409/422 responses release it for correction.

Receiving currently requires connectivity to validate access/catalogue/stickers and confirm. It
uses no general offline mutation queue and performs no automatic background confirmation. Draft
scans before submission remain in memory. These limits are separate from the planned offline
shift-count acceptance/synchronization design. No routine storage-status badge is shown.

## Code and verification

- `lib/features/receiving/data/receiving_repository.dart`: capabilities, catalogue, QR checks,
  grants, durable pending commands and confirmation.
- `lib/features/receiving/presentation/receive_stock_screen.dart`: product confirmation, unique
  sticker staging, receipt review and recovery.
- `lib/features/receiving/presentation/receiving_permissions_screen.dart`: venue receiving grants.
- `lib/features/inventory/presentation/barcode_scanner_screen.dart`: separate manufacturer and QR
  scan formats, titles and typed fallback.
- Routes: `/inventory/receive-stock` and `/inventory/receiving-permissions`.

```sh
flutter test
flutter analyze lib/features/receiving lib/features/inventory/presentation/barcode_scanner_screen.dart lib/features/users/presentation/users_screen.dart
flutter build apk --debug
flutter build ios --simulator
```

Apply the backend's QrStockReceiving migration before using this client. Phone-camera tests on
real manufacturer labels, curved/condensed QR stickers and end-to-end production PostgreSQL
concurrency checks remain pilot acceptance work. No live venue grants or receipts are seeded.
