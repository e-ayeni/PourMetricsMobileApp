# Stable Bluetooth count acceptance and mobile screen cleanup

Implemented locally, 2 December 2026. No APK or deployment is included.

## Bottle-count flow

1. Connect the assigned scale and observe a fresh empty platform.
2. Scan the bottle QR, then place that bottle on the scale.
3. A fresh LeFu locked/completed event with a valid bottle weight makes the count ready immediately. The phone vibrates before showing **Accept & Next**. There is no additional four-reading delay for that event.
4. The user taps **Accept & Next**. The app freezes the exact accepted weight, calculated ml, bottle identity, scale context, event timestamp, stability evidence and user acceptance time before awaiting storage. Receiving the stable signal alone does not save a count.
5. Acceptance is written durably to account-scoped local storage. The user removes the bottle; the real empty-platform observation completes its evidence. Background sync uploads it, including after an internet outage. Later BLE packets cannot rewrite the accepted measurement.
6. The API validates the signed count context, current permissions, bottle/location/calibration, source observations and timestamps before updating the count. Retries are idempotent and server conflicts remain reviewable.

Movement/process events, invalid/overloaded weights, stale readings, expired count preparation or a wrong/disconnected scale remove readiness. Once this capture has observed firmware stability support, a later moving signal cannot bypass that status using a stable-looking average. No cached weight is copied into fake observations.

## Evidence sent to the database

The additive request property `stabilityMethod: "ScaleLocked"` identifies the fast path. Its samples collection contains exactly one genuine observation with `scaleStable: true`. Empty-before and empty-after observations remain required. The stored count weight comes directly from that observation; volume is independently recalculated by the API using the bottle calibration. Receipt evidence and the audit record retain the stability method and reported stable status. The existing receipt/session/sample relationships retain operator, scale, bottle and timestamp context.

The stable status is reported by the authorised mobile SDK integration; it is not cryptographic hardware attestation. The API checks evidence consistency and authorisation rather than independently observing the radio packet.

Older/fallback `ObservationWindow` counts still require four actual observations, a 1.5 g spread, 0.4–5 seconds between observations and a 1–15 second total span. The wider span accommodates LeFu's duplicate suppression. Latest evidence is still required to be fresh (under three seconds). Missing mode on older commands defaults to this path. Default/absent added fields are omitted from canonical JSON serialization, preserving already-saved legacy receipt hashes. Native-stable counts do not manufacture four copies to satisfy the older contract.

## Why the old count was stuck

The installed Android `ppbluetoothkit:4.6.13` parser suppresses unchanged advertisement payloads for more than 2500 ms. Four identical callbacks at 2.6-second intervals span 7.8 seconds, exceeding the former app/API five-second limit. A regression test reproduced that failure.

The same SDK has a faster genuine indication: the 22-character Hamburger packet branches dispatch moving status `01` to `processData` and locked status `00` to `lockedData`. The bridge maps that to measurement state 10 and Flutter `ScaleReading.completed`. A change in status changes the payload, bypassing identical-payload suppression. The application now uses that existing signal instead of ignoring it. Firmware settling/transmission time still needs measuring on the physical scale; no one-to-two-second hardware claim has been verified.

## Screen changes

- Counting shows one compact scale connection row, the identified bottle, one weight display, remaining ml and the current instruction.
- Setup instructions, zeroing and checklist refresh are under **Scale help**. They remain accessible rather than being repeated during every bottle.
- Count stage/progress is shown once. Checklist rows show product and count; tapping a row reveals the full QR identifier instead of displaying long identifiers throughout the list.
- Weight/calibration errors and stale readings are shown when relevant. User confirmation, removal and sync-conflict handling remain explicit.
- Receiving guidance is under **Receiving help**, with shorter action labels and repeat-bottle instructions. Delivery and exception approval rules are unchanged.

## Verification and release order

The backend suite passed 105 tests and Flutter passed 88 tests, including exact native weight storage, no save before tap, vibration/readiness, movement/staleness/disconnection rejection, an immutable acceptance during BLE disconnection, old four-reading payload compatibility, duplicate retry handling and offline persistence. The native bridge callback tests also verify immediate forwarding of completed status.

Deploy the matching API before distributing a new mobile build: the currently deployed API requires the older four-observation contract. No schema migration is required. Existing app builds remain compatible with the updated API. Physical testing of the user's CK809/LFSc firmware remains necessary after a release.
