# Your year in review: plan

Date: 2026-11-29. Status: plan only, nothing is built. The open decisions are in section 15.

A personal look back at the year, like Spotify Wrapped: a few full-screen cards you swipe through, and one picture to share.

## 1. Goals

- Give every user a reason to look at their logbook in December.
- Make a picture people like to share. It shows the Wingspotted name.
- Work offline, from the check-ins on the phone. Nothing new is collected or uploaded.
- Same cards, same numbers and same look on iOS and Android.
- Keep it basic.

## 2. Version 1 in short

| In | Out (see "Later") |
|---|---|
| Up to 6 still cards, swiped by hand | Music, animations, auto-play |
| One share picture in story size | A share picture for every card |
| The current year in December, the same year in January | A list of past years |
| Works without an account (no badge card then) | Comparing with friends, rankings ("top 5 %") |
| English and German | More languages |
| A server switch to turn it on and off | Push notification, Feed card with a button |

**Name:** "Your 2026" as the title, "Your year in review" as the row that opens it. German: "Dein 2026" and "Dein Jahresrückblick". Don't use "Wrapped": it is Spotify's name for its feature (we have not done a trademark check). [CONCEPT.md](CONCEPT.md) §6.2 still says "Wingspot Wrapped".

**Relation to other plans:** [EXTENDED-STATS.md](EXTENDED-STATS.md) lists a year in review as step 4 and as a Pro feature. This plan builds it first and on its own, without the rest of that view. What we write here (the year filter, the shared test file) can be reused there.

## 3. What exists today

| We need | Today | Work |
|---|---|---|
| Counting check-ins | `CheckInStats` (iOS), `CheckInStats.of` (Android) | Feed it the check-ins of one year |
| Most seen aircraft, type, airport | `Collections` on both apps, with a fixed tie order | Feed it the check-ins of one year |
| Distance between airports | `kilometres(coordinate:)` | None |
| Real flown distance | `FlownRouteStats.byYear`, from KML routes saved on the phone | None |
| Countries | The reference data has `country_code` per airport (`contracts/refdata/schema.sql`) | **Neither app reads it.** Add a small lookup on both. No schema change |
| Type names | Reference data. Only about 30 types are published | Fall back to the ICAO code |
| Badges and level | `GET /v1/me/progress`, cached on the phone, signed in only | Filter by `unlocked_at`, see 6.6 for the limits |
| Share picture | Share cards, 1080 × 1350, one headline and one figure, with name and invite code | **New layout**, 1080 × 1920, several numbers |
| Swiping pages | SwiftUI `TabView` page style; `HorizontalPager` is already used on Android | None |
| Server switch | `feature_flags` in the config call, read by both apps | A new flag `year_review` |

## 4. Things that change the numbers

Read this before section 6. Each point would make a card wrong if we missed it.

### 4.1 A flight adds two airport visits

Saving a flight also saves a "departing" and an "arriving" airport check-in. A simple count shows one flight as **3 check-ins and 2 airport visits**.

**Rule for the review:** these automatic visits don't count as check-ins or visits. An entry is an automatic visit when all of this is true:

1. It is an airport check-in with the reason "departing" or "arriving", and
2. either it is linked to a flight (`flightID`), or it has no link and a flight has the same time and uses that airport as start or end.

The second part is needed because older visits, and visits fetched from the server, have no link. Both apps already use this rule when a flight is edited (`updateFlown`). Android also uses it on delete.

The automatic visits **stay in** for airports: the airport count and "most visited airport". That way a flight's two airports count once each, as in Collections today.

**Result:** the total in the review is lower than "Check-ins" on the Profile tab for anyone with flights. This is decision 1.

### 4.2 Entries with only a day

A backdated check-in without a time is stored at midday and marked (`timeKnown` is false). It counts for the day and the month. It must never be used for anything about the time of day. Version 1 has no time-of-day card.

### 4.3 Which year an entry belongs to

- The date of the flight or sighting (`occurredAt`), not the day it was typed in. So imported and backdated entries land in the right year.
- Year, month and day come from the **Gregorian** calendar in the phone's current time zone. Say Gregorian in the code: an iPhone can be set to another calendar.
- Flights are not shifted to airport local time. The app doesn't have it.

### 4.4 Which entries count

- Check-ins the server refused don't count (as on the Profile).
- iOS also leaves out check-ins of another account and counts those made signed out.
- **Android problem, found while checking this plan (from reading the code, not tested):** the Android database does not store which account a check-in belongs to, and signing out keeps the check-ins. If a second account signs in on the same phone, its numbers include the first account's entries. Check-ins that were still waiting to upload would also seem to go to the second account. This affects the Profile numbers today, not only the review. It needs its own test and fix (see 12, step 0).

### 4.5 Not every check-in is on every phone

The app fetches your check-ins from the server **once** per account and phone. Check-ins made later on a second device don't arrive. So two phones can show two different reviews. Version 1 says "From the check-ins on this phone" on the last card. A fresh fetch is in "Later", because it must not bring back deleted entries.

### 4.6 2026 will look thin for many people

The app is young. Many testers only have a few weeks of check-ins, plus what they backdate or import.

- The review must look good with little data: leave cards out instead of showing zeros.
- "New this year" is meaningless without older entries (see 6).
- The review should invite people to fill in their year: "Missing flights? Add earlier ones or import KML files." Both features exist already. This may be the most useful side effect of the review.

## 5. When it shows and where it opens

### 5.1 Season

| Date (phone's time zone) | What shows |
|---|---|
| Before 1 December | Nothing |
| 1 to 31 December | The current year, with the line "so far" |
| 1 to 31 January | The past year |
| From 1 February | Nothing |

The numbers are worked out each time the review opens, so a new check-in shows up at once.

### 5.2 Server switch

- A new flag `year_review` in `app_config.feature_flags`.
- **A missing flag means off.** This is the normal rule. (The KML switches are the exception: there, missing means on.)
- The review shows only when the flag is on **and** the date is in the season.
- The apps remember the last answer, so it works offline afterwards.
- Turning it on or off is a change on the production database. It happens only on the owner's yes.
- For testing, debug builds get a way to force the flag and a date. Release and beta builds don't.
- Beta testers get the real flag, so it has to be on while they test. Only builds with this feature read it.

### 5.3 Entry points

- **Profile, signed in:** a highlighted row "Your year in review" under the numbers.
- **Profile, signed out:** a button with the same text, shown when there is at least one check-in.
- **Telling people:** the existing announcement card in the Feed. No code needed. It has no button, and older app versions see it too, so the text must say to update: "Your 2026 is ready: update the app and open your Profile."
- No push notification in version 1.

### 5.4 Too little data

If the year has **fewer than 5 check-ins** (automatic visits not counted), the row opens one friendly page instead of the cards: "Your 2026 is just getting started", with the buttons "Check in" and "Import KML files". The second one is hidden when the KML import is switched off.

## 6. The cards

Rules for all cards:

- "Entries" below means the counted check-ins of the year **without** automatic visits, unless a card says otherwise.
- A line without data is left out. A card without any line is left out. **Never show a zero as a result.**
- When two things tie: the higher count wins, then the most recent, then the name in alphabetical order. This is the order `Collections` uses.
- A "most …" line needs a count of **at least 2**. "Most seen: D-AIXP (1 time)" says nothing.
- "New this year" lines show only when the logbook has at least one entry **before** 1 January. Without that, everything would be new.
- Distances follow the km, mi or NM setting.

### 6.1 Card 1: Your year

| Line | Rule |
|---|---|
| "Your 2026" ("so far" in December) | Title |
| Check-ins | Number of entries (big number) |
| Spotted, flights, airport visits | The three parts. A part with zero is left out |
| Days out | Different calendar days with at least one entry. Needs 2 |
| Busiest month | Month with the most entries. Needs entries in 2 months |

Shown when: the review opens (5 entries or more).

### 6.2 Card 2: Your flights

| Line | Rule |
|---|---|
| Flights | Number of flights |
| Distance | `kilometres()` on the year's flights, so it adds up like the Profile (big number) |
| Compared with the Earth | Distance ÷ 40 075 km: "1.4 times around the Earth". Below 1: "38 % of the way around the Earth". Left out below 5 % |
| Longest flight | The largest straight distance between two airports, with route and distance |
| Most flown route | Both directions count as one. Needs 2 flights. Shown in the direction flown most recently |
| Real distance flown | Only with saved KML routes: the year's value from `FlownRouteStats.byYear`, with "from 12 of your 20 flights" |

Shown when: at least 1 flight. If the airports are unknown (reference data not loaded yet), the distance lines are left out.

### 6.3 Card 3: Your airports

| Line | Rule |
|---|---|
| Airports | Different airports, automatic visits **included** (`CheckInStats` airports) |
| Countries | Different `country_code` values of those airports, with up to 12 flags and "+3" for more. Needs the new lookup |
| Most visited | From `Collections` for the year (includes automatic visits) |
| New airports | Airports seen this year and never before. See the "new this year" rule |

Shown when: at least 1 airport.

Countries of airports you passed through count too, because a flight checks in both ends.

### 6.4 Card 4: Your aircraft

| Line | Rule |
|---|---|
| Different aircraft | Different registrations, spotted and flown |
| New to you | Registrations never logged before 1 January |
| Seen most often | Top registration from `Collections`. Needs 2 |
| Different types | Different type codes |
| Favourite type | Top type from `Collections`. Needs 2. Show the name from the reference data, else the code |

Shown when: at least 1 registration or type.

No manufacturer or airline numbers: the published type list is too short, and check-ins have no airline.

### 6.5 Card 5: Your badges

Only when signed in and badge data is on the phone.

| Line | Rule |
|---|---|
| Badges new or levelled up | Badges with `unlocked_at` in the year |
| Up to 6 of them | Newest first, with icon and name |
| Your level and rank | Today's level, from the progress data |

Shown when: at least 1 such badge.

### 6.6 What the badge data can't tell us

- The server keeps only the date of the **latest** level of a badge. It can't say how many levels you gained this year.
- That date is when the server awarded it, not when you flew. Someone who imports old flights in December gets those badges "this year".
- Deleting check-ins can remove a badge date.
- Past XP is not saved, so "XP earned this year" can't be worked out.

So the card says "new or levelled up", shows today's level, and claims nothing more. A history of unlocks is in "Later".

### 6.7 Card 6: Summary

- Title "Your 2026".
- Up to 6 numbers: check-ins, flights, distance, airports, countries, aircraft.
- Up to 2 favourites: favourite type and most visited airport.
- The **Share** button.
- Small line: "From the check-ins on this phone."
- Below it: "Missing flights? Import KML files or add earlier check-ins."

## 7. Design

- Full screen, opened over the app. A close **X** at the top, page dots, swipe left and right.
- A tap on the right or left half also moves on or back, like a story.
- Always dark, with the brand gradient and orange of the share cards, in light and dark mode.
- Each card: a small orange label, one big number or word, then up to 5 short lines.
- No new colours, fonts, pictures or libraries.
- Large text: each card scrolls when it doesn't fit. Nothing is cut off.
- VoiceOver and TalkBack: each card reads as a title and then its lines. Page position is read out ("Card 2 of 6"). Swiping works with the screen reader's own gestures. The tap zones are hidden from it.
- "Reduce motion" needs nothing extra, because nothing is animated.
- German texts are longer: check every card in German.

Example of card 2:

```
 FLIGHTS                                 ✕

 28 450 km
 flown in 2026

 14 flights
 71 % of the way around the Earth
 Longest: FRA → SIN · 10 260 km
 Most flown: FRA ↔ LHR · 4 times

              ● ◉ ● ● ● ●
```

## 8. Share picture

- 1080 × 1920 (story size). A new layout next to the existing share cards, not a change to them.
- Content: "Wingspotted", "My 2026" (German "Mein 2026"), the numbers and favourites of the summary card, and `wingspotted.app`. Print the address only once the website is live.
- Keep roughly the top and bottom 250 pixels free of important text, because story apps put their buttons there.
- iOS: `ImageRenderer`, as today. Android: `Canvas`, as today.
- A preview is shown first. Then the system share sheet opens. The app posts nothing by itself.
- **Name and invite code:** a switch "Show my name and invite code", off by default (decision 4). This follows EXTENDED-STATS §5.3. Today's share cards always show both. The switch is hidden when signed out. When it is off, the text sent with the picture has no code either.
- **Never on the picture:** photos, dates of trips, flight numbers, seats, registrations, notes, friends' names, and any badge. Leaving all badges out also means a hidden badge can never show up on a shared picture.
- The picture may name your most visited airport, which can hint at where you live. The preview makes this visible before sharing.

## 9. Privacy

- All numbers are worked out on the phone. No new server call, table or data.
- Badges come from the progress call the app already makes.
- Only your own logbook counts. Friends' check-ins are not used.
- Nothing leaves the phone unless you tap Share and pick an app.
- The temporary picture file goes into the app's cache, as for share cards today.
- No change to the App Store privacy answers or the Google Play data safety form is expected. No tracking of who opened or shared the review.

## 10. How to build it

### 10.1 One pure calculation

A type `YearReview` that takes data and gives back plain values. It does no drawing and no loading.

| | iOS | Android |
|---|---|---|
| Calculation | `ios/Packages/Persistence` | `android/core` |
| Screen and share picture | `ios/Wingspot/Features/YearReview/` | `android/app` |
| Country lookup | `ios/Packages/ReferenceData` | `ReferenceData.kt` in `core` |

**Input:** all counted check-ins (not only this year's, for "new this year"), the year, the time zone, a lookup for airport position and country, the saved route lengths, and the badge progress if there is one.

**Output:** the totals and a list of cards with their lines. A line that has no data is simply missing, so both screens only draw what they get. All hiding rules live in the calculation, where they are tested.

Steps inside:

1. Take the counted check-ins.
2. Mark the automatic visits (4.1) over the whole logbook.
3. Cut out the year.
4. Run `CheckInStats` and `Collections` on the year's check-ins **with** automatic visits for airports, aircraft and types.
5. Count check-ins, visits, days and months **without** them.
6. Work out the flight lines and the "new this year" lines.

The year of a saved route (`FlightRef.year`) uses `Calendar.current` on iOS and the system time zone calendar on Android today. For the review, group route lengths by the same Gregorian year as everything else (4.3). Otherwise "Real distance flown" can go missing on a phone set to another calendar.

Note: `Collections` identifies airports by code, `CheckInStats` by id. Both are fine; don't mix them in one count.

On iOS, new files inside a package need no project change. New files under `ios/Wingspot/` need the regenerated Xcode project committed too.

### 10.2 Speed

A logbook has hundreds or a few thousand entries. Work it out off the main thread when the review opens. Finding automatic visits must look flights up by time, not compare every pair. Check once with 10 000 made-up entries.

### 10.3 Backend and contract

- No migration. No new function.
- `feature_flags` is already an open list of switches in `contracts/openapi.yaml`, so the schema stays. Add a line about `year_review` to its description in step 2.

## 11. Tests

### 11.1 Shared test file

`contracts/test-vectors/year-review.json`: made-up check-ins and the expected cards. Both apps load it and must give the same result. Cases:

| Case | Expect |
|---|---|
| One flight | 1 check-in, 2 airports |
| Automatic visits with a link and without | Both left out of the totals |
| A visit made by hand with the reason "arriving" and no matching flight | Counts |
| Two flights at the same time | Each keeps its own visits |
| 31 December 23:30 and 1 January 00:30 local time | Two different years |
| A day-only entry | Counts for day and month |
| A refused check-in | Left out |
| No entries before this year | No "new" lines |
| Ties for airport, type, aircraft and route | The fixed tie order |
| A → B and B → A | One route with 2 flights |
| A flight with an unknown airport | Counts as a flight, no distance for it |
| 4 entries, then 5 | Friendly page, then cards |
| No flights | No flight card |
| Dates around 1 December and 1 February | The season rule |

The check for another account's check-ins is tested on iOS today. Android gets it with step 0.

Badge filtering is tested with made-up badge ids. Real hidden badge names never go into the repo.

### 11.2 Screen checks

On an iPhone simulator and an Android emulator, with the same made-up logbook:

- Same cards and same numbers on both.
- A full logbook, a thin one, spotting only, flights only.
- Signed in and signed out. Offline.
- English and German, km and NM.
- The largest text size, a small screen, VoiceOver and TalkBack.
- The share picture with the switch on and off, saved and looked at in full size.
- Flag off: no row anywhere.

## 12. Steps

Each step is its own pull request for both apps. Nothing is merged or built without the owner's yes.

| Step | Contents | Done when |
|---|---|---|
| 0 | **Separate fix:** confirm the Android account problem (4.4) with two test accounts, then store the owner of each check-in and filter and upload by it, as iOS does. Existing entries need a careful rule | The test with two accounts passes |
| 1 | `YearReview` on both apps, the country lookup, the shared test file | Both apps pass the same cases |
| 2 | The cards, the Profile row and signed-out button, the friendly page, the season and the flag, strings | Screen checks pass with the flag forced on |
| 3 | Share picture, preview and the name switch | Pictures from both apps look the same |
| 4 | Test build, tester feedback, fixes | Owner says it's ready |

Step 0 doesn't block steps 1 to 3. It only matters on a phone used with two accounts. It should still be fixed soon, because it affects more than the review.

Steps 1 to 3 could also be one larger pull request per platform, but three small ones are easier to check and keep both apps in step.

## 13. Timeline

Today is Sunday, 29 November. These are targets, not promises.

| By | What |
|---|---|
| Thu 3 Dec | Step 1 |
| Mon 7 Dec | Step 2 |
| Thu 10 Dec | Step 3 |
| Fri 11 Dec | One test build for each platform, **when the owner asks for it**. Then the release notes for both |
| 12 to 16 Dec | Testers try it. The flag is turned on. The TestFlight external group may first need Beta App Review |
| Thu 17 Dec | Fix build, if needed |
| Fri 18 Dec | Announcement card in the Feed |
| 31 January | It disappears by itself |

- The Android beta can be started at most 9 times a day. One planned run plus fixes is well within that.
- The build number and release note rules stay as they are.
- **If time gets short:** drop the share switch (always no name), then the badge card, then the countries line. Never drop the automatic-visit rule or the shared tests.
- **If it isn't ready in December:** the season runs to 31 January, so a release in early January still works.

## 14. Risks

| Risk | What we do |
|---|---|
| Thin data makes it dull | Hide empty lines, friendly page below 5 entries, invite to import and backdate |
| "My number is wrong" | The automatic-visit rule, fixed rules for year and ties, "From the check-ins on this phone" |
| The total differs from the Profile | Decision 1. If it stays, the first card shows the three parts so the sum is clear |
| iOS and Android disagree | One shared test file, side-by-side screen check |
| A shared picture shows too much | Fixed list of what may be on it, preview, name off by default |
| A serious bug after release | Turn the flag off. The row disappears the next time the app reads the config |
| Not enough testing time | The cut order in section 13 |

## 15. Decisions for the owner

| # | Question | Recommendation |
|---|---|---|
| 1 | Should a flight count as 1 check-in in the review (the Profile counts it as 3)? | **Yes, 1.** It is what people expect. Changing the Profile number would be a separate task |
| 2 | Free for everyone, or Pro? | **Free.** There is no billing yet, and shared pictures bring new users. CONCEPT §13 says Pro adds depth. Decide again before next December |
| 3 | Name: "Your 2026" and "Your year in review"? | **Yes** |
| 4 | Name and invite code on the share picture | **A switch, off by default.** The other choice is always on, like today's cards, which helps invites |
| 5 | Season 1 December to 31 January? | **Yes** |
| 6 | At least 5 check-ins before the cards show? | **Yes** |
| 7 | A "catch of the year" you pick yourself? | **Later.** It needs a picker and has to remember the choice |
| 8 | Fix the Android account problem (step 0) first, or next to the review? | **Next to it, soon.** Start by confirming it |

## 16. Later

| Idea | What it needs |
|---|---|
| Catch of the year with your photo | A picker, saving the choice, a photo layout. Photos may be missing on a new phone |
| A share picture for each card | More layouts |
| Past years | A year list |
| Gentle animations and a short video to share | Motion design, "reduce motion" support, video export |
| A Feed card with a button, or a push notification | New code; push also needs a server job |
| Continents | The data is there; the same kind of lookup as countries |
| Time of day and weekday | Leave out day-only entries |
| Favourite seat and cabin | The seat rules from EXTENDED-STATS §3.2 |
| Fresh fetch before the review | Must not bring back deleted entries |
| Exact badge history | A server log of unlocks. It only counts from the day it starts |
| Comparing with friends | Friends' consent and server work |
| Airlines | An airline field on check-ins |

## 17. Also remember

- Add a line to the store and tester texts and to the release notes.
- Next autumn: decide again about Pro, and check the season and texts for the new year. The year in the title must come from the date, never be written into the texts.
