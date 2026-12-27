# MobiCounter — Approved Feature Requirements

Status: Approved by the product owner on 2026-12-27.
Project: Barhate Labs / MobiCounter
Android package: `com.barhatelabs.mobicounter`
Implementation branch: `mobicounter-android`

These requirements were transcribed from the two handwritten notebook pages and confirmed by the product owner.

## 1. Invoice management
- Provide an invoice entry point in the Android app.
- Show today's payments and upcoming/due payments.
- Provide a tap-to-call action beside a customer's name when a phone number is available.
- Generate unique, sequential invoice numbers. The proposed display format is `MC-YYYYMM-00001`; confirm/retain the backend's canonical format during implementation.
- On a saved invoice, provide Print and Cancel actions.
- Keep cancelled invoices in history with a clear Cancelled status; do not hard-delete them.
- Cancelling an invoice must restore the quantities deducted from inventory, exactly once.
- Preserve payment history and prevent further payments against a cancelled invoice.

## 2. Inventory and product setup
- Add an Inventory area where the shopkeeper can view and update stock.
- Product creation must include a selectable unit (for example: pcs, packet, kg, g, litre, ml).
- Capture both purchase/buying cost and selling price for every product.
- Support fractional quantities for weight/volume units where appropriate.
- Keep barcode scanning support for stock entry and checkout.

## 3. Profit and payment reports
- Calculate gross profit using the recorded selling price and purchase cost captured for each sold item.
- Preserve the purchase-cost snapshot on each invoice line so later product-cost edits do not rewrite historical profit.
- Show profit summaries by day, week, and month.
- Show today's and upcoming customer payment dues, including customer, due date, amount outstanding, and call action where a phone number exists.
- Distinguish sales, collected payments, outstanding balances, and gross profit; they are not interchangeable metrics.

## 4. Accounting and safety rules
- Use precise decimal/currency arithmetic for invoice totals and payment balances.
- Validate that payments do not exceed the remaining balance.
- Cancel an invoice transactionally and restore stock once only.
- Exclude cancelled invoices from sales and profit totals while retaining them in invoice history.
- Keep user/business data scoped to the authenticated account.
- Preserve the existing web billing service and production data; mobile work remains on `mobicounter-android`.

## 5. Delivery checks
- Add migration-safe database columns for purchase cost, invoice-line cost snapshots, due dates, and cancellation metadata as needed.
- Add API support for inventory adjustments, due-payment lists, cancellation, and daily/weekly/monthly profit reporting.
- Add Android UI for the above workflows, including print/share invoice output.
- Run Flutter static analysis and Android release build, plus backend tests for stock restoration, cancellation idempotency, payment validation, and profit calculations.
- Publish the release APK as the `mobicounter-release-apk` GitHub Actions artifact after successful checks.

## Source interpretation notes
- “Calling option in front of their name” is interpreted as a call action beside the customer name.
- “Today’s upcoming payment” is interpreted as a due-payment view covering due today and future due dates.
- The handwritten invoice number example is unclear; the proposed `MC-YYYYMM-00001` format is a consistent implementation suggestion, not a confirmed literal from the note.
- The handwritten “buying price and selling” note is interpreted as recording both purchase cost and selling price per product.
