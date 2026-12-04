# Wingspot to-do list

Last updated: 2026-11-29. Tick items off as you finish them.

## Do next: open app work (2026-11-29)

Every item lands on iOS and Android together. Changes are collected; a test build only when the owner asks for one.

### UX fixes ([UX-RULES-AUDIT.md](UX-RULES-AUDIT.md))

- [x] A. Tap targets: 44 pt on iOS (Feed header icons, announcement close, salute and comment), 48 dp on Android
- [x] B. Android asks for notifications after the first follow, salute or comment, with a reason, like iOS
- [x] C. Haptics: Android gets them; iOS adds them for salute and follow
- [x] D. Route map arrival marker not red
- [x] The unread dot on the bell is orange (owner's choice), with a gap or ring around it
- [x] E. Android's middle tab opens the check-in form directly; recent check-ins move to a history page in Profile
- [x] F. Pull to refresh: Android gets it where iOS has it (Feed, check-in page, Activity, Badges, spot review, release notes), and both apps on Profile and the person page. Collections and history hold only data on the phone, so no pull there.
- [x] Pull to refresh on Explore ("Busy this week") on both apps, and for alert rules on Android (in Settings)
- [x] G. Empty states with a next step and a button: signed-out Feed and Badges (iOS), empty Feed with "Find people" (Android), empty check-in history, empty Activity (Android look). An empty badge filter stays a plain line on both.
- [x] H. Android back arrow and close X instead of text, and real icons for "⋮" and "▾"; gear for Settings on both apps; "Find people" in the Android Feed header; an X on the iPhone's check-in type picker ("Cancel" stays where it throws away input)
- [x] I. Tapping the active tab scrolls to the top (#411). From another tab, the first tap only shows the tab where it was left. iOS did not scroll by itself; it already went back from an open page.
- [x] J. Primary buttons (Check in, Save) pinned to the bottom of the screen
- [ ] K. Undo after deleting (outbox holds the delete back for a few seconds)
- [ ] L. Apple sign-in on Android and Google sign-in on iOS (console setup, owner's yes)

### Issues and requests

- [ ] #184: share a flight or check-in, and the link opens it (best with https links once the website is live)
- [ ] #310: backup and restore is in the test builds; close the issue once the reporter confirms
- [x] Add a KML route to a flight that is already saved (request from #236): "Add a route from a KML file" on the flight's page, both apps
- [x] "Open mail app" button on the check-your-email screen after a sign-in link was sent
- [ ] New badge ideas (details in `backend/private`, never in the repo)
- [ ] Your year in review: full-screen cards and a share picture, December and January ([YEAR-IN-REVIEW-PLAN.md](YEAR-IN-REVIEW-PLAN.md); steps 1 to 3, up to the share picture, are built; the test build is next)
- [x] Android: each check-in on the phone keeps its account, as on iOS (#418). Older ones get the phone's account only when one account ever used it

### Rename leftovers ([RENAME-WINGSPOTTED-PLAN.md](RENAME-WINGSPOTTED-PLAN.md))

- [ ] Report alert text says "Wingspot: new report…": a new migration with "Wingspotted:"
- [ ] Move the review accounts to `review@` and `planepal@wingspotted.app` (seed script, run on production after the owner's yes)
- [ ] Android release build fails when the Google client ID is missing

### Waiting for the website ([WEBSITE.md](WEBSITE.md))

- [ ] Owner: postal address (c/o or imprint service), second contact, GitHub Pages privacy details, liability clause, legal read-through
- [ ] Owner: put the postal address and the second contact into the apps' imprint (`postalAddress`/`secondContact` in `ios/Wingspot/Features/Settings/LegalLinks.swift`, `POSTAL_ADDRESS`/`SECOND_CONTACT` in `android/.../LegalLinks.kt`) and on the website's imprint pages (`web/imprint.html`, `web/de/imprint.html`). The apps show their imprint (Settings > About) as soon as the address is filled in; the contact address there is the one in `LegalLinks` (still `wingspot.site`: change it with the domain switch)
- [ ] Go live (`SITE_LIVE`), then switch the apps' legal links to `wingspotted.app` and turn on `pagesAreLive` on both apps

## Your tasks

Only you can do these, because they need your accounts, money or judgement.

### Licensing

- [ ] Get ICAO's written answer on commercial use of the aircraft type data
- [ ] If ICAO hasn't answered two weeks after the email, send a short reminder
- [ ] Optional: get a short opinion from a German IT or copyright lawyer, including the EU database right. Questions: is the FAA order (a US government work, no US copyright) enough for the aircraft type list in the EU, and do bare IATA and ICAO codes (aircraft types and airports) need a licence
- [ ] Download the current FAA Order JO 7360.1 (K, with the latest change notice; J was cancelled in June 2025) and check its front matter for a reuse or copyright statement. Add the finding to the ICAO email
- [x] Add an OurAirports credit to the legal or about screen in both apps (public domain, credit requested, not required): Settings > About > Credits and licences, with the open-source libraries (docs/THIRD-PARTY-NOTICES.md)
- [ ] While the full type list is held back, grow the live list only on request, with a source note per type (`seed/aircraft_types_published.csv`, migration, `add_types_to_snapshot.py`). The 757 (B752, B753) came from the FAA-derived list, not an independent source
- [ ] Before adding a national registry, check that registry's terms

### Accounts and services

- [x] Buy the domain `wingspot.site`
- [x] Set up custom email sending (SMTP). Supabase's built-in email only reaches project team addresses and is heavily rate-limited. Use a service such as Resend, Postmark or Brevo, and enter its details in Supabase under Auth > SMTP
- [x] Join the Apple Developer Program (before Milestone 2)
- [x] Choose the final app ID: `site.wingspot.ios`
- [x] Switch on Sign in with Apple in Supabase: Authentication > Sign In / Providers > Apple. Enable it and enter `site.wingspot.ios` as the Client ID. The iPhone app needs no Services ID or key. Those are only for sign-in on the web and on Android (Phase 2b)
- [x] Test Sign in with Apple on your iPhone with the next TestFlight build, including signing out and in again. The name field in the profile setup should be prefilled with your Apple name
- [x] Add `wingspot://auth-callback` to the redirect URLs in Supabase's Auth settings on hosted (before testing sign-in on hosted)
- [ ] Publish a privacy policy and Impressum on `wingspot.site`, in German and English (before Milestone 9). Then set `LegalLinks.pagesAreLive = true` in `ios/Wingspot/Features/Settings/LegalLinks.swift`: the app hides the legal links until then, and App Review needs them
- [ ] Create Google sign-in credentials (after the first TestFlight)

### First TestFlight install on your iPhone

For sign-in to work in this build, also do the SMTP and redirect URL tasks above.

- [x] Confirm your Apple Developer membership shows as active
- [x] Sign in to Xcode with your Apple ID (Settings > Accounts)
- [x] Commit the publishable key (done), so every build can sign in
- [x] Create the app in App Store Connect, with the bundle ID `site.wingspot.ios`. The ID can't be changed afterwards. Check that the name "Wingspot" is free; the primary language is English
- [x] Pick "Any iOS Device (arm64)", then archive in Xcode (Product > Archive) and upload with Distribute App. Build 1 went up as "TestFlight Internal Only", which can never go to external testers or the App Store. For external testing, upload with "TestFlight & App Store"
- [x] Fill in App Privacy in App Store Connect (app > General > App Privacy), before external testers or the App Store, and publish it. For the current build, declare only email address and user ID (and the name if you count the username), for app functionality, linked to the user, not used for tracking. Location stays on the phone until sync exists
- [x] When sync (Milestone 3) ships, update App Privacy: check-ins with their location, and any other user content, are then sent to the server
- [x] Create an internal testing group in App Store Connect, then add yourself and the build
- [x] Install the TestFlight app on your iPhone and install Wingspot

### External TestFlight testers

- [x] Upload build 2 (version bump is in the repo) with Distribute App > TestFlight & App Store
- [x] Fill in Test Information in App Store Connect (TestFlight > Test Information): beta app description, feedback email, contact details
- [ ] Publish a privacy policy on `wingspot.site` if Apple asks for its URL
- [x] Add build 2 to your external group and submit it for Beta App Review (usually a day or less)
- [ ] Add testers to the external group, by email or public link

### Build 3: the first build with sync

In this order:

- [x] Deploy sync to hosted, so the endpoint exists before testers use it (done 2026-11-05)
- [x] Update App Privacy in App Store Connect: check-ins with their location now reach the server
- [x] Archive build 3 (the version bump is in the repo) and upload it with Distribute App > App Store Connect
- [ ] Test on your iPhone: make a check-in in airplane mode, switch the network back on, and check that it arrives once (Supabase table `checkins`)

### Build 5: badges and levels

- [x] Deploy the badge migration and the `me` function to hosted (done 2026-11-05)
- [x] Archive build 5 and upload it with Distribute App > App Store Connect, then add it to your groups
- [x] Test on your iPhone: make a check-in, wait for the badge celebration ("Abheben"), then look at Badges and Profile (level, rank, XP)
- [ ] Update the test text for your testers: badges, XP and levels are new

### Before real users sign up

- [ ] Turn on leaked password protection in Supabase
- [ ] Click a real confirmation email link from start to finish (not tested yet)
- [ ] Delete the test account you created on hosted

### Testing

- [ ] Try the offline Spotted check-in in real airplane mode on an iPhone, including a first launch with no network
- [ ] Review the German text in each milestone before it merges
- [ ] Try email sign-in on an iPhone against hosted, from the real email to the signed-in app (already works in the Simulator, with Resend and the profile save)
- [ ] Check the dark and tinted app icons on an iPhone Home Screen

### Small housekeeping

- [x] Add `.claude/settings.local.json` to `.gitignore`
- [x] Archive the finished session "Move Edge Functions off the legacy anon key"

## Decisions still open

### Needed for check-ins (Phase 1)

- [x] Who may change a registration's type or operator once it's entered? Each user's entry stays on their own check-ins at launch
- [x] Do user-entered registrations reach other users' devices? Not at launch. Sharing by agreement can come later
- [x] Who reviews reports at launch? The project owner (concept §16, question 9)
- [ ] What to do about aircraft types if ICAO hasn't answered by Milestone 9, because hosted has only 22

### Needed later

- [ ] Purchases: own webhook handling or RevenueCat? (§16, question 3)
- [ ] ADS-B provider and licence (§16, question 7)
- [ ] Flight lookup provider and cost per lookup (§16, question 8)
- [ ] Android maps: Google Maps or MapLibre? (§16, question 5)
- [ ] Android timing: after the iOS MVP (recommended) or in parallel? (§16, question 2)
- [ ] Kotlin Multiplatform: revisit after Android 1.0 (§16, question 4)
- [ ] Pilot logbook: build it as a separate track? (§16, question 10)
- [ ] Photo platform scope: display size or full resolution, storage cost, licence options, download policy, quality review (§16, question 12)

## Build work

### Reference data

- [ ] Build the Wikidata operator import (the `operators` table is empty)
- [ ] Publish the 2,699 aircraft types, after ICAO answers. Import into Postgres first, then publish the snapshot
- [ ] Fix maker names with wrong capitals, such as `AIR Tractor` and `NEW Zealand`
- [ ] Review about 214 model names that use a military-style prefix
- [x] Add the missing types `CONC` (Concorde), `C526` and `KODI` (complete override rows are now written even if the order lacks them)
- [ ] Decide on family labels: `777` in the data, `B777` in the concept
- [ ] Curate the remaining type names, as needed

### Backend

- [x] Create `aircraft` rows from `POST /v1/checkins` (apps can't write to `aircraft` today)
- [x] Deploy sync to hosted, with the next approved deploy: the migration `20261105100000_sync_checkins.sql` and the `checkins` function. Until then, a build with sync gets a 404 on hosted and keeps its check-ins waiting
- [x] Change the `aircraft.data_status` default to `user_submitted`
- [x] Add indexes for the 17 unindexed foreign keys
- [x] Deploy that migration to hosted, with the next approved deploy
- [x] Leave the legacy `anon` and `service_role` keys before they stop working at the end of 2026 (done 2026-12-01): `me`, `checkins` and `send-push` deployed with the new secret key (#433), both legacy keys disabled in the dashboard, then push, photo deletion and account deletion tested on a phone
- [x] Push ([#435](https://github.com/markusseidel/wingspot/issues/435)): Apple refused a send with `TooManyProviderTokenUpdates` because every run signed a new token. The token is now kept in the database for 30 minutes (#445); migration `20261201100000` and `send-push` are live (2026-12-01)

- [x] Deploy badges to hosted, with the next approved deploy: the migration `20261105200000_badges.sql` and the changed `me` function. Do this before any build that shows badges
- [ ] Fill in the island flag and runway lengths in the airport data, then switch on `island_hopper` and `short_field` (set their `valid_from` to null)

### TestFlight setup

- [x] Set the Apple Team ID in the iOS project
- [x] Declare standard encryption, so TestFlight doesn't ask for each build. This is your export-compliance declaration, so check that it's true
- [x] Add a privacy manifest that declares the app's use of UserDefaults
- [ ] Before every upload, raise `CURRENT_PROJECT_VERSION` in `ios/project.yml`, because App Store Connect rejects a build number it has seen

### iOS and Android search

- [x] Find hyphenated names when typed without the hyphen, such as `crj900` and `an124`
- [x] Rank large airports first in search, such as `Wien`
- [ ] Handle registrations with no type or airline yet, on check-ins and badges

### German and English

- [x] Add a string catalog and German to the iOS project (start of Milestone 2)
- [x] Translate Milestone 1's text, including plain `String` values that SwiftUI won't translate automatically (start of Milestone 2)
- [x] Store badge names and descriptions by language (Milestone 4, server side)
- [ ] Send sign-up emails in the user's language. Confirmed: templates can read `{{ .Data.language }}`. Paste the template from [TESTFLIGHT.md](TESTFLIGHT.md) section 4 into the Supabase dashboard (Authentication > Email Templates) and test with a German and an English phone
- [x] Write the TestFlight text in both languages (Milestone 9): drafted in [TESTFLIGHT.md](TESTFLIGHT.md); fill in the feedback email and paste into App Store Connect
- [ ] Build shared-link pages in both languages (when universal links are built)
- [ ] Write the App Store text in both languages (Phase 2)

### Phase 1: iOS MVP ([PHASE1.md](PHASE1.md))

- [x] Milestone 1: offline Spotted check-in
- [x] Milestone 2: sign-in and profile
- [x] Milestone 3: sync
- [x] Milestone 4: badges and XP
- [ ] Milestone 5: Airport and Flown check-ins, boarding pass scan, one photo
  - [x] Airport check-in (app and server, deployed to hosted)
  - [x] Flown check-in, typed in by hand (app and server, deployed to hosted)
  - [x] Boarding pass scan that prefills the Flown check-in (camera and picture)
  - [ ] Try the camera scan on your iPhone with a real boarding pass or a boarding pass on screen (the Simulator has no camera, and its picture reading doesn't work)
  - [x] One photo on a Spotted check-in (app, and server: private bucket, `PUT` route)
  - [x] The same photo on Airport and Flown check-ins (app only, the server doesn't care about the kind)
  - [x] Photo migration and `checkins` function deployed to hosted; version 0.2.0 (1) uploaded and waiting for review
  - [ ] Add **Photos or Videos** to the App Privacy answers in App Store Connect (collected, linked to the user, not used for tracking), before external testers get 0.2.0
  - [ ] Real-iPhone checks: airplane-mode check-in of each kind, photo upload from the signed-in app, dark and tinted icons
  - [ ] Final check that Airport, Flown and photo check-ins all sync from the app to hosted
  - [x] The app links to `https://wingspot.site/privacy`, `/terms` and `/imprint` and shows `support@wingspot.site` (Settings > About, sign-in screen; see `LegalLinks.swift`). The pages and the mailbox must exist before the next upload; change the constants if the addresses differ
  - [ ] Draft privacy policy is in [PRIVACY-DRAFT.md](PRIVACY-DRAFT.md): fill in the brackets and publish on `wingspot.site`
  - [ ] Delete the test account `github@seidel.ruhr` on hosted
  - [x] Demo account script, password row on the sign-in screen and report alerts are built (see [MILESTONE10.md](MILESTONE10.md)); **still to do by you:** run the seed script on production, enter the account in App Store Connect, create the webhook secret
  - [ ] Terms of use: fill in the brackets in [TERMS-DRAFT.md](TERMS-DRAFT.md) and publish on `wingspot.site` with the privacy policy; reports are read in the Supabase table `reports` (answer within 24 hours, remove content that breaks the rules)
- [x] Milestone 6: your profile (stats, collections, badges tab with filter, airports map; the airport map and signed-in views still to see on your iPhone)
- [x] Milestone 7: social (7a to 7f are merged and deployed; still to try on your iPhone with two accounts: People, Feed, comments, reports, the rules screen and photos)
- [ ] Milestone 8: airport page and settings (plan in [MILESTONE8.md](MILESTONE8.md); 8a account deletion, 8b data export, 8c settings, 8d person check-ins and 8e airport page built; 8e is not deployed yet)
  - [x] Revoke the Apple token when an account is deleted: built (see [MILESTONE10.md](MILESTONE10.md)); **still to do by you:** create the Sign in with Apple key, set the secrets, deploy `me`, and try it once

  - [ ] Try account deletion on hosted with a throwaway account, after the deploy
- [ ] Milestone 9: first TestFlight

### After Phase 1

- [ ] Milestone 11: Entdecken tab (plan in [MILESTONE11.md](MILESTONE11.md); 11a search and nearby, 11b busy airports, 11c type page, 11d registration page, 11e map)
- [ ] Phase 2: spotter features, Wingspot Pro and App Store 1.0 (tasks below)
- [ ] Phase 2b: Android 1.0 (concept, effort and costs in [ANDROID.md](ANDROID.md); decide after the friends test)
- [ ] Phase 3: growth

### Phase 2: spotter features, Wingspot Pro and App Store 1.0

Spotter features (concept §14):

- [ ] Spotting sessions with a Live Activity, and batch mode
- [ ] Photo import with details filled in from EXIF, and a Share Extension
- [ ] Flight number lookup, with 5 lookups a month on the free plan (needs the provider decision above)
- [ ] Spotting locations added by users, with moderation
- [ ] Public photo galleries per registration, type and airport, and a photo page with a share link (concept §6.5)
- [ ] Airport leaderboards
- [ ] Widgets and App Intents
- [ ] "What's overhead?" and ADS-B verification (needs the provider and licence decision above)

Wingspot Pro (concept §13):

- [ ] Decide the price (€3.99 a month and €29.99 a year suggested) and whether to show ads (no ads recommended)
- [ ] Build purchases with StoreKit 2, server-side entitlements and App Store webhooks (needs the purchases decision above)
- [ ] Pro features: 10 photos per check-in instead of 4, full-resolution photo storage, advanced stats and charts, CSV and JSON export, custom app icons, profile themes, Pro badge frame

App Store 1.0:

- [ ] Submit the app for App Store review

Left for later in Phase 1, with no phase set yet (PHASE1.md, decisions 4 and 6):

- [ ] Push notifications (plan in [MILESTONE10.md](MILESTONE10.md); Apple key stored; 10b server deployed; 10c app built, to try on two real iPhones; 10d release to do)
- [ ] Universal links
- [ ] Weekly reference data updates, instead of full snapshot downloads
- [ ] Full airport outlines for location checks, instead of a simple radius
- [ ] Predicted badge progress while offline

## Draft: email to ICAO

Send to `web@icao.int` or through the Contact ICAO page.

**Subject:** Licensing question: commercial use of Doc 8643 aircraft type designators in a mobile app

```text
Dear ICAO team,

I am developing Wingspot, a planespotting logbook app for iOS and Android. It will be offered commercially, including paid features. If this is not the right address for licensing questions, please forward this message to the responsible office or let me know whom to contact.

I would like to include aircraft type designators in the app so that users can search for and log aircraft types. The app would hold about 2,700 entries in an offline database on each user's device, and in our backend. Each entry would contain:

- the type designator (for example, A388)
- manufacturer and model name
- engine type and number of engines
- wake turbulence category

Our current data was compiled from FAA Order JO 7360.1K, which refers to ICAO Doc 8643 as the source of the designators. Some manufacturer and model names have been edited by us. The data would be available to users only within the app, not as a separate download or data product.

Could you please tell me:

1. Is this use permitted, and does it require a licence from ICAO?
2. If a licence is required, what are the terms and fees, and how do I apply?
3. Do the same terms apply to the bare designators as to the full entries?
4. Is any attribution or copyright notice required in the app?
5. Does using the designators in search and in users' logbook entries need separate permission?

Thank you for your help.

Kind regards,
Markus Seidel
Wingspot
```
