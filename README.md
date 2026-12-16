# Vinyl 33⅓

A vinyl turntable for YouTube Music, as a standalone Mac app.

Vinyl 33⅓ embeds the real music.youtube.com web player as its audio engine and
puts a record deck on top: your album art pressed into a spinning 33⅓ vinyl,
a tonearm that tracks playback (drag it to seek, tap it to play/pause, lift
it off the record to stop), karaoke lyrics that follow the needle, and a
crate of recently spun records.

**Two faces, one window.** The app opens on the real YouTube Music UI — sign
in, browse, search, exactly like the website. The moment a song starts
playing, the window flips to the turntable. The deck's `‹ YouTube Music`
button (top-left) and the floating `DECK` chip flip between them anytime; the web player keeps
running underneath, so the music never stops.

> Unofficial client. Not affiliated with or endorsed by Google/YouTube.
> Vinyl 33⅓ embeds the standard YouTube Music website unmodified — no ad
> blocking, no downloading. A YouTube Music account is required; Premium
> works (and removes ads) exactly as it does on the web.

## Features

- **Turntable deck**: sleeve + spinning record with motor spin-up/down,
  groove-accurate tonearm (angle solved from real geometry), drag-to-seek,
  needle-drop to cue, blurred-artwork ambience.
- **Lyrics**: scraped from YouTube Music's own Lyrics tab (source attribution
  shown). Optional **SYNC** mode fetches time-synced lyrics from
  [LRCLIB](https://lrclib.net) — karaoke-style current line following
  playback. Opt-in and off by default: it sends only title/artist/duration,
  one lookup per new song.
- **The crate**: every track you play stacks a sleeve; click one to spin it
  again — it replays that exact song directly. Plus a "search…" box that
  flips to YouTube Music's search results so you can pick what to play.
- **Back of the sleeve**: click the deck's sleeve to flip it over and read
  the back cover: the album the song comes from, its tracklist split into
  side A and side B, the playing song marked. Click a track to play it. The
  album is looked up only when you flip the sleeve, by asking YouTube Music
  (its own web API, anonymously; only the song's ID is sent) which album the
  song belongs to.
- **Up next crate**: the deck's **Up next** button opens YouTube Music's
  queue (autoplay included) as a record bin seen from above. Scroll (or
  ↑/↓) to flip through: flipped records tip toward you backs-up, the open
  one shows its cover, the rest stand packed behind, and its title shows
  big beside the bin. Click the open record to pull it out (the vinyl
  slides half out of its sleeve), then **Play now**, **Play next**, **Move
  in crate…** (flip to a new spot and slot it in) or **Remove**. Play now
  dims the deck, draws the vinyl out of the sleeve while the song loads,
  then puts the record on the turntable.
- **Shuffle & repeat**: two kraft divider cards stand at the back of the Up
  next crate, **SHUFFLE** and **REPEAT**, their tabs showing the state on a
  little stamp (on / off, all / one / off). Click a tab to press YouTube
  Music's own shuffle or repeat; a change made in the web player shows here
  too. A press shows at once (the tab and the animation don't wait for
  YouTube Music; if it doesn't take the press, the tab is put right
  quietly). Shuffle is one slow, calm pass, like records shuffled on a
  shop counter: the open record stays standing in the crate while the
  others round it (up to 14) are dealt out across the stage one at a time,
  in one row or two, covers up; they're turned face down, plain sleeve backs
  up, and mixed with slow sliding swaps while YouTube Music's new order comes
  in (the app watches YouTube Music's own queue for it, so it shows as soon
  as it lands); then they're turned face up left to right, now in the new
  order, held a moment to be read, and filed back into the crate, the back
  first (about 12 s). Nothing goes round again: a late order is met with
  fresh swaps, never the same pair twice running, and with no new order in
  8 s (or a press YouTube Music doesn't take) they're turned up as they
  were; turning shuffle off plays the same pass back into the original
  order. Turning repeat all on, a loop arrow (↻) is drawn round
  the REPEAT tab's ALL stamp in silver paint pen, in one stroke behind a
  small pen tip, stays while repeat all is on and is rubbed out when it's
  turned off; repeat one
  snaps a clothes peg onto the open record, and it springs off when repeat
  one is turned off.
- **Album wall**: after 1 minute with nothing playing, the window fills
  with a slowly drifting wall of covers from YouTube Music's Home
  suggestions (your library's albums and recent plays if Home can't be
  had), each record once and never the same cover side by side; or bring
  it up any time with View > Show Album Wall (**⇧⌘W**). Click a cover to
  play it. It closes on a key, a click between covers, ⇧⌘W again, or the
  pointer leaving the window for 1 s.
- **Colored vinyl**: each record is pressed in a look taken from its
  cover's colours, picked per song from 17 real pressings (translucent,
  opaque pastel, clear, marble, splatter, starburst, smoke, half & half,
  tri-colour, iridescent, glitter, glow in the dark, picture disc, halo…),
  the same in the crate, in flight and on the platter. The little
  rainbow record beside the tonearm's pivot opens every look as a record: tick the
  ones you like and each song is pressed in one of them (**All**: fully
  random; one: every record in it, or right-click → Only…; **Black**: every
  record classic black). **Rare stay rare** keeps specials like glow in the
  dark occasional; untick it for an even mix. View → **Vinyl Looks** and
  **Colored Vinyl** do the same from the menu.
- **Update check**: at launch and every 6 hours the app asks GitHub for the
  newest release (an anonymous request for the public release list; nothing
  about you is sent). A newer version shows an **Update** pill on the deck;
  its × hides it until the next version. Click the pill and a printed slip
  swings down from it with what's new: each feature's name and one line about
  it, read from the release notes that came with that same answer (as plain
  text: no links, pictures or HTML). The music and the deck carry on; **Later**,
  Esc, the pill again or a click anywhere else folds it away, and it never
  comes out by itself. **Install and Relaunch** on it: the app downloads the
  release's disk image, checks it, puts the new version in its own place and
  opens it again (the music stops while it does), so there's no disk image to open and nothing to drag. While it does,
  the pill fills from the left and says how far it has got (**Downloading
  42%**, then **Installing…**), and so does the menu item, which also shows
  it when the pill was hidden. The download
  must match the SHA-256 GitHub lists for it, and the app inside must be
  Vinyl 33⅓ at that version with its code seal unbroken; if anything doesn't
  check out, nothing is changed and the release page is offered instead. The
  slip's button opens the release page instead when the app can't replace itself
  (run from the disk image, or from a folder you can't write to) or the
  release has no checked disk image.
  **Vinyl 33⅓ → Check for Updates…** asks right away and shows the same slip
  (a plain alert when the deck isn't showing: YouTube Music, mini, pill,
  notch), and **Check Automatically** turns the background check off.
- **What's New**: the first time the app opens after an update, a wooden
  crate slides in over the deck, each new feature a record in it: a coloured
  sleeve with a picture (or a printed cover) and a line or two beside it.
  ↑/↓, **Next** or a click on the record flips to the next one, **Show me**
  sets the crate aside and opens the feature (close it, and the crate slides
  back in on the next record you haven't looked at), and Esc or **Close**
  sends it away, back to the face you were on. The divider's tab says which version the
  record came in, ringed in silver pen; skip a few versions and the crate
  holds what each of them brought, newest first. It opens by itself once per
  update (never on a fresh install, and in the full player only, so it waits
  while you're in the mini, pill or notch); **Vinyl 33⅓ → What's New** brings
  it back any time. Everything in it comes with the app: nothing is fetched
  or sent.
- **Welcome tour**: the first time a new user's song brings up the deck, it
  dims and a soft warm light goes round it, from one real control to the
  next, with a small paper note beside each: the sleeve, the heart,
  Lyrics, Up next, the keep button, the Shelf, the vinyl looks, the sizes, and
  last the album wall itself. The last note says where to find the tour again.
  **Next**, Return, → or a click on the lit control goes on, ← goes back, Esc
  or **Skip tour** ends it. What can't be shown right now (the heart when
  signed out, the wall with too few covers) is left out and the count says
  so. The music carries on. It comes by itself once, and only for someone new
  to the app; **Vinyl 33⅓ → Welcome Tour** runs it any time (with nothing
  playing it shows the empty deck, then goes back to YouTube Music). With
  Reduce Motion the light is steady and doesn't glide.
- **When YouTube Music changes**: the app drives YouTube Music's own page,
  and YouTube changes that page now and then. Once a minute the app checks
  that the parts it uses (the player bar and its buttons, the queue, the
  lyrics tab, the search box…) are still there; one missing a few checks
  running (and only where it ought to be: no queue before a song has
  played) shows a quiet **YouTube Music changed** note on the deck. Click
  it to report it on GitHub (a new issue, filled in with what wasn't
  found), × to hide it until the next launch. The check stays on the page:
  nothing is sent anywhere unless you report it.
- **The shelf**: your own collection, kept by the app on your Mac. Hit
  **Keep** next to the song's name while it plays (or right-click a record in
  the Up next crate) and its cover flies down onto the shelf. Keep's **▾**
  also keeps the song's **whole album** (any of its songs you'd already kept
  get filed inside it) or **Up next as a mixtape**: a copy of the playlist or
  radio as it is now, played back in its own order. Records stand as spines in
  a frosted glass shelf in the deck's own light, each in a colour from its cover (albums a fatter gatefold,
  mixtapes a hand-written card), A–Z by artist behind letter dividers or most
  recently added first. Rest the pointer on a spine and its record tips out of the row to show its cover, click to pull it out,
  then **Play** it (or any song on an album or mixtape) or **Take off shelf**.
  The **My shelf | YouTube Music library** switch shows instead the albums
  saved in your YouTube Music library (read through the signed-in page, synced
  each time you open it, ↻ to sync now; never changed), with **Keep on my
  shelf** to copy one here. Albums YouTube Music lists by their music videos
  play their songs instead.
  **File → Export Shelf…** saves a copy of your shelf as a JSON file, and
  **Import Shelf…** brings one back, on this Mac or another: records already
  on the shelf stay as they are, the rest are added (a song already on a kept
  album isn't added again, and an imported album takes in its songs you'd kept
  on their own, as Keep does); nothing else is taken off. If the shelf's file
  is ever damaged, the app keeps it aside (`shelf.unreadable-….json`, next to
  `shelf.json` in `~/Library/Application Support/Vinyl33`) instead of saving
  over it.
- **Like / dislike**: rest the pointer on the deck's sleeve and a faint
  dashed heart is sketched in its corner; click it and a small heart is
  drawn there in silver paint pen, liking the song on YouTube Music itself,
  exactly as its own thumbs do. Click the drawn heart again to rub it out
  (unlike). A liked song also gets a pen tick beside it on the back of the
  sleeve and a smaller heart on the mini player's sleeve. Right-click the
  sleeve or the record for **Like** / **Not for Me**, or press ⌘L (also in
  the Song menu); Not for Me leaves no mark. They follow YouTube Music too:
  a like made in the web player shows here as well. Available while you're
  signed in.
- **Mini player & dock pill**: shrink the deck to a small floating window
  (sleeve + spinning record, seekable progress, transport, optional lyrics
  drawer with karaoke) or to a long pill that floats over everything and
  shows the line being sung when SYNC is on. Both stay on top across Spaces
  and full-screen apps, drag anywhere to move (position is remembered),
  double-click to go back to the full player, right-click for options.
  **Resizable**: drag an edge of the mini player or pill (proportions stay
  locked), or right-click → **Size** (Small · Default · Large · Extra Large)
  for the mini, pill and notch; each mode remembers its own size.
  Every mode carries the same **Deck · Mini · Pill · Notch** switcher
  (labeled on the deck, icons in the small modes, current one highlighted),
  so any mode jumps straight to any other; or use the View menu: **⌘1** full · **⌘2** mini · **⌘3** pill · **⌘4** notch. Only
  one is on screen at a time; the main window is only hidden, so the web
  player keeps playing underneath.
- **Notch island** (from NotchTune, **⌘4**): the MacBook notch shows a tiny
  spinning record + audio bars (and, with SYNC on, the line being sung in a
  slim strip under the notch); hover it to expand into a player (seek,
  transport, the synced lyric line, the mode switcher). Falls back
  to a top-centre pill on notchless screens.
- **Gapless-aware timing**: position/duration come from the player bar (the
  raw `<video>` clock spans multiple tracks on YTM), so times always match
  what the web UI would show.

## Build & run

Requires Xcode (macOS 15+):

```bash
./scripts/build-app.sh --install   # builds and installs to /Applications
# (or --run to launch from the build folder without installing)
```

To make a disk image to share: `./scripts/build-app.sh --dmg` → `build/Vinyl33-<version>.dmg`
(runs on Apple Silicon and Intel). Its window shows the three steps below over the three icons.

### First launch

The app isn't notarized by Apple, so macOS asks once before it first opens:

1. Open the disk image and drag **Vinyl 33⅓** onto **Applications**.
2. Open Vinyl 33⅓ from Applications. macOS says it "could not verify… free of malware" (it's
   macOS's own dialog, so the app can't change its buttons). Click **Done**.
3. Open **3 - If blocked, Open Security Settings** in the disk image (or go to System Settings →
   Privacy & Security), scroll down to "Vinyl 33⅓ was blocked…" and click **Open Anyway**, then
   **Open Anyway** again and enter your password. It opens, and won't ask again.

Updates installed from the app's **Update** pill don't ask again either.

Optional, if you'd rather use Terminal: after step 1, this removes the download mark macOS checks,
so the app opens straight away. Only do it for a copy you downloaded from this project's releases.

```bash
xattr -dr com.apple.quarantine "/Applications/Vinyl 33⅓.app"
```

First launch shows the YouTube Music site — sign in with your Google account
(the login is stored in the app's own persistent web storage, separate from
your browsers). Play any song and the deck takes over.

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
# the deck's looks, offscreen, to compare with another version: VINYL33_DECK_LOOK=<folder> swift test --filter DeckLook
# the update, end to end on a copy of the app: --env VINYL33_PRETEND_VERSION=1.1.0 --env VINYL33_DEMO=update (installs the newest release over that copy without asking, then relaunches)
```

## Notes

- All YTM page scripting (selectors) lives in
  `Sources/Vinyl33/Web/YTMusicJS.swift` — if YouTube Music's DOM changes,
  that's the file to fix. Its `probe` (the YouTube Music changed note's
  check) names the parts it looks for; keep its selectors in step.
- Every release adds an entry for its version to `Resources/WhatsNew/whats-new.json` (pictures go
  beside it; `"features": []` when there's nothing to show): a test fails while the version in
  `Resources/Info.plist` isn't listed.
- The update slip shows a release note's `- **Title**: what it does.` bullets, each with its first
  sentence only: put what matters there, in under 100 characters.
- Every push and pull request to `main` is built and tested on GitHub
  Actions (`.github/workflows/ci.yml`: `swift build` + `swift test`).
- Lyrics are displayed transiently and cached only in memory for the
  session; nothing is stored or redistributed.
- Inspired by the wonderful [MD Vinyl](https://apps.apple.com/app/id1606306441)
  (iOS/macOS) — go buy it if you want the real skeuomorphic deal on Apple
  Music.

## Credits

Built by [@CodeSeeker10065](https://github.com/CodeSeeker10065) together with
[Claude](https://claude.com/claude-code) (Anthropic), which co-wrote the code — see the
`Co-Authored-By` lines in the commit history.

## License

MIT — see [LICENSE](LICENSE).
