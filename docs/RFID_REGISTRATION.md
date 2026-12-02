# Purchased RFID tags and continuous monitoring

Updated 2 December 2026.

RFID tags contain physical identifiers encoded in the purchased hardware. PourMetrics registers those IDs; it does not generate or program RFID chips. The former count-based ID generator has been removed, including from the older API path. Generated printable QR labels remain a separate feature for stock receiving/counting.

## Who manages RFID tags?

Platform admins and business admins can register purchased IDs. Authorised business staff can do so with the existing business-wide `labels.manage` permission, now displayed as **Register and link RFID tags**. Managers do not have this permission by default. Existing custom permission assignments continue to apply. Business access remains tenant-scoped; platform admins can select the destination venue across businesses. RFID administration does not grant purchase approval, exception approval or user administration.

This avoids a platform support step for every purchased batch. A tag registration alone creates no bottles and no stock allowance. An unauthorised physical bottle cannot be accepted simply by registering a tag: first receive the bottle through the approved delivery/independent exception process described in [Controlled stock receiving](CONTROLLED_STOCK_RECEIVING.md).

## Operational flow

1. Buy compatible RFID stickers. Obtain actual IDs from the supplier or a compatible RFID reader/coaster. Compatibility depends on the coaster reader's frequency/protocol; an arbitrary NFC sticker is not automatically compatible. Camera barcode scanning cannot read an RFID chip. No phone NFC/UHF driver is added by this change.
2. Web → **RFID tags**. Select the business venue, supplier/batch reference and paste actual IDs, one per line. Flutter → Stock → **RFID tags** uses the currently selected venue and the same registration rules. Review IDs before registration. Neither interface offers a generated-ID count field.
3. Receive liquor through approved QR stock receiving. This establishes the bottle's stock identity, supplier reference and approved quantities.
4. Attach an unused registered RFID sticker to that physical bottle. Web: select the unused RFID ID and received bottle (product + QR identifier), then confirm. Flutter: select the unused RFID ID and scan the bottle's PourMetrics QR, or select the received bottle, then confirm the link.
5. The venue must have continuous monitoring active before linking. RFID stickers may be preregistered before activation. Registering labels or buying hardware does not activate the subscription.
6. Place the bottle on the coaster. The reported RFID UID resolves through the registered tag's BottleId association to the same received bottle. Its QR identity remains unchanged for opening/closing counts. Removing the bottle uses this same association to clear its coaster assignment.

Business admins can register tags to their own venue; ordinary staff cannot invent a new tag through a stock-count screen. Known tags from another venue, QR identifiers sent as RFID, unknown IDs and consumed/retired tags are rejected by coaster placement handling. Hardware testing must still confirm the real coaster reports the same UID representation.

## Validation, audit and lifecycle

Registration accepts 1–1000 supplied IDs, a reference and optional notes. It preserves leading zeros and byte order. IDs are trimmed and uppercased; colon/dash separators are removed from hex-only IDs so common reader formats match. Do not convert between decimal/hex or reverse byte order when importing: use the actual reader's identifier. Duplicate IDs within a batch or already registered anywhere are rejected; there is no silent partial import. IDs must use ASCII letters/digits or colon, dash or underscore, up to 100 characters.

Linking requires an unused RFID record and an active bottle with an applied QR identity from stock receiving, both in the same business/venue. Pending receiving exceptions have no bottle to link. A tag cannot be reassigned to a different bottle. Only one non-retired RFID tag may be linked to a bottle. Linking is idempotent for the identical tag and bottle; transaction conflicts return 409. An existing coaster assignment must be removed before changing an RFID link.

Registration and linking record the actor, venue, timestamp, actual IDs, batch reference and bottle/QR association in the receiving audit. The QR and RFID records share BottleId; no duplicate bottle is created. Existing tag retirement remains available through the RFID retirement API for damaged/lost tags. Consuming a bottle marks all its active labels consumed so neither QR nor RFID can authorise reuse. RFID reconciliation/anomaly reports now filter RFID records and do not count QR stickers as missing coaster tags.

These are accountability controls, not proof that a bottle contains authentic liquor. Shared credentials, dishonest independent approvers, copied/cloned tags or physical substitution still require supplier checks, controlled label storage and periodic physical review.

## API and compatibility

- POST `/api/v1/rfid-tags/batches`: `{venueId,batchReference,notes,uids:[actual IDs]}`. Count is rejected.
- GET `/api/v1/rfid-tags/batches`, GET `/api/v1/rfid-tags`: optionally filter by venue; only RFID records are returned.
- GET `/api/v1/rfid-tags/bottles?venueId=...`: received active bottle choices and existing RFID links.
- POST `/api/v1/rfid-tags/{uid}/link`: `{bottleId}`. Requires `labels.manage`; continuous entitlement is checked server-side.
- PUT `/api/v1/rfid-tags/{uid}/retire`: existing RFID retirement operation.

The older `/tags` and `/tags/batches` API aliases use the same physical-ID validation. They cannot generate IDs or list/retire QR labels. No database migration is required: the existing tag-to-bottle relationship supports both label kinds.

Verified with API integration tests for real-ID registration, permission denial, duplicate IDs, blocked count generation, acceptance prerequisites, one-RFID-per-bottle, repeat linking, QR identity preservation and coaster placement/removal; web and Flutter tests exercise registration and linking. Physical RFID/coaster hardware is not available to the automated tests.
