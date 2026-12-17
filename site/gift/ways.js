// What the page offers with a record: on a Mac, opening it in the app. The
// app is only for Mac, so anywhere else it says what the app is instead.

const HOME = 'https://github.com/CodeSeeker10065/vinyl33';

/// (An iPad calls itself a Mac, but a Mac has no touch screen.)
export const onAMac = ({ platform = '', maxTouchPoints = 0 }) => /^Mac/.test(platform) && maxTouchPoints < 2;

/// → { open, get: { text, href }, about, pressed }. A page can't tell whether
/// the app is there, nor whether pressing Open did anything. So it never says
/// it knows: `about` is there from the start, `pressed` once Open is pressed.
export function ways(browser) {
  return onAMac(browser) ? {
    open: true,
    get: { text: 'Get Vinyl 33⅓', href: HOME + '/releases/latest' },
    about: 'Don’t have it yet? Get it first, it’s free. Then press Open here.',
    pressed: 'Nothing opened? Get the newest Vinyl 33⅓, then come back here and press Open again.',
  } : {
    open: false,
    get: { text: 'Get Vinyl 33⅓ for Mac', href: HOME },
    about: 'Vinyl 33⅓ is a free Mac app that plays YouTube Music on a turntable. Open this same link on a Mac to put your record on.',
    pressed: '',
  };
}

/// A finger or a mouse? A phone or a tablet says what it is, but for an iPad
/// that calls itself a Mac, and an Android one a Linux. (A Windows laptop
/// with a touch screen has a mouse as well.)
const byTouch = ({ platform = '', maxTouchPoints = 0, userAgent = '' }) =>
  /^iP|^Android/.test(platform) || /\bAndroid\b/.test(userAgent) || (/^Mac|^Linux (arm|aarch)/.test(platform) && maxTouchPoints > 1);

/// What pressing a song does, just above them.
export const hint = (browser, songs) => `${byTouch(browser) ? 'Tap' : 'Click'} ${songs === 1 ? 'the' : 'a'} song to hear it on YouTube Music`;

/// A song on YouTube Music.
export const song = (id) => 'https://music.youtube.com/watch?v=' + encodeURIComponent(id);
