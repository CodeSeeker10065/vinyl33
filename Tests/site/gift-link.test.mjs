// The web page reads a record's link just as the app does: the same vectors
// as Tests/Vinyl33Tests/GiftLinkTests.swift.
//   node --test Tests/site/*.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, readdirSync } from 'node:fs';
import { read, Unreadable } from '../../site/gift/link.js';
import { onAMac, song, ways } from '../../site/gift/ways.js';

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
  const page = ['page', 'link', 'ways', 'title', 'sleeve'].map((name) => file(`site/gift/${name}.js`)).join('\n');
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
  // The only files the styles name are the fonts beside them.
  const fonts = readdirSync(new URL('../../site/gift/fonts/', import.meta.url));
  for (const [css, folder] of [['gift.css', 'fonts/'], ['fonts/chinese.css', '']]) {
    const style = file('site/gift/' + css), named = [...style.matchAll(/url\(([^)]*)\)/g)].map((match) => match[1]);
    assert.ok(named.length > 0 && !/@import|https?:/.test(style), css);
    for (const name of named) assert.ok(name.startsWith(folder) && fonts.includes(name.slice(folder.length)), name);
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
  assert.equal(links.length, 2);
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

// The page itself, with just enough of a browser under it.
let copy = 0;
async function open(browser, fontless = false) {
  const element = () => {
    const classes = new Set(), on = {};
    return {
      classes, on, kids: [], classList: { toggle(name, is) { if (is) classes.add(name); else classes.delete(name); } },
      style: { setProperty(name, value) { this[name] = value; } }, getBoundingClientRect: () => ({ top: 0, bottom: 67, width: 100 }), remove() {},
      getContext: () => ({ measureText: (text) => ({ width: text.length * 100, actualBoundingBoxLeft: -4, actualBoundingBoxRight: text.length * 100 - 4, actualBoundingBoxAscent: 137, actualBoundingBoxDescent: 0 }) }),
      append(...kids) { this.kids.push(...kids); for (const kid of kids) kid.onload?.(); }, addEventListener(what, then) { on[what] = then; },
      replaceChildren(...rows) { this.rows = rows; this.kids = rows; },
    };
  };
  const parts = new Map(), page = {}, asked = [], head = element();
  const part = (id) => { if (!parts.has(id)) parts.set(id, element()); return parts.get(id); };
  Object.defineProperty(globalThis, 'navigator', { value: browser, configurable: true });
  Object.assign(globalThis, {
    document: { getElementById: part, createElement: element, head, fonts: fontless ? undefined : { load: async (font) => { asked.push(font); } } }, Image: function () { return element(); }, location: { hash: '' },
    addEventListener: (_, show) => { page.show = show; },
  });
  await import(`../../site/gift/page.js?${++copy}`);
  const settle = () => new Promise((done) => setTimeout(done, 5));
  return { part, asked, head, show: async (payload) => { location.hash = '#' + payload; await page.show(); await settle(); } };
}

test('the page says what was sent', async () => {
  const { part, show } = await open(browsers.mac);
  const counts = good.map(({ gift }) => gift.songs.length);
  assert.ok(counts.includes(1) && Math.max(...counts) > 1);
  for (const { payload, gift } of good) {
    await show(payload);
    const addresses = gift.songs.map(({ videoId }) => 'https://music.youtube.com/watch?v=' + videoId);
    assert.equal(part('listen').href, addresses[0]);
    assert.deepEqual(part('songs').rows.map((row) => row.kids[0].href), addresses);
    assert.ok(part('title').textContent.endsWith('pressed you a record'));
  }
});

test('on a Mac the main button opens the app, and pressing it is never a dead end', async () => {
  const { part, show } = await open(browsers.mac);
  await show(good[0].payload);
  assert.equal(part('open').hidden, false);
  assert.equal(part('open').href, 'vinyl33://gift#' + good[0].payload);
  assert.ok(!part('get').classes.has('dark'));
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
    assert.ok(part('get').classes.has('dark'));
    assert.equal(part('about').textContent, ways(browser).about);
  }
});

test('YouTube Music is a quiet link, not a button', () => {
  const html = file('site/gift/index.html');
  assert.match(html, /<a class="listen" id="listen"[^>]*>Listen on YouTube Music<\/a>/);
  assert.match(html, /<a class="pill dark" id="open" hidden>/);
  assert.equal(html.match(/pill dark/g).length, 1);
});

test('the sleeve has its name in big lines, and is said once', async () => {
  const { part, show } = await open(browsers.mac);
  for (const { payload, gift } of good) {
    await show(payload);
    const label = gift.card.label || (gift.card.from ? `A record from ${gift.card.from}` : 'A record for you');
    const count = gift.songs.length === 1 ? '1 song' : `${gift.songs.length} songs`;
    const lines = part('big').kids.filter((kid) => kid.className === 'line').map((kid) => kid.textContent);
    assert.equal(lines.join('').replace(/[\s-]/g, ''), label.toUpperCase().replace(/[\s-]/g, ''));
    assert.equal(part('sleeve').ariaLabel, `${label}, ${count}`);
    assert.equal(part('name').textContent, gift.card.to);
  }
  assert.match(file('site/gift/index.html'), /id="sleeve" role="img"/);
});

test('the Chinese font is only asked for when there is Chinese', async () => {
  const { head, asked } = await open(browsers.mac);
  await new Promise((done) => setTimeout(done, 5));
  asked.length = 0;
  const { fonts } = await import('../../site/gift/sleeve.js?fresh');
  await fonts('Één liedje für 33⅓ 🎉');
  assert.deepEqual([head.kids.length, asked], [0, ['900 100px "V33 Archivo"']]);
  for (const text of ['深夜巴士', 'Mei 的 mix', 'ねこ', '𠮷']) await fonts(text);
  assert.deepEqual(head.kids.map((link) => link.href), ['fonts/chinese.css']); // once
  assert.ok(asked.includes('900 100px "V33 Noto"'));
});

test('without fonts, or any way to measure, the record is still there', async () => {
  const { part, show } = await open(browsers.mac, true);
  part('big').append = () => { throw new Error('old browser'); };
  await show(good[0].payload);
  assert.equal(part('gift').hidden, false);
  assert.equal(part('big').textContent, good[0].gift.card.label);
  assert.ok(part('big').classes.has('plain'));
});

test('a lost record says so, big and plainly', async () => {
  const { part, show } = await open(browsers.iphone);
  await show(bad.find(({ why }) => why === 'newer').payload);
  assert.equal(part('lost').hidden, false);
  assert.equal(part('gift').hidden, true);
  assert.equal(part('lost-title').textContent, 'Pressed by a newer Vinyl 33⅓');
  assert.ok(part('lost-big').kids.length > 0);
});
