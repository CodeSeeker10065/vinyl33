# Build Vinyl 33⅓ yourself

[← Back to the front page](../README.md)

## Build & run

Requires Xcode (macOS 15+):

```bash
./scripts/build-app.sh --install   # builds and installs to /Applications
# (or --run to launch from the build folder without installing)
```

To make a disk image to share: `./scripts/build-app.sh --dmg` → `build/Vinyl33-<version>.dmg`
(runs on Apple Silicon and Intel). Its window shows the [first launch steps](FEATURES.md#first-launch) over the three icons.

## Debug snapshot

Render the deck headlessly (no window shown) with fake state:

```bash
open -n build/Vinyl\ 33⅓.app --env VINYL33_SNAPSHOT=/tmp/deck.png
# optional: --env VINYL33_SNAPSHOT_SIZE=1920x1080
# like: --env VINYL33_SNAPSHOT_LIKE=like | dislike | none | off
#   pen heart / tick mid-animation: --env VINYL33_SNAPSHOT_PEN=<drawn 0…1>,<rub 0…1>[,<pen lift 0…1>]
#   pointer on the sleeve / on the heart: --env VINYL33_SNAPSHOT_HOVER=sleeve | sleeve-first | heart
# other views: --env VINYL33_SNAPSHOT_VIEW=deck-back | deck-back-single | queue | queue-out | queue-move | drop | drop-placed | mini | mini-lyrics | pill | notch | notch-open
# crate's shuffle / repeat: --env VINYL33_SNAPSHOT_SHUFFLE=on | off | none --env VINYL33_SNAPSHOT_REPEAT=all | one | off | none
# a crate trick held mid-way: --env VINYL33_SNAPSHOT_TRICK=shuffle | loop | unloop | clip | unclip --env VINYL33_SNAPSHOT_TRICK_TIME=<seconds> | frames: --env VINYL33_SNAPSHOT_FILM=<folder> (30 fps PNGs) | queue length: --env VINYL33_SNAPSHOT_QUEUE=<n> | shuffle's new order arriving: --env VINYL33_SNAPSHOT_ORDER_AT=<seconds> | none (default 1.5; later keeps the records mixing face down; none turns them up as they were at 8 s)
# live debug: --env VINYL33_DEMO=radio,12,crate,4,shuffle,5,repeat,4,quit (steps; a number waits) --env VINYL33_PERF_LOG=<file> (each trick's frame rate)
# the Update pill: --env VINYL33_SNAPSHOT_UPDATE=1.2.0 (offered) | 1.2.0,0.42 (42% downloaded) | 1.2.0,installing | 1.2.0,manual (can't install itself)
#   works live too, without VINYL33_SNAPSHOT: a made-up release with sample notes, GitHub isn't asked and Install only plays the pill's progress
#   other notes on the slip: --env VINYL33_SNAPSHOT_UPDATE_NOTES=<release notes .md>
# the slip that hangs from it, offscreen: VINYL33_SLIP_RENDER=<folder> swift test --filter UpdateSlipRender
# the YouTube Music changed note: --env VINYL33_SNAPSHOT_PAGE=queue,lyrics (parts not found: bar video playPause next previous progress title shuffle repeat like queue lyrics search)
# the What's New crate, offscreen: VINYL33_WHATSNEW_RENDER=<folder> swift test --filter WhatsNewRender
#   to see it open by itself again: defaults write com.tohjingwei.vinyl33 whatsNewSeenVersion 1.1.5, then open the app
# the welcome tour, offscreen (every stop, three window sizes): VINYL33_TOUR_RENDER=<folder> swift test --filter TourRender
#   what it costs: VINYL33_TOUR_COST=1 swift test --filter TourCost
#   to have it come by itself again: defaults write com.tohjingwei.vinyl33 welcomeTour due, then open the app and play a song
# a record going to a friend, offscreen (the keep button's menu, pressing it, the parcel, the opening frame by frame, the hardest titles, playing, on the shelf, From friends):
#   VINYL33_GIFT_RENDER=<folder> swift test --no-parallel --filter GiftRender
# the deck's looks, offscreen, to compare with another version: VINYL33_DECK_LOOK=<folder> swift test --filter DeckLook
# everything that shows lyrics, with timed and with plain ones, and the swap between them, offscreen: VINYL33_LYRICS_RENDER=<folder> swift test --filter LyricsRender
# the bottom bar's played row, offscreen (covers of every kind, four sizes, 2x and 1x, and search opened with ⌘F):
#   VINYL33_PLAYED_ROW_RENDER=<folder> swift test --filter PlayedRowRenders
# every turntable, offscreen (three sizes, the two buttons close up on each deck, a contact sheet, the tour checked on every deck): VINYL33_TURNTABLE_RENDER=<folder> swift test --filter TurntableRenders
#   what each deck costs under the crate, the shelf and a flying record (runs on main too, for comparison): VINYL33_TURNTABLE_COST=<file> swift test -c release -Xswiftc -enable-testing --filter TurntableCost
# the update, end to end on a copy of the app: --env VINYL33_PRETEND_VERSION=1.1.0 --env VINYL33_DEMO=update (installs the newest release over that copy without asking, then relaunches)
```

## Notes

- All YTM page scripting (selectors) lives in
  `Sources/Vinyl33/Web/YTMusicJS.swift` — if YouTube Music's DOM changes,
  that's the file to fix. Its `probe` (the YouTube Music changed note's
  check) names the parts it looks for; keep its selectors in step.
- A `watchEndpoint` with only a video id makes YouTube Music start a new queue: that song, then its own
  picks, with shuffle and repeat off. With an album's list id as well it queues the whole album, that song
  first to play. Given the endpoint of an item already in the queue (its `index` is YouTube Music's own
  number for the item) it jumps to it and nothing else changes. `SleevePick.swift` decides which song of the queue a
  click on the back of the sleeve means; `SleevePickTests` has the stand-in page it's all tried on.
- Passkeys can't work in the app: macOS allows another site's passkeys only in web browsers approved by
  Apple (the restricted `com.apple.developer.web-browser.public-key-credential` entitlement), and an ad-hoc
  signed app can't carry it. Google offered them anyway, then showed a "check Bluetooth" page when macOS
  refused, so `Sources/Vinyl33/Web/SignInPasskeys.swift` hides them on `accounts.google.com` and Google can ask
  for the password or another method. A Bluetooth permission wouldn't help: macOS refuses before Bluetooth is used.
- Every release adds an entry for its version to `Resources/WhatsNew/whats-new.json` (pictures go
  beside it; `"features": []` when there's nothing to show): a test fails while the version in
  `Resources/Info.plist` isn't listed.
- The update slip shows a release note's `- **Title**: what it does.` bullets, each with its first
  sentence only: put what matters there, in under 100 characters.
- Every push and pull request to `main` is built and tested on GitHub
  Actions (`.github/workflows/ci.yml`: `swift build` + `swift test`, and the web page's tests with Node).
  If a test hangs, the log's last line names it and the next step prints what it was doing.
- Never ask for a font with `NSFont(name:)` to see whether it's there: macOS offers to download one of its own that isn't there, and
  the app stands still until that's answered. The fonts of a friend's record are read from the app's own files (`Gift/GiftFaces.swift`).
- Other apps on the Mac (a desk badge) can follow and steer the player through distributed notifications, all in
  `Player/NowPlayingBroadcast.swift`: `com.tohjingwei.vinyl33.nowPlaying` says what's on (`title`, `artist`, `playing`),
  `….ping` asks for it, and `….command` with `["do": "toggle" | "next" | "previous"]` does what that button does, then says
  what's on again. Any app can send one, so nothing else is ever taken from it, and only five in two seconds are. Tests never send or hear real ones.
- Lyrics are displayed transiently and cached only in memory for the
  session; nothing is stored or redistributed.
- `Player/LyricsFinder.swift` decides which lyrics show and when (YouTube Music's tab and LRCLIB are
  asked together, the two-second grace, one lookup per song); `LyricsProvider.swift` asks LRCLIB and
  picks from its answers, `SongMatch.swift` tells a song from its other versions. Tests give them
  canned answers and say when each comes: never ask the live LRCLIB there.
- Inspired by the wonderful [MD Vinyl](https://apps.apple.com/app/id1606306441)
  (iOS/macOS) — go buy it if you want the real skeuomorphic deal on Apple
  Music.

## A record for a friend (links and the web page)

- `Sources/Vinyl33/Gift/GiftLink.swift` describes the link's format and makes and reads it;
  `site/gift/link.js` reads it on the web page. Change both together. They're tested with the same
  links, `Tests/Vinyl33Tests/Fixtures/gift_links.json` (good ones with what's in them, and bad
  ones): `swift test --filter GiftLink` and `node --test Tests/site/*.test.mjs`. A format older
  apps can't read needs a new version number at its start; they then ask to be updated.
- The link doesn't say whether a song, an album or a mixtape was sent: it's a label, a note and so many
  songs, and it's filed as a mixtape with a `gift` on it (and `sealed` until its parcel is opened).
- What friends sent is in `friends.json`, beside `shelf.json`, and under its own `friends` key in an
  exported shelf: an app from before that would drop the note and the sender from a file it saves
  again, and this way it never has them in its hands. Ones kept in `shelf.json` by earlier builds move
  over when the shelf is loaded, and leave it only once they're saved.
- Tests never use the real shelf: `ShelfStore.shared` is in memory in a test run.
- What's written on a friend's record is laid out by `Gift/Handwriting.swift` in the app and
  `site/gift/handwriting.js` on the web page: the same rules and the same wobble (chance, but the same
  each time for the same words), so a record looks the same in both. Change both together. They're
  tested with the same words and where every letter comes out, `Tests/Vinyl33Tests/Fixtures/handwriting.json`;
  after a change that's meant, write it again with
  `WRITE_HANDWRITING=1 node --test Tests/site/handwriting.test.mjs`, then `swift test --filter Handwriting`
  says whether the app agrees.
- A name (to, from) may have 60 letters as they're seen (`Gift.Room.name`, and `NAME` in `link.js`), only so a
  link can't carry a book in one. One of more than 16 Unicode scalars goes over a few lines (`Handwriting.Names`);
  up to that it's on one line, exactly as it was when 16 was the most. 1.1.14 and older cut a longer one to 16
  when they read it, and show the rest of the record as it is.
- `Gift/SleeveInk.swift` (the page: `site/gift/sleeve.js`) puts it in ink, each thing once at each size, and
  keeps it. `InkView` has that done off the main thread; only the parcel, whose pieces are pictures before
  anything moves, is drawn at once (`inksAtOnce`). The words themselves are what VoiceOver reads, and on the
  page they lie over the ink as real text.
- The pens are fonts, in `Resources/Fonts` (the app) and `site/gift/fonts` (the page, in parts: only the
  ones with a letter that's written are loaded), each with its licence (SIL OFL 1.1): Nothing You Could Do
  for Latin, JasonHandwriting7 for Chinese, Nanum Pen Script for Korean. Archivo is the label's, the buttons' and
  the page's. `scripts/gift-fonts.py` made them from the originals: where those are is at its top. They're
  renamed ("V33 …") so a font someone has installed is never taken for them. A name or a title one of whose
  letters no pen has is all in the system's font, never mixed.
- The card, the mailer's paper, the ink's grain and the marker's dry streaks are four small pictures
  `scripts/gift-card.py` makes out of nothing but numbers, in `Resources/Gift` and `site/gift`. A record's card is the one
  picture in one of a few shades, which its first song decides.
- How the parcel's strip tears is one function of how far it's torn, `StripPose` in
  `Gift/MailerView.swift`: a drag and a click both go through it.
- An incoming link is never trusted: its size is capped before and after unpacking, video IDs must
  be exactly YouTube's shape, and text is trimmed and only ever shown as text.
- The page's address is one constant, `GiftLink.page` (also in the `og:` tags of
  `site/gift/index.html`). The app answers `vinyl33://gift#…` too (`CFBundleURLTypes` in
  `Resources/Info.plist`), which is what the page's **Open in Vinyl 33⅓** opens.
- What the page offers is decided in `site/gift/ways.js`: on a Mac, **Open in Vinyl 33⅓** (a page can't
  tell whether the app is there, so a line under it always says what to do if not); anywhere else,
  what the app is and where to get it.
- The small line above the songs says **Tap** on a phone or a tablet and **Click** anywhere else (`hint`, also in
  `ways.js`).
- Only each song's own row leads to YouTube Music. There's no link for the whole record, on purpose: an
  address on YouTube Music takes one song or a list that's there already, so a mixtape's could only play its first
  song, or lead to YouTube instead.
- The page must not have `<meta name="referrer" content="no-referrer">`. In Safari a new tab opened
  from such a page takes the policy over: YouTube Music's own calls then say `Origin: null`, and it
  refuses those from anyone signed in ("Oops, something went wrong"). Each link and picture says
  no-referrer for itself instead. Signed out, or in Chrome, nothing looks wrong.
- `site/` is plain static files. See it with `python3 -m http.server -d site`, then open
  `http://localhost:8000/gift/#<data>`. `.github/workflows/pages.yml` puts it on GitHub Pages from
  `main`, once Pages is turned on (Settings → Pages → Source: **GitHub Actions**); until then it
  does nothing, and the links the app makes have no page to open.
- `site/gift/preview.jpg`, the picture chat apps show, is `scripts/gift-preview.html` at 1200 × 630
  (from a web server at the repository's root).

## Credits

Built by [@CodeSeeker10065](https://github.com/CodeSeeker10065) together with
[Claude](https://claude.com/claude-code) (Anthropic), which co-wrote the code — see the
`Co-Authored-By` lines in the commit history.

## The pictures on the front page

They are in `docs/images`, made from the app's own offscreen renders with made-up songs and covers: never use real album art there.
