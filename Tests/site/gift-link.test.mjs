// The web page reads a record's link just as the app does: the same vectors
// as Tests/Vinyl33Tests/GiftLinkTests.swift.
//   node --test Tests/site/*.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync, readdirSync } from 'node:fs';
import { read, Unreadable } from '../../site/gift/link.js';
import { hint, onAMac, song, ways } from '../../site/gift/ways.js';

const file = (path) => readFileSync(new URL('../../' + path, import.meta.url), 'utf8');
const { good, bad } = JSON.parse(file('Tests/Vinyl33Tests/Fixtures/gift_links.json'));

for (const { name, payload, gift } of good) {
  test(`reads: ${name}`, async () => {
    assert.deepEqual(await read(payload), {
      ...gift.card, songs: gift.songs.map(({ videoId, title, artist }) => ({ id: videoId, title, artist })),
    });
  });
}

for (const { name, payload, why } of bad) {
  test(`refuses: ${name}`, async () => {
    await assert.rejects(read(payload), (problem) => problem instanceof Unreadable && problem.why === why);
  });
}

test('the page only ever puts text in as text', () => {
  const page = ['page', 'link', 'ways', 'handwriting', 'pens', 'sleeve'].map((name) => file(`site/gift/${name}.js`)).join('\n');
  for (const way of ['innerHTML', 'outerHTML', 'insertAdjacentHTML', 'document.write', 'eval(', 'Function(', 'setAttribute', 'srcdoc', 'DOMParser', 'fetch(', 'XMLHttpRequest', 'sendBeacon']) {
    assert.ok(!page.includes(way), way);
  }
});

test('nothing on the page comes from anywhere else', () => {
  const html = file('site/gift/index.html');
  const policy = html.match(/http-equiv="Content-Security-Policy" content="([^"]*)"/)[1];
  assert.match(policy, /^default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' https:\/\/i\.ytimg\.com; font-src 'self'; /);
  assert.ok(!/unsafe|\*/.test(policy));
  assert.ok(!/<script(?![^>]* src="page\.js")/.test(html) && !/<style|\sstyle=|\son[a-z]+=/i.test(html));
  // The only files the styles and the scripts name are the ones beside them.
  for (const [css, folder] of [['gift.css', ''], ['fonts/pens.css', 'fonts/']]) {
    const style = file('site/gift/' + css), named = [...style.matchAll(/url\(([^)]*)\)/g)].map((match) => match[1]);
    assert.ok(named.length > 0 && !/@import|https?:/.test(style), css);
    for (const name of named) assert.ok(existsSync(new URL('../../site/gift/' + folder + name, import.meta.url)), name);
  }
  for (const [name] of file('site/gift/sleeve.js').matchAll(/[\w/-]+\.(?:css|png|jpg)(?=')/g)) assert.ok(existsSync(new URL('../../site/gift/' + name, import.meta.url)), name);
});

test('every font has its licence beside it', () => {
  for (const folder of ['site/gift/fonts/', 'Resources/Fonts/']) {
    const files = readdirSync(new URL('../../' + folder, import.meta.url));
    for (const [font, licence] of [[/^(V33)?Archivo/i, 'Archivo'], [/^(V33)?Pen\./i, 'NothingYouCouldDo'], [/^(V33Pen)?Han[-.]/i, 'JasonHandwriting7'], [/^(V33Pen)?Hangul\./i, 'NanumPenScript']]) {
      assert.ok(files.some((name) => font.test(name) && !name.endsWith('.txt')), `${folder}: ${licence}`);
      assert.match(file(`${folder}${licence}-OFL.txt`), /SIL OPEN FONT LICENSE/i);
    }
    assert.equal(files.filter((name) => name.endsWith('.txt')).length, 4, folder);
  }
});

// In Safari a new tab takes over the page's own referrer policy. With
// "no-referrer" YouTube Music's calls said "Origin: null" there, which it
// refuses from anyone signed in: "Oops, something went wrong".
test('the page has no referrer policy a new tab could take over', () => {
  const html = file('site/gift/index.html').replace(/<!--[^]*?-->/g, '');
  assert.ok(!/<meta[^>]*\breferrer\b/i.test(html));
  assert.ok(!/referrer/i.test(file('site/gift/page.js').replace("link.rel = 'noopener noreferrer';", '').replace("picture.referrerPolicy = 'no-referrer';", '')));
});

test('instead each link and picture keeps the page to itself', () => {
  const html = file('site/gift/index.html').replace(/<!--[^]*?-->/g, ''), page = file('site/gift/page.js');
  const links = html.match(/<a\s[^>]*>/g).filter((link) => !link.includes('id="open"')); // (that one is the app's own)
  assert.equal(links.length, 1);
  for (const link of links) assert.match(link, /target="_blank" rel="noopener noreferrer"/);
  assert.match(page, /link\.rel = 'noopener noreferrer';/);
  assert.ok(page.indexOf("picture.referrerPolicy = 'no-referrer'") > 0);
  assert.ok(page.indexOf("picture.referrerPolicy = 'no-referrer'") < page.indexOf('picture.src = ')); // (before it loads)
});

test('a song is a plain address on YouTube Music, its ID as it came', () => {
  for (const id of ['madeupsong0', '-_-_AZaz09-', '___________']) {
    assert.equal(song(id), 'https://music.youtube.com/watch?v=' + id);
    assert.equal(new URL(song(id)).searchParams.get('v'), id);
  }
});

const browsers = {
  mac: { platform: 'MacIntel', maxTouchPoints: 0 }, iphone: { platform: 'iPhone', maxTouchPoints: 5 },
  ipad: { platform: 'MacIntel', maxTouchPoints: 5 }, android: { platform: 'Linux armv81', maxTouchPoints: 5 },
  windows: { platform: 'Win32', maxTouchPoints: 0 }, linux: { platform: 'Linux x86_64', maxTouchPoints: 0 }, unknown: {},
};

test('only a Mac is asked to open the app', () => {
  for (const [name, browser] of Object.entries(browsers)) {
    assert.equal(onAMac(browser), name === 'mac', name);
    const { open, get, about, pressed } = ways(browser);
    assert.equal(open, name === 'mac', name);
    assert.match(get.text, /^Get Vinyl 33⅓/);
    assert.match(get.href, /^https:\/\/github\.com\/CodeSeeker10065\/vinyl33(\/releases\/latest)?$/);
    assert.match(about, /free/);
    if (open) assert.match(pressed, /Get the newest/); else assert.match(about, /Mac app/);
  }
});

test('above the songs it says what pressing one does, in the words of what it is pressed with', async () => {
  const taps = ['iphone', 'ipad', 'android'];
  for (const [name, browser] of Object.entries(browsers)) {
    const press = taps.includes(name) ? 'Tap' : 'Click';
    assert.equal(hint(browser, 8), `${press} a song to hear it on YouTube Music`, name);
    assert.equal(hint(browser, 1), `${press} the song to hear it on YouTube Music`, name);
  }
  assert.match(hint({ platform: '', userAgent: 'Mozilla/5.0 (Linux; Android 16) Mobile', maxTouchPoints: 5 }, 2), /^Tap a /);
  assert.match(hint({ platform: 'Win32', maxTouchPoints: 10 }, 2), /^Click a /); // (a laptop you can also touch)
  const { part, show } = await open(browsers.iphone);
  for (const { payload, gift } of good) {
    await show(payload);
    assert.equal(part('hint').textContent, hint(browsers.iphone, gift.songs.length));
  }
  // Plain words, right above the songs, and not there on a page with none.
  const html = file('site/gift/index.html');
  assert.match(html, /<p class="hint" id="hint"><\/p>\s*<ol class="songs" id="songs"><\/ol>\s*<\/div>\s*<\/main>\s*<main id="lost"/);
});

// The page itself, with just enough of a browser under it.
let copy = 0;
async function open(browser, fontless = false) {
  const element = () => {
    const classes = new Set(), on = {};
    return {
      classes, on, kids: [], classList: { toggle(name, is) { if (is) classes.add(name); else classes.delete(name); } },
      style: { setProperty(name, value) { this[name] = value; } }, getBoundingClientRect: () => ({ top: 0, bottom: 67, width: 100 }), remove() {},
      clientWidth: 360, getContext: () => canvas, naturalWidth: 100,
      append(...kids) { this.kids.push(...kids); for (const kid of kids) kid.onload?.(); }, addEventListener(what, then) { on[what] = then; },
      replaceChildren(...rows) { this.rows = rows; this.kids = rows; },
    };
  };
  const pen = {
    measureText: (text) => ({ width: text.length * 200, actualBoundingBoxLeft: -8, actualBoundingBoxRight: text.length * 200 - 8, actualBoundingBoxAscent: 280, actualBoundingBoxDescent: 20 }),
    fillText(text) { inked.push(text); },
  };
  const canvas = new Proxy(pen, { get: (pen, what) => pen[what] ?? (() => {}), set: () => true });
  const parts = new Map(), page = {}, asked = [], inked = [], head = element();
  const part = (id) => { if (!parts.has(id)) parts.set(id, element()); return parts.get(id); };
  Object.defineProperty(globalThis, 'navigator', { value: browser, configurable: true });
  Object.assign(globalThis, {
    document: { getElementById: part, createElement: element, head, fonts: fontless ? undefined : { load: async (font) => { asked.push(font); } } }, Image: function () { const picture = element(); setTimeout(() => picture.onload?.()); return picture; }, location: { hash: '' },
    addEventListener: (what, then) => { if (what === 'hashchange') page.show = then; },
  });
  await import(`../../site/gift/page.js?${++copy}`);
  const settle = () => new Promise((done) => setTimeout(done, 12));
  return { part, asked, head, inked, show: async (payload) => { location.hash = '#' + payload; await page.show(); await settle(); } };
}

test('the page says what was sent', async () => {
  const { part, show } = await open(browsers.mac);
  const counts = good.map(({ gift }) => gift.songs.length);
  assert.ok(counts.includes(1) && Math.max(...counts) > 1);
  for (const { payload, gift } of good) {
    await show(payload);
    const addresses = gift.songs.map(({ videoId }) => 'https://music.youtube.com/watch?v=' + videoId);
    const links = part('songs').rows.map((row) => row.kids[0]);
    assert.deepEqual(links.map((link) => link.href), addresses);
    for (const link of links) assert.deepEqual([link.target, link.rel], ['_blank', 'noopener noreferrer']);
    assert.ok(part('title').textContent.endsWith('pressed you a record'));
  }
});

test('a long name is there whole', async () => {
  const { part, show } = await open(browsers.mac);
  const long = good.filter(({ gift }) => [...gift.card.to].length > 16), short = good.filter(({ gift }) => gift.card.to && [...gift.card.to].length <= 16);
  assert.ok(long.length > 3 && short.length > 3);
  for (const { payload, gift: { card } } of [...long, ...short]) {
    await show(payload);
    assert.equal(part('title').textContent, `${card.from || 'someone'} pressed you a record`);
    assert.equal(part('label-to').textContent, `for ${card.to}`);
    assert.equal(part('label-to').classes.has('long'), [...card.to].length > 16);
    assert.equal(part('title').classes.has('korean'), /[가-힣]/.test(card.from));
    const letters = (text) => text.replace(/\s/g, '').normalize('NFC');
    assert.ok(letters(said(part('sleeve')).join('')).includes('for' + letters(card.to)));
  }
});

// A letter is what's seen, in an older browser too.
test('a name has room for 60 letters, however they are counted', async () => {
  const { payload, gift } = good.find(({ name }) => name === 'never through a character');
  const { Segmenter } = Intl;
  try {
    Intl.Segmenter = undefined;
    assert.deepEqual(await read(payload).then(({ to, from }) => [to, from]), [gift.card.to, gift.card.from]);
  } finally { Intl.Segmenter = Segmenter; }
  assert.equal([...new Segmenter('en').segment(gift.card.from)].length, 60);
});

test('on a Mac the main button opens the app, and pressing it is never a dead end', async () => {
  const { part, show } = await open(browsers.mac);
  await show(good[0].payload);
  assert.equal(part('open').hidden, false);
  assert.equal(part('open').href, 'vinyl33://gift#' + good[0].payload);
  assert.ok(!part('get').classes.has('main'));
  const before = part('about').textContent;
  part('open').on.click();
  assert.notEqual(part('about').textContent, before);
  assert.equal(part('about').textContent, ways(browsers.mac).pressed);
});

test('anywhere else the main button is the app’s own page', async () => {
  for (const browser of [browsers.iphone, browsers.ipad, browsers.windows]) {
    const { part, show } = await open(browser);
    await show(good[0].payload);
    assert.equal(part('open').hidden, true);
    assert.ok(part('get').classes.has('main'));
    assert.equal(part('about').textContent, ways(browser).about);
  }
});

// One for a whole mixtape could only play its first song, or lead to YouTube.
test('no link claims to play the whole record: only its songs lead to YouTube Music', async () => {
  const html = file('site/gift/index.html').replace(/<!--[^]*?-->/g, '');
  const own = html.match(/<a\s[^>]*>/g).map((link) => link.match(/id="(\w+)"/)[1]);
  assert.deepEqual(own, ['open', 'get']);
  const all = html + ['page.js', 'ways.js', 'gift.css'].map((name) => file('site/gift/' + name)).join('\n');
  assert.ok(!/listen on|id="listen"|\.listen\b|\('listen'\)|www\.youtube\.com|watch_videos|[?&]list=/i.test(all));
  for (const browser of Object.values(browsers)) {
    const { part, show } = await open(browser);
    for (const { payload, gift } of good) {
      await show(payload);
      assert.doesNotMatch(part('get').href, /youtube/);
      if (!part('open').hidden) assert.match(part('open').href, /^vinyl33:/);
      assert.deepEqual(part('songs').rows.map((row) => new URL(row.kids[0].href).searchParams.get('v')), gift.songs.map(({ videoId }) => videoId));
    }
  }
});

test('there is one main button', () => {
  const html = file('site/gift/index.html');
  assert.match(html, /<a class="pill main" id="open" hidden>/);
  assert.equal(html.match(/pill main/g).length, 1);
});

// What's on the sleeve for a screen reader and to select: its words as text.
const said = (sleeve) => sleeve.kids.find((kid) => kid.className === 'said').kids.map((line) => line.textContent.trim());

test('what is written on the sleeve is there as real text too, in order', async () => {
  const { part, inked, show } = await open(browsers.mac);
  for (const { payload, gift: { card, songs } } of good) {
    inked.length = 0;
    await show(payload);
    const label = card.label || (card.from ? `A record from ${card.from}` : 'A record for you');
    const squeeze = (text) => text.replace(/[\s-]/g, ''), all = squeeze(said(part('sleeve')).join(''));
    assert.ok(all.startsWith(squeeze(label)), all);
    for (const words of [card.to, card.from, card.note]) assert.ok(all.includes(squeeze(words)), words);
    assert.ok(all.indexOf(squeeze(card.to)) <= all.lastIndexOf(squeeze(card.note)));
    assert.ok(squeeze(inked.join('')).length >= all.length); // (and it was inked)
    assert.equal(part('label').textContent, label);
    assert.equal(part('label-count').textContent, songs.length === 1 ? '1 song' : `${songs.length} songs`);
  }
  assert.ok(!/id="sleeve"[^>]*(aria-hidden|role)/.test(file('site/gift/index.html')));
});

test('the note is in plain type too, but only where the sleeve is small, and said once', async () => {
  const { part, show } = await open(browsers.iphone);
  for (const { payload, gift: { card } } of good) {
    await show(payload);
    assert.equal(part('note').textContent, card.note);
    assert.equal(part('note').hidden, !card.note);
  }
  assert.match(file('site/gift/index.html'), /id="note"[^>]*aria-hidden="true"/);
  const wide = file('site/gift/gift.css').split('@media (min-width: 700px) and (min-aspect-ratio: 6/5) {')[1].split('\n}')[0];
  assert.match(wide, /\.note \{ display: none; \}/);
});

test('the big pens are only asked for when they are written with', async () => {
  const { head, asked } = await open(browsers.mac);
  asked.length = 0;
  const { pens } = await import('../../site/gift/sleeve.js?fresh');
  await pens('Één liedje für 33⅓ 🎉 Песни');
  assert.deepEqual([head.kids.length, asked], [0, ['100px "V33 Pen"']]);
  for (const text of ['深夜巴士', 'Mei 的 mix', '심야 버스', '𠮷']) await pens(text);
  assert.deepEqual(head.kids.map((link) => link.href), ['fonts/pens.css']); // once
  assert.ok(asked.includes('100px "V33 Pen Han"') && asked.includes('100px "V33 Pen Hangul"'));
});

test('without fonts, or any way to measure, the record is still there', async () => {
  const { part, show } = await open(browsers.mac, true);
  const create = document.createElement;
  document.createElement = (kind) => Object.assign(create(kind), kind === 'canvas' ? { getContext: () => null } : {});
  await show(good[0].payload);
  const { card } = good[0].gift;
  assert.equal(part('gift').hidden, false);
  assert.ok(part('sleeve').classes.has('plain'));
  assert.equal(part('sleeve').kids[0].textContent, [card.label, `for ${card.to}`, card.note, card.from].join('\n'));
});

test('a lost record says so, big and plainly', async () => {
  const { part, show } = await open(browsers.iphone);
  await show(bad.find(({ why }) => why === 'newer').payload);
  assert.equal(part('lost').hidden, false);
  assert.equal(part('gift').hidden, true);
  assert.equal(said(part('lost-title')).join(' '), 'Pressed by a newer Vinyl 33⅓');
  assert.ok(part('lost-words').textContent.length > 20);
});
