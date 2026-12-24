# Light and dark, switched gently

**Why:** the phone app could only copy the phone's own light/dark setting, and switching or opening
in the dark flashed white, which hurts the eyes.

**Goals:** choose Automatic, Light or Dark in the app's Settings. Changing it fades, on the phone
and on the web. Muse opens in the chosen colours.

**Not included:** new colours, a schedule, sharing the choice between devices.

**What happens**
- App: Settings → Appearance. Automatic is the default and follows the phone. Signing out resets it.
- App: every colour fades over half a second. The ringing screen is always dark.
- Web: the page cross-fades (View Transitions). Older browsers, and people who asked their system
  for less motion, get an instant switch.
- Opening: the web page sets its theme before the first paint. Android 12 and newer opens the app
  window in the chosen colours; older versions follow the phone until the app has loaded.

**Approaches:** a setting that uses the two existing themes (picked); a button on the main screen
(takes room for something rarely used); only the phone's setting (changes every other app too).
On the web, a CSS transition on every element was rejected: it is slow on long pages and overrides
the transitions components already have.
