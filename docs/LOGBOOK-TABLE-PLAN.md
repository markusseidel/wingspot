# Logbook as a table on tablets (L1)

Status: built on both apps (L1a to L1c); opening a check-in beside the table is [L2](LOGBOOK-OPEN-CHECKIN-PLAN.md), one change from the plan: a row does not open a page in a right pane, because the history has no page for a check-in yet (iOS rows are not tappable today, Android rows have an edit and delete menu, which the table keeps). Opening a check-in beside the table is a separate step.
Part of the tablet work, see [the atlas and tablet plan](ATLAS-AND-ANDROID-TABLETS.md).

## What it is

On the iPad and on Android tablets (wide windows) the check-in history is a table: one row per check-in, columns you can
sort, and a filter on top. On a phone nothing
changes: it stays the list of cards.

## Where it lives

Today the list is `CheckInHistoryView` (iOS, "Check-in history", reached from Profile) and the history screen on Android.
Both list `LocalCheckIn` rows, newest first. The table replaces only the list part, only when the window is wide
(840 pt / 840 dp, the same switch as the two-pane Feed). Same data, same sync marks, same empty state.

## Columns

Date and time, Route or airport, Flight number, Registration, Aircraft type, Distance (flown only), Status (uploaded,
waiting, not accepted). Kinds that have no value leave the cell empty. Airline is left out: we do not store it.

## Rules

- **Sort:** tap a column header. Date is the default, newest first. Same order on both apps, ties by date.
- **Filter:** a search field (registration, flight number, airport code, type) and a kind picker: All, Flown, Spotted,
  Airport. A year picker, the same years as the atlas.
- **Totals line** under the filter: "123 check-ins" for what is shown. No new statistics.
- **Own check-ins only.** Nothing from friends, no new server call, nothing leaves the device.
- Selection is kept when the sort or filter changes, if the row is still shown.
- Distance is the shortest way (great circle) for flown rows, as in the atlas. Real tracks are not used for the column.
- Reduce clutter: no editing in the table. Edit and delete stay in the detail page.

## iOS

SwiftUI `Table` with `KeyPathComparator` sort and a selection, inside the existing `SplitPanes`. Rows reuse
`CheckInRow`'s title and detail rules so a row reads the same as today. Compact width keeps the `List`.

## Android

A `LazyColumn` with a sticky header row, columns as weighted `Text`s, and header taps that set the sort. Selection and the
pane use the same split as Feed and Explore. Narrow windows keep today's list.

## Parity

The same columns, the same sort keys, the same filters, the same wording. Strings en/de on both. A small shared rule
(filter by text, kind and year; sort by key) is written once in `core` and once in `WingspotCore`, with a test vector file
in `contracts/test-vectors` so the two cannot drift.

## Steps

1. **L1a, rules and vectors.** Filter and sort in both cores, with the vectors. Tests only.
2. **L1b, iPad table.**
3. **L1c, Android table.**
4. Docs and the tester text. Screenshots on iPad and the tablet emulator before merging.

## Not in this plan

Export to CSV (a separate idea: a share button on the table would be small, ask first), airline column, editing in place,
columns the owner can hide, friends' logbooks.

## Open questions for the owner

1. Is "Check-in history" the right place, or should the table also show on the Atlas tab next to the globe?
2. CSV export of the shown rows: yes or no?
