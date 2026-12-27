# SAILS ’28 theme music

**Added:** 27 Dec 2026 (owner request). First live in 436765a; button moved to the bottom left in c8fa516; improvements in the next commit.

## The file
- `assets/theme.mp3`: "Anchored in Purpose", 2 min 30 s, 96 kbps stereo, 1.8 MB. Re-encoded from the owner's 3.4 MB original (cover art and tags removed).
- Supplied by the owner, who confirmed the permission to use it. The original file's tags read: title "Anchored in Purpose", artist "MagicJamboree14" (looks like a music-site username). Keep the licence or terms of the site that produced it with the owner's records.

## How it behaves
- A round button (🔇 off / 🎵 on) sits at the bottom left, above the bottom bar (bottom right is taken by "Ask Timon"). It appears only when `assets/theme.mp3` exists (a HEAD request checks it).
- Off until tapped. The choice and the volume are stored on that phone only (`localStorage`: `sails-music`, `sails-music-vol`). A remembered "on" starts at the first tap, because phones block sound that starts by itself.
- First visit: a one-time "Play the SAILS ’28 theme?" bubble (Play / No thanks), English and Cebuano.
- Silent, and the button hidden, on the officer desks (`#/staff`, which includes Scan and Inspect). It comes back on the student pages.
- Pauses while Timon listens to the microphone (event `sails:mic` from `helpdesk.js`), and while the app is in the background.
- Fades in at the start and fades out and back in at the loop point, so the MP3 gap is not heard. Default volume 35%.
- Display (Aa) panel on the student page: the credit line "♪ Anchored in Purpose" and a volume slider.
- The service worker skips audio files (they stream from the network and are not cached).
- Code: `src/app/music.js`, mounted once from `src/app/main.js`. Tested in headless Chrome: play, mic pause and resume, officer-desk mute, volume, loop restart and the first-visit bubble. Not yet tried on a phone.

## To replace or remove
- Replace: overwrite `assets/theme.mp3` (keep it under about 3 MB), `npm run build`, commit, push. Phones fetch it again on the next play.
- Remove: delete `assets/theme.mp3`; the button disappears by itself.
