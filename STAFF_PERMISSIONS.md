# Business staff permissions and mobile task navigation

## Scope

Staff operational permissions apply across the business. Existing venue-specific receiving rules are still required in addition to `stock.receive`. Venue subscriptions still control continuous monitoring. Device and POS machine authentication remains separate.

The canonical catalogue is `PourMetrics.Shared/Permissions/PermissionContracts.cs`. It defines 31 permissions covering inventory, receiving/movements/adjustments, bottle retirement, empty-bottle measurements, labels, devices, counting, approval/overrides, reports/export, live monitoring, alerts, POS, sales imports, venues/areas and table service.

Roles are starting presets. Admin and platform SuperAdmin retain their full operational access. Manager has the operational preset but needs an explicit grant to manage devices, configure products/pricing, manage labels, configure alerts, manage POS or manage venues. Viewer starts with inventory read access. Existing venue-specific receiving grants are preserved for users using role defaults.

Administrators assign custom permissions through Team → Permissions in React or Flutter. A custom set replaces the role preset; an empty set removes operational access. Restore role defaults removes the custom set. Changing a role also restores its defaults and revokes sessions. Team administration and permission assignment remain administrator-only; platform operations remain platform-only. Users cannot change their own permission set. Granting operational permissions does not grant user administration.

## API and audit

- GET `/api/v1/users/me/permissions`: current effective permissions.
- GET `/api/v1/users/permission-catalogue`: administrator permission definitions.
- GET/PUT `/api/v1/users/{id}/permissions`: tenant-scoped access management. PUT accepts `expectedVersion` and `permissions`; null restores defaults.
- GET `/api/v1/users/{id}/permissions/audit`: administrator-only change history with actor, target, timestamp and before/after effective sets.

A stale version returns 409. Unknown permission codes, administrator target edits, self edits and cross-tenant targets are rejected. Every protected operational HTTP request checks current database permissions, not a permission list supplied by the client. New operational controller actions without an explicit access declaration fail closed. Existing tenant, venue and subscription checks continue to apply.

Realtime subscriptions are partitioned by pour/device/alert permission; existing connections are checked every five seconds and disconnected when their access is revoked. The React client refreshes effective permissions on focus and every minute while visible, and reconnects realtime when they change. These background reads do not record session activity.

Flutter can use an account-scoped cached permission response while offline. Permission revocation cannot reach a disconnected phone immediately; uploads are reauthorised by the server and denied work is not silently applied. Existing offline audit and session limits still apply. Read permissions currently expose the existing inventory/report response fields; this release does not introduce field-level financial redaction.

## Mobile navigation and scale setup

Stock shows labelled actions for Receive stock, Find liquor, Empty-bottle weight, Stock areas and Receiving access when authorised. The old icon-only inventory toolbar and duplicate Add Product actions have been removed. The bottom tab is called Stock.

Devices shows a labelled Add device button above the device list, including when loading the list fails. It opens a choice of Bluetooth scale or PourMetrics coaster. Without `devices.manage`, the screen explains the restriction. Using an assigned scale for a count needs `counts.perform`, not administrator status. Scale registration needs `devices.manage`.

The role decoder accepts both short JWT `role` and the API's full URI role claim. Secure-storage startup repairs cached roles from the saved token. Both Admin and SuperAdmin can see device setup; managers can be granted device management without becoming administrators.

Stock areas are named places inside a venue, such as Main Bar and Store Room. Empty-bottle weight is the dry bottle weight subtracted from the gross scale reading before conversion to ml. These tasks have separate screens. Empty-bottle measurement keeps the existing Bluetooth-first capture, stability vibration, manual fallback reason and audit history.

## Verification and physical test

Automated checks cover grant/revoke without a new JWT, conflict handling, forbidden assignment/escalation, audit history, role decoding, device chooser, stable-read vibration, count approval separation and existing offline count/tare flows. Physical Bluetooth reception still requires the user's CK809/LFSc scale.

Install Android release version 1.0.0+3 over the existing test app. Sign in as business admin, open Devices → Add device → Bluetooth scale. Turn on the scale, select grams using its physical button, allow Android Bluetooth/Nearby Devices permissions, and choose LFSc. Save it against the venue. The LeFu app must not hold the scale connection. The server supplies the existing LeFu credentials/configuration; no keys are added to this APK. Then use Stock → Empty-bottle weight or Shifts to verify stable readings and vibration.

## Bluetooth permission configuration checked

Android declares legacy Bluetooth permissions through SDK 30 and scan/connect/advertise permissions for newer versions. Location permissions are capped at SDK 30. The scale scan flow requests runtime permissions before discovery. LeFu checks scan/connect/advertise on Android 12 and later; older versions check location permission and location services. The merged release manifest includes these entries.

iOS Runner Info.plist includes NSBluetoothAlwaysUsageDescription and NSBluetoothPeripheralUsageDescription. The native LeFu SDK handles CoreBluetooth authorisation. This is a source/configuration check, not an iPhone hardware test.

App-level Manage devices permission is independent of OS Bluetooth permission: both are needed to register a scale. Flutter refreshes the staff permission response when returning to the foreground and when refreshing Devices.

## QR issuance and receiving approval

See [Controlled stock receiving](docs/CONTROLLED_STOCK_RECEIVING.md). Stock → Deliveries & QR labels provides delivery setup/approval, independent exceptions and QR batches. Existing venue receiving grants remain required.

## Purchased RFID tags

Stock → RFID tags registers actual purchased hardware IDs and links them to received bottles. `labels.manage` is displayed as Register and link RFID tags. See [RFID registration](docs/RFID_REGISTRATION.md). Managers need an explicit grant.
