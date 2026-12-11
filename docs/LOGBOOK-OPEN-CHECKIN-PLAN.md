# Open a check-in from the logbook table (L2)

Status: built on both apps. Change from the plan: the pane shows only while a row is selected (close button), so the table keeps its width.
Follows [the logbook table plan](LOGBOOK-TABLE-PLAN.md) (L1), which left this out on purpose.

## What it is

On a tablet, tap a row in the check-in table and the check-in opens: photos, details, comments, edit and delete. Today a
row does nothing on iOS, and on Android only the row menu (edit, delete) works.

## Where it opens

In a **right pane beside the table**, the same split the Feed uses (840 pt / 840 dp). The table stays where it is, the
selection stays marked, and the next tap swaps the pane. Nothing is pushed over the table.
Narrow windows and phones keep the list of cards, which is unchanged.

## Which page

The page that already exists, not a new one:

- iOS: `CheckInDetailView`, loaded by id the way `CollectionsView` does it (load, spinner, "Couldn't load this check-in").
- Android: `Route.CheckInPage(id)` shown by `CheckInPage`.

Both need the check-in on the server. So:

- **Uploaded rows** open the page.
- **Rows still waiting or not accepted** have no page yet. The pane shows the check-in's own details from the device
  (title, time, route, status line) and a short note: "This check-in opens in full once it is uploaded." Edit and delete
  stay available, as in the list today.
- Spotted and airport check-ins follow the same rule as flights.

## Rules

- Row tap and keyboard (arrow keys on iPad, Tab/Enter on Android) select a row. Selecting a row again keeps the pane.
- A new sort, search or filter keeps the selection if the row is still shown, else the pane shows "Nothing selected".
- Deleting the open check-in closes the pane.
- Editing from the pane updates the row in the table.
- The row menu on Android stays as it is.
- Own check-ins only. No new server call beyond the page's own load.

## Parity

Same behaviour, same texts, en and de. The only shared rule is "does this row have a page" (uploaded or not). It is one
line on each side; no test vector file needed, a unit test on each side is enough.

## Steps

1. **L2a, iPad.** Selection on the `Table`, `SplitPanes` with the detail page, the not-uploaded pane.
2. **L2b, Android.** Row click and selection in `CheckInTable`, the pane in `AppScreen` (split like Feed), same fallback.
3. Click through on the iPad simulator and the tablet emulator before merging: select, sort, search, delete, edit,
   a not-uploaded row.

## Not in this plan

CSV export, an airline column, opening a flight from a route in the atlas (already works from the atlas panel).

## Open questions for the owner

1. Pane beside the table (recommended), or push the page over the table?
2. For a row that is not uploaded: the short note (recommended), or hide the pane?
