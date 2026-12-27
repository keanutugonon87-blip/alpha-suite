# Loading screen

**Changed 27 Dec 2026.** From the owner's phone recording: the Android launch showed a light screen with a green square icon that grew, shrank and grew again, then a different dark loading screen with a round crest whose title was cut off halfway, then grey skeleton cards, then the page.

## What was wrong
1. The phone's own splash (set by `manifest.webmanifest`) was light (`#F6F8F2`) with the green square maskable icon; the app's loading screen is dark green with a round crest. Two different looks back to back.
2. The status bar was light (`theme-color` `#E7F1E2`) over the dark loading screen.
3. The loading screen was the first content of `#root`, so the app replaced it the moment it had something to draw, cutting the title animation off midway. The animation also looped forever.
4. The skeleton cards showed after that, a third loading look.
5. "Ask Timon" and the music button were visible over the loading screen.

## What it does now
- Manifest `background_color` `#0b331f` and `theme_color` `#0a3d1d` (the header green). The maskable icon (`assets/icon-maskable-512.png`) is the crest on the same dark green, so the phone's splash is the loading screen's colour with the crest in the middle. The phone's own splash animation cannot be changed from a web app, but it now hands over to the same colours.
- `#boot` (in `src/index.template.html`) is its own full-screen layer above `#root`, with the dark background painted from the first byte (`#bootcss`, removed afterwards). The crest sits still; the title fades in once, the gold line draws once.
- `src/app/main.js` keeps it until the first screen has drawn and its data has loaded, for at least 1.2 s so the intro finishes, then fades it out (0.45 s). After 8 s it goes anyway, so a slow connection is never trapped. Because it covers the skeleton cards, they are normally not seen at all.
- Light-theme status bar colour (`display.js`) follows the header green; dark theme keeps `#0b1426`.
- Reduced-motion setting: no animation, same hand-off.

## Notes
- The home-screen icon on Android changes from the bright green tile to the dark green one. Chrome refreshes an installed app's icon within about a day; removing and re-adding the app updates it at once.
- iOS: the home-screen icon and its white splash come from `apple-touch-icon-180.png` and cannot be recoloured by the manifest.
