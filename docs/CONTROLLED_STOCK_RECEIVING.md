# Controlled QR issuance and stock receiving

Implemented 2 December 2026. This document supersedes earlier descriptions of unrestricted QR stock receiving.

## Purpose and trust boundary

A registered QR sticker identifies a physical bottle; possession of a sticker does not authorise adding inventory. Businesses issue their own stickers without contacting PourMetrics platform support. Expected supplier deliveries authorise specific products, bottle sizes and quantities. Unexpected stock requires a recorded decision by another authorised person before it becomes inventory.

The controls prevent a receiver from approving their own exception, including administrators. They cannot prove the contents or origin of a physical bottle. An authorised approver must check the supplier invoice, physical delivery, seals and bottle identity. Copied stickers, substitution and collusion remain physical risks. Secure unused stickers and review the audit trail. Seeing a QR preview also exposes its identifier; the print permission controls official bulk exports, not the ability to photograph a code.

## Staff setup

Business Admin assigns business-wide permissions in Team → Permissions. Existing venue-specific receiving grants also remain required. Use at least two separate staff accounts: one approving purchases/exceptions and another receiving stock. Never share these accounts.

| Permission | Capability |
| --- | --- |
| `qr.view` | View the business's registered QR batches, samples and label states |
| `qr.issue` | Generate previews and confirm new batches for this business and venue |
| `qr.print` | Download audited PDF/CSV exports, including reprints |
| `deliveries.view` | View expected deliveries and the stock-control audit |
| `deliveries.manage` | Prepare delivery drafts with supplier, reference and product quantities |
| `deliveries.approve` | Approve a draft or close an approved delivery, with a reason |
| `receiving.exceptions.approve` | Approve or reject another receiver's exact pending request |
| `stock.receive` | Receive stock, subject to the existing venue receiving grant |

Admin/SuperAdmin retain all permissions. Manager defaults include QR/delivery viewing, but do not include QR issuance/printing, delivery preparation/approval or exception approval. Grant these explicitly when appropriate. Custom permission sets replace defaults; existing custom sets do not automatically gain new permissions. `labels.manage` manages purchased RFID IDs and does not grant QR controls. See [RFID registration](RFID_REGISTRATION.md).

A delivery preparer may also approve its draft if granted both permissions. The person who approved the delivery cannot receive against that approval. A receiver cannot approve or reject their own exception, even with Admin rights. An independent exception approver may explicitly approve a departure from delivery limits; that decision is recorded.

## End-to-end process

1. **Issue stickers:** business web → QR labels, or Flutter → Stock → Deliveries & QR labels → QR labels. Choose venue, reference, quantity and label dimensions on web (Flutter uses 40 × 40 mm). Generate and review the preview, then explicitly register. Previews expire and do not create usable labels. Confirmation is bound to the generating user and business. Identifiers use cryptographic randomness, not sequential numbers.
2. **Print:** authorised staff open the batch and download the PDF or supplier CSV. QR content and readable text contain the same unique identifier. Export/reprint events are audited. Flutter shows actual QR samples and opens the authenticated web batch for printing/export; it does not send an access token in the URL. Web sign-in may be required.
3. **Prepare delivery:** web → Deliveries, or Flutter → Stock → Deliveries & QR labels → Deliveries. Enter supplier, purchase/delivery reference and exact product/bottle-size quantities. The backend snapshots the product names and bottle volumes from the business catalogue. Draft quantities cannot be edited in this release; prepare a new draft if wrong. An approved delivery can be closed to stop further normal receipts.
4. **Approve delivery:** an authorised purchaser/owner checks the order and records a reason. The delivery becomes Approved. Another authorised staff member receives it.
5. **Receive:** Flutter → Stock → Receive stock. Select venue, stock area and approved delivery. Review expected products and remaining quantities. Scan each manufacturer's barcode, confirm its product and size, then scan an unused PourMetrics QR sticker. Review all bottles and confirm. The backend checks the barcode identity, venue ownership, label state, approved product/bottle size and remaining allowance before creating bottles.
6. **Handle exceptions:** unplanned deliveries, excess quantities, changed bottle sizes or unknown/missing manufacturer barcodes use Request exception approval with a reason. Manual identification also needs its own reason. The immutable request reserves its stickers but creates no bottles, stock balance or inbound shift movement. The receiving result explicitly says it is awaiting independent approval.
7. **Independent decision:** a different authorised person opens Exceptions in web or Flutter and reviews the exact reference, products, barcodes, QR identifiers, receiver and reason. Approval requires a reason and atomically creates the inventory/receipt. Rejection requires a reason, releases the stickers and leaves inventory unchanged. To correct a pending request, reject it and submit a new request; approvers cannot silently change its stock lines.
8. **Count:** only accepted stock appears in opening/closing counts. An accepted receipt during Trading records inbound movements. Receiving into a location during an active opening/closing count is blocked; finish the count first. If approval is delayed until a count is running, finish that count before retrying approval. Pending physical bottles should be kept separate until accepted.

Manufacturer barcodes identify a product/pack size, not a unique bottle or its authenticity. Unique PourMetrics stickers identify individual bottles. A known barcode that contradicts the selected product is rejected, including exception requests. Unknown/missing barcodes require manual identification and independent approval.

## Backend enforcement and data

- `ApprovedDeliveries`: tenant/venue, supplier/reference, immutable product/quantity/size snapshot, creator, approver, timestamps, status and concurrency version.
- `ReceivingExceptions`: exact canonical receipt payload/hash, original receiver, reason, decision actor/reason/timestamps and state. Tag reservation points to this request.
- `StockReceipts`: optional delivery and exception links; accepted bottle details remain immutable.
- Remaining allowances count historical accepted receipts, including approved exceptions linked to the delivery. Retiring/moving bottles does not replenish the delivery allowance. An approved exception can exceed it by explicit independent decision; normal receipts cannot.
- Serializable transactions, delivery/location versions and label reservation concurrency protect against simultaneous receipts consuming the same remaining quantity or QR code. A conflict returns 409; reload and retry the identical receipt.
- Pending, accepted and rejected states cannot produce duplicate inventory on network retries. Flutter retains the original receipt ID, payload and operation in account/venue-scoped storage after an uncertain response. A retry of an exception stays an exception. Receiving still needs server validation; this is not unrestricted offline stock authorisation. Existing offline count acceptance/sync remains unchanged.
- Current permissions, active users, tenant, venue and receiving rules are checked server-side. Revoking receiving access prevents a pending request from being accepted until authorisation is resolved.
- Direct new-bottle creation through `POST /bottles` returns 409 and directs clients to controlled receiving. Old mobile registration routes now lead to Receive stock. RFID registration/linking does not bypass QR receiving approval.
- Existing bottles and receipts are preserved. Exact retries of already accepted legacy receipts remain valid. New requests from older apps without an approved delivery must use the updated app/exception flow.
- Audit events cover issuance, confirmation, PDF/CSV exports, delivery creation/approval/closure, exception request/approval/rejection and accepted stock. Web exposes the most recent 200 stock-control events for the venue. This is an application audit trail, not an externally immutable ledger.

## API

All paths below are under `/api/v1`; authentication and permissions are mandatory.

| Method/path | Behaviour |
| --- | --- |
| GET `qr-batches`, GET `qr-batches/{id}` | Business-scoped batches/details |
| POST `qr-batches/preview`, POST `qr-batches/confirm` | Preview/review/registration; cross-business options rejected |
| GET `qr-batches/{id}/pdf`, GET `qr-batches/{id}/csv` | Separate print permission, audited exports |
| GET/POST `receiving/deliveries` | List venue deliveries/create draft |
| POST `receiving/deliveries/{id}/approve` or `/close` | Decision reason and expectedVersion required |
| GET `receiving/delivery-products` | Business product choices for delivery setup |
| POST `receiving/receipts` | Normal receipt requires deliveryId and available allowance |
| GET/POST `receiving/exceptions` | List own requests (approvers see all)/submit exact receipt plus reason |
| POST `receiving/exceptions/{id}/approve` or `/reject` | Independent decision with reason |
| GET `receiving/audit` | Venue control history |

Platform QR endpoints remain available to platform administrators. Business QR endpoints derive the business from the authenticated session; a supplied organisation cannot widen access.

## Migration and verification

EF migration `20261202115155_ControlledStockReceiving` creates delivery/exception tables, receipt links and tag reservations. Deploy the API/migration before the new clients and back up the database first. It does not rewrite existing inventory.

Automated tests cover: unauthorised issuance/printing and cross-tenant access; preview ownership; immutable expected quantities; self-receiving/self-approval denial; excess and manual receipt rejection; pending reservations without inventory; independent approval/rejection and retries; simultaneous receipts competing for the last allowance; closed legacy creation paths; React approval/QR permissions; Flutter independent decisions and uncertain-response retries. Physical supplier checks and scanning printed stickers on a phone remain operational acceptance checks.
