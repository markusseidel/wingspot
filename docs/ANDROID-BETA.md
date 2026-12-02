# Android beta for friends

How to get the Android app to a few testers. Two ways: a file they install by hand (today, no accounts needed), and Google Play's internal testing (the normal way, needs a Google Play developer account).

Prices and Google's rules change. Check them in the Play Console before you rely on a number here.

## What works and what doesn't yet

Same as iOS: sign-in with an email link, a password or Google, the boarding pass scan (camera or a picture), maps (once the Google Maps key is set, see below), the three check-in kinds with photos, edit and delete, the Feed with salutes and comments, the check-in page, Explore (people, airports, types, registrations, airports near you, busy airports), Badges, Profile with collections, settings, privacy, units, data export and account deletion, alerts (Notify me) and the notification switches, German and English, the iPhone colours.

Not on Android yet:
- Sign in with Apple (Apple's own sign-in is for iPhones; Android uses Google, a password or the email link).
- Push notifications until the Firebase steps below are done. Everything else about alerts (the rules and switches) already works and is stored on the server.

## Way 1: a file for friends (works today)

1. On GitHub: Actions > **Android beta** > Run workflow.
2. When it is done, open the run and download the artifact **wingspot-debug-apk**. It contains `app-debug.apk`.
3. Send the file to the testers (a link or a chat). They open it on their Android phone and allow "install from this source" when the phone asks. The app is a debug build: bigger and a bit slower than a store build, but the same features.
4. Updates: run the workflow again and send the new file. The new file installs over the old one.

Good for two or three friends. There is no list of testers, no automatic updates and no crash reports.

## Way 2: Google Play internal testing (recommended for more than a few friends)

Internal testing is limited to 100 testers, needs no review from Google, and a new version is available to testers within minutes. Testers get automatic updates from the Play Store.

One-time setup (you):
1. Create a Google Play developer account (play.google.com/console). One-time fee, about 25 USD. Google checks your identity first, which can take a few days.
2. Create an app: name Wingspot, default language English (United Kingdom or United States), free.
3. Fill in **App content** (a requirement even for testing tracks, partly): privacy policy URL, ads (none), app access (a tester needs an email to sign in, say so and give a test email if Google asks), data safety, and the account deletion link. The privacy and terms pages must be live first. They are not yet: `LegalLinks.pagesAreLive` in the iOS app is still false, and the drafts are in `docs/PRIVACY-DRAFT.md` and `docs/TERMS-DRAFT.md`.
4. Make an **upload key**, once, on your Mac. Keep the file and both passwords safe (a password manager); never put them in the repository or in a chat:
   ```bash
   keytool -genkeypair -v -keystore wingspot-upload.jks -alias wingspot -keyalg RSA -keysize 2048 -validity 10000
   base64 -i wingspot-upload.jks | pbcopy
   ```
   Play App Signing is on by default: Google keeps the real signing key, and this upload key can be reset if it is ever lost.
5. In the GitHub repository: Settings > Secrets and variables > Actions, add
   - `ANDROID_KEYSTORE_BASE64`: the base64 text of the `.jks` file,
   - `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` (wingspot), `ANDROID_KEY_PASSWORD`.
6. Run **Android beta** again. The artifact **wingspot-release-aab** is the signed bundle.
7. Play Console > Testing > Internal testing > Create release > upload the `.aab` > Save and roll out. The application id is `site.wingspot.android` and cannot be changed after the first upload.
8. Testers > create an email list and add your friends' Google accounts (the Gmail address they use on the phone). Copy the **opt-in link** and send it. Each friend opens the link on their phone, accepts, and installs Wingspot from the Play Store.

Every later version: run the workflow, upload the new `.aab` as a new internal release. The version code goes up by itself: the date and the day's run number with two digits, like `2026112301` and then `2026112302`. Until 22 November 2026 it was one digit (like `202611221`), so every code since is higher. At most 99 runs a day. The iOS build number is the same: the date and two digits.

Later, for a wider test or the public release: Closed testing needs a review by Google. For a personal developer account created recently, Google asks for a closed test with at least 12 testers over 14 days in a row before the app may go to production. Plan for that early, because it adds two weeks.

## Sign in with Google

The button shows only when the build knows the Google client id. Until then people use the email link or a password.
1. Google Cloud (the same project as Maps is fine) > APIs and services > OAuth consent screen: set it up (app name Wingspot, support email, the privacy URL). Add yourself and the testers as test users while it is in testing mode, or publish it.
2. Credentials > Create credentials > OAuth client ID, twice:
   - Type **Web application**. Its client id is the one the app and Supabase use. Keep the client secret for Supabase.
   - Type **Android**, package `site.wingspot.android`, with the SHA-1 of the signing certificate. Again one for the debug keystore and one for Play App Signing. Google accepts several Android clients for the same package.
3. Supabase dashboard > Authentication > Providers > **Google**: switch it on and enter the Web client id and secret. Also add the Android client id under "Authorized client IDs" if the dashboard asks for it. Leave "Skip nonce check" off.
4. GitHub secret `GOOGLE_WEB_CLIENT_ID` with the Web client id. For a local build: `export WINGSPOT_GOOGLE_CLIENT_ID=...`. Then run **Android beta** again. A release build (`assembleRelease`, `bundleRelease`) stops with a message if the id is empty; the debug build only hides the button.
5. A person who signed up on the iPhone with the same email gets the same account only if Supabase links identities by email; check that in a test before you tell friends.

## One signing key for the beta

The beta APK is a debug build. Without help every run signs it with a new key, so a phone refuses to update over the old build (testers must uninstall first, which also deletes data kept only on the phone, such as imported routes) and a Google Maps key cannot be tied to the signing fingerprint. Make one key, once, and give it to the workflow:
1. `keytool -genkeypair -keystore ~/wingspot-beta.keystore -storepass android -alias androiddebugkey -keypass android -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Wingspot Beta,O=Wingspot,C=DE"` (the alias and passwords must be exactly these: it is the standard debug key format). If the Mac has no Java, use the `keytool` of a JDK (for example Homebrew's `openjdk@17`).
2. The SHA-1 for Google (Maps key, Google sign-in): `keytool -list -v -keystore ~/wingspot-beta.keystore -storepass android -alias androiddebugkey | grep SHA1`.
3. GitHub secret `BETA_KEYSTORE_BASE64`: `base64 -i ~/wingspot-beta.keystore | pbcopy`, then paste. Keep the file safe (a password manager or backup); if it is lost, testers uninstall once.
4. Testers uninstall once after the first build signed with it. From then on updates install over each other.
This is not the Play upload key (that one is `ANDROID_KEYSTORE_BASE64`, for store builds).

## Maps (Google Maps)

The airport page, the airports map (Profile > Collections) and the Explore map use Google Maps. They show a note until the build has a key.
1. console.cloud.google.com > create or pick a project > enable **Maps SDK for Android** (billing must be on; mobile maps have a free usage allowance, check the current terms) > Credentials > Create API key.
2. Restrict the key to Android apps: package `site.wingspot.android` and the SHA-1 of the signing certificate. You need two entries: the Play App Signing certificate (Play Console > Setup > App signing) for store builds, and the SHA-1 of the beta key (see above).
3. GitHub secret `MAPS_API_KEY` with the key. For a local build: `export WINGSPOT_MAPS_API_KEY=...` before `./gradlew assembleDebug`.
4. Run **Android beta** again.

## Push notifications (Firebase)

Needed once, by you, for alerts to arrive as notifications:
1. console.firebase.google.com > create a project (Analytics can stay off) > add an Android app with the id `site.wingspot.android` > download `google-services.json`.
2. GitHub secret `GOOGLE_SERVICES_JSON`: the contents of that file. (For a local build, put the file at `android/app/google-services.json`; it is ignored by git.)
3. Firebase console > Project settings > Service accounts > Generate new private key. Put the JSON into the Supabase secret `FCM_SERVICE_ACCOUNT` (`supabase secrets set FCM_SERVICE_ACCOUNT="$(cat key.json)" --workdir backend`). Never paste it into a chat or commit it.
4. Deploy the backend: the migration `20261114200000_android_push.sql` (`supabase db push --remote --yes --workdir backend`) and the function (`supabase functions deploy send-push --yes --workdir backend`).
5. Build a new beta. Testers turn on a switch under Profile > Settings > Notifications, allow notifications when the phone asks, and the phone registers itself.

Until step 4 the Android app works as before and Android phones are simply not notified.

## Checking before you invite people

- Sign in on a real phone with the email link (the link opens the app; the email must be opened on the same phone).
- Check in a flight with a photo, see it in the Feed on another account, salute and comment.
- Follow someone, turn on Notify me, check in something with the other account, and see the notification (after the Firebase steps).
- Delete a check-in; export your data; delete a test account.
