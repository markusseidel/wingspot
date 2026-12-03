# Branding assets from other companies

## "G" of Sign in with Google (#438)

- **Source:** Google's pre-approved Sign in with Google button assets, `signin-assets.zip` from https://developers.google.com/identity/branding-guidelines (downloaded 2026-12-03).
- **What we use:** the "G" cut out of Google's pre-approved PNG buttons (Light and Dark theme, pill shape, with text). Each file is the 20 by 20 area that holds the G, at 2x and 3x for iPhone (`ios/Wingspot/Resources/Assets.xcassets/GoogleGLight.imageset`, `GoogleGDark.imageset`) and 1x to 4x for Android (`android/app/src/main/res/drawable-*/google_g_light.png`, `google_g_dark.png`). Google's guidelines allow a custom button that starts from the logo sizes in the bundle.
- **Rules we follow:** the standard colour "G", not recoloured or stretched; the Light theme (fill #FFFFFF, border #747775, text #1F1F1F) or the Dark theme (fill #131314, border #8E918F, text #E3E3E3); text "Sign in with Google", translated in German; the button is about as big as the other sign-in buttons.
- **Where we differ:** the text uses the system font in medium weight, not Google Sans.
- **Do not:** use the "G" alone without the button and text, recolour it, or draw our own version.

## Apple logo of Sign in with Apple, on Android (#438)

- **Source:** Apple's "Sign in with Apple" logo bundle, `Logo-Sign-in-with-Apple.dmg` from https://developer.apple.com/design/resources/ (downloaded 2026-12-03). Opening it needs a click on Apple's **Developer Artwork License Agreement for Sign in with Apple**. The owner accepted it in the chat that day.
- **What we use:** the apple glyph from the "Logo only" SVG, moved into its own box and not changed (`android/app/src/main/res/drawable/ic_apple_logo.xml`). The black square behind it is left out. The button draws it white on black, or black on white in dark mode.
- **Rules of the licence we follow:** only in the sign-in screen of the app; the Android app is a corresponding version of the iPhone app (same title and functions); no other use, no changes to the glyph, no sale or repackaging. The licence ends if the Apple Developer Program membership ends. Then the logo must go.
- **Do not:** draw our own apple, recolour it in other colours, or use it outside the sign-in button.
