# Everything Vinyl 33⅓ does

[← Back to the front page](../README.md)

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
- **Lyrics**: timed ones when they exist, karaoke-style, the line being sung
  lit and kept in the middle. Scroll to read ahead: the list stays where you
  put it, then glides back about four seconds after you stop. The app takes
  the best it finds: timed lines for this exact recording from
  [LRCLIB](https://lrclib.net) (same song, same artist, same length within 3
  seconds, so a live or sped-up version's timing is never used), else the
  words on YouTube Music's own Lyrics tab, else LRCLIB's plain words. Both
  are asked at once; plain words wait about two seconds for timed ones at
  most, and timed ones that come later fade in. The source is shown.
  **What is sent**: on by default, for each new song while lyrics are showing
  (the deck's panel, the mini player's drawer, the pill or the notch), its
  title, artist and length go to lrclib.net, one lookup per song (a second
  search request if the exact one finds no timed lines). Nothing about you or
  your account is sent. **To turn it off**, untick **View → Synced Lyrics
  (LRCLIB)**, or the same item on the right-click menu of the mini player,
  pill or notch: LRCLIB is then never asked, and you get YouTube Music's own
  words. If you had turned it off before, it stays off.
- **The crate**: every track you play stacks a sleeve; click one to spin it
  again — it replays that exact song directly. The sleeves get the bottom
  bar's room first: the song's name (faded at its end; rest the pointer on it
  to read the rest) and the progress line keep set widths, and only whole
  sleeves show (scroll for the older ones). In a window under 1000 wide,
  **Lyrics** and **Up next** show just their icons, as **Shelf** does. Search
  is the round magnifier beside them: click it, or press `⌘F` on the deck, and
  it unfolds into a search field (0.35 s) while the sleeves slide right to make
  room, so the field never covers one. Searching flips to YouTube Music's
  results so you can pick what to play. The field folds back on its own once
  you're done with it: a search sent, a click anywhere else in the window,
  switching to another window or app, or `Esc`.
- **Back of the sleeve**: click the deck's sleeve to flip it over and read
  the back cover: the album the song comes from, its tracklist split into
  side A and side B, the playing song marked. Click a track to play it. If
  it's in what's playing already (the album, a playlist, a mixtape), the app
  jumps to it there: what follows stays as it was, and so do shuffle and
  repeat. If it isn't (you had put on just the one song), the album plays on
  from it. The
  album is looked up only when you flip the sleeve, by asking YouTube Music
  (its own web API, anonymously; only the song's ID is sent) which album the
  song belongs to. (For an album YouTube Music lists by its music videos, the
  songs themselves are found by its search, as on the shelf: their titles and
  the artist are sent.)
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
  rainbow record beside the tonearm's pivot opens the vinyl looks, with a
  **Mix / One look** switch at the top:
  - **Mix** shows every look as a record: tick the ones you like and each
    song is pressed in one of them, the same one every time it plays
    (**All**: fully random; **Black**: every record classic black). **Rare
    stay rare** keeps specials like glow in the dark occasional; untick it
    for an even mix.
  - **One look** presses every record in one look: a made-up song's record
    sits half out of its sleeve, and a wheel of five looks curves around
    it, the chosen one in the middle and named, its neighbours dimmer.
    Click a look or scroll and the wheel turns a step at a time (half a
    second, calm); the big record fades to the new look, and once the wheel
    rests every record (platter, crate, shelf, flight, mini players) fades
    into it. Each record keeps its own colours and its own swirl or
    splatter. Right-click a look in Mix → **Only…** does the same in one
    click.
  The ticks are kept while One look is on, so back in **Mix** every record
  has its old look again. Nothing is stored per record, so shelf records
  follow the choice too; friends' records keep their own. View → **Vinyl
  Looks** (Mix of Ticked Looks, One Look ▸, the looks to tick) and
  **Colored Vinyl** do the same from the menu.
- **Turntables**: the record can sit on one of five decks: today's deck
  (the record on its own, the default), **Silver DJ** (direct drive, strobe
  dots, S-shaped arm, pitch slider), **White ’60s** (white plinth, light wood
  sides), **Walnut ’70s** (walnut, brushed aluminium, belt drive)
  and **Suitcase** (turquoise case, speaker in the deck). The small
  turntable button beside the rainbow record (the two sit in the same spot
  on every deck) moves to the next deck in one
  click; View → **Turntable** goes straight to any of them (or **Next
  Turntable**). The plinth crossfades in 0.6 s while the record keeps
  spinning, and the choice is kept across launches. Knobs, sliders and speed
  switches are only decoration: they never change the sound, speed or volume.
  The strobe dots turn with the platter; nothing redraws while the deck is
  still. Mini, pill and notch look the same on every deck.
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
  Lyrics, Up next, the keep button, the Shelf, the turntable and vinyl looks
  buttons (lit together), the sizes, and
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
  radio as it is now, played back in its own order (and sends any of the three
  to a friend, see below). Records stand as spines in
  a frosted glass shelf in the deck's own light, each in a colour from its cover (albums a fatter gatefold,
  mixtapes a hand-written card), A–Z by artist behind letter dividers or most
  recently added first. Rest the pointer on a spine and its record tips out of the row to show its cover, click to pull it out,
  then **Play** it (or any song on an album or mixtape) or **Take off shelf**.
  The **My shelf | YouTube Music library | From friends** switch shows instead the albums
  saved in your YouTube Music library (read through the signed-in page, synced
  each time you open it, ↻ to sync now; never changed), with **Keep on my
  shelf** to copy one here. Albums YouTube Music lists by their music videos
  play their songs instead. **From friends** has every record friends sent you (see
  below), newest first or A–Z by who sent it.
  **File → Export Shelf…** saves a copy of your shelf as a JSON file, friends' records
  and all, and
  **Import Shelf…** brings one back, on this Mac or another: records already
  on the shelf stay as they are, the rest are added (a song already on a kept
  album isn't added again, and an imported album takes in its songs you'd kept
  on their own, as Keep does); nothing else is taken off. If the shelf's file
  is ever damaged, the app keeps it aside (`shelf.unreadable-….json`, next to
  `shelf.json` in `~/Library/Application Support/Vinyl33`) instead of saving
  over it.
- **Send a record to a friend**: a song, a whole album or a mixtape. From the
  deck, click the **▾** beside the keep button and pick one under **Send to a
  Friend**: the song that's playing, its album, or Up next as a mixtape (none of
  them has to be on your shelf). Or pull any record out of the shelf, on either side of its switch, and
  press **Send to a Friend** (dimmed while an album's songs are still being
  fetched). It becomes a one-off record in a home-made sleeve: plain brown card, written on by hand. Write who it's for, who it's from
  (remembered for next time), what it's called (it starts as the song's, album's or mixtape's name) and a short note, and they're
  on the sleeve as you type them: its name in black marker, and under it, in pen, who it's for, your note and your name. No two
  letters are quite the same, and the same record always looks the same. Chinese and Korean are written by hand too; a name in
  an alphabet the pens don't have is in the Mac's own letters. A name can be as long as it is (up to 60 letters): a long one goes over two or
  three lines. **Press It and Copy the
  Link** puts a link on the clipboard to paste into any chat. A record takes up
  to 30 songs (fewer if their names are very long, so the link gets through chat
  apps); the screen says plainly how many go, and why if it isn't all of them (they
  don't fit, or couldn't be found on YouTube Music).
  - **With the app**, opening the link brings the record in the post: a white
    paper mailer with your name across it in marker lands on the dimmed deck. Pull its red tab to the left, all the way
    across (or just click it), and the strip tears off behind it; let go before a third of the
    way and it lies back down. The record
    slides out of it in its sleeve, with the note written on it. **Play It** plays its
    songs in order, and its own sleeve and label stay on the turntable for the whole
    record. Esc closes it. Whatever is playing plays on until you press Play It, and a record that
    comes during the welcome tour or What's New waits its turn. With Reduce Motion
    everything just fades.
  - **It's never lost**: a record is saved on your shelf, under **From friends**, the moment it
    comes, whatever you do next (the same link opened again doesn't make a second one). It's a
    brown card spine with its name in marker and who it's from in pen, and its sleeve and orange label are
    back whenever you play it. Pull it out for the note, the day it came and its songs, to send it
    on, or to **Open the parcel again**. **Take off shelf** deletes it, and asks first. A parcel you
    closed without opening stands in the row as its little white mailer: click it to open it.
  - **Without it**, the link is a web page, dark like the app, with the same sleeve written the same way, and the songs,
    each a link to YouTube Music (a small line above them says so). It works on a phone, where the note is there in plain type as well.
  - Everything is in the link itself, after the `#`, which browsers don't send to
    the web host: no server, no account, and nobody else is told who sent what. (Anyone
    who has the link can read it.) The page loads nothing but its own files and
    the songs' cover pictures from YouTube.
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
  shows the line being sung when the song has timed lyrics. Both stay on top across Spaces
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
  spinning record + audio bars (and, when the song has timed lyrics, the line being
  sung in a slim strip under the notch; it stays open from one such song to the next); hover it to expand into a player (seek,
  transport, the synced lyric line, the mode switcher). Falls back
  to a top-centre pill on notchless screens.
- **Controls from other apps**: a desk badge or another app on your Mac can
  play, pause and change songs, just as the buttons on the deck do
- **Gapless-aware timing**: position/duration come from the player bar (the
  raw `<video>` clock spans multiple tracks on YTM), so times always match
  what the web UI would show.

## First launch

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
