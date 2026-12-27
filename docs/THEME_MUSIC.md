# SAILS ’28 theme music

**Added:** 27 Dec 2026 (owner request). Live from commit 436765a; button placement fixed in c8fa516.

## The file
- `assets/theme.mp3`: "Anchored in Purpose", 2 min 30 s, 128 kbps stereo, 2.3 MB. Re-encoded from the owner's 3.4 MB original (cover art and tags removed).
- Supplied by the owner, who confirmed the permission to use it. The original file's tags read: title "Anchored in Purpose", artist "MagicJamboree14" (looks like a music-site username). Keep the licence or terms of the site that produced it with the owner's records.

## How it behaves
- A round button (🔇 off / 🎵 on) sits at the bottom left of every screen, above the bottom bar. It appears only when `assets/theme.mp3` exists (a HEAD request checks it). Bottom right is taken by "Ask Timon".
- Off until tapped. The choice is stored on that phone only (`localStorage` key `sails-music`). A remembered "on" starts at the first tap, because phones block sound that starts by itself.
- Loops at 35% volume, pauses when the app goes to the background, resumes when it returns (if on).
- The service worker skips audio files (they stream from the network and are not cached).
- Code: `src/app/music.js`, mounted once from `src/app/main.js`.

## To replace or remove
- Replace: overwrite `assets/theme.mp3` (keep it under about 3 MB), `npm run build`, commit, push. Phones fetch it again on the next play.
- Remove: delete `assets/theme.mp3`; the button disappears by itself.
