// The web page reads a record's link just as the app does: the same vectors
// as Tests/Vinyl33Tests/GiftLinkTests.swift.
//   node --test Tests/site/*.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { read, Unreadable } from '../../site/gift/link.js';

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
  const page = file('site/gift/page.js') + file('site/gift/link.js');
  for (const way of ['innerHTML', 'outerHTML', 'insertAdjacentHTML', 'document.write', 'eval(', 'Function(', 'setAttribute', 'srcdoc', 'DOMParser', 'fetch(', 'XMLHttpRequest', 'sendBeacon']) {
    assert.ok(!page.includes(way), way);
  }
});

test('nothing on the page comes from anywhere else', () => {
  const html = file('site/gift/index.html');
  const policy = html.match(/http-equiv="Content-Security-Policy" content="([^"]*)"/)[1];
  assert.match(policy, /^default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' https:\/\/i\.ytimg\.com; /);
  assert.ok(!/unsafe|\*/.test(policy));
  assert.ok(!/<script(?![^>]* src="page\.js")/.test(html) && !/<style|\sstyle=|\son[a-z]+=/i.test(html));
  assert.ok(!/@import|url\(/.test(file('site/gift/gift.css')));
});

// The page itself, with just enough of a browser under it.
test('the page says what was sent', async () => {
  const element = () => ({ classList: { toggle() {} }, append() {}, addEventListener() {}, replaceChildren(...rows) { this.rows = rows; } });
  const parts = new Map();
  const part = (id) => { if (!parts.has(id)) parts.set(id, element()); return parts.get(id); };
  Object.assign(globalThis, {
    document: { getElementById: part, createElement: element }, Image: function () { return element(); }, location: { hash: '' },
    matchMedia: () => ({ matches: true, addEventListener() {} }), addEventListener: (_, show) => { globalThis.show = show; },
  });
  await import('../../site/gift/page.js');
  const counts = good.map(({ gift }) => gift.songs.length);
  assert.ok(counts.includes(1) && Math.max(...counts) > 1);
  for (const { payload, gift } of good) {
    location.hash = '#' + payload;
    await globalThis.show();
    assert.equal(part('first').textContent, gift.songs.length === 1 ? 'Play the song' : 'Play the first song');
    assert.equal(part('songs').rows.length, gift.songs.length);
    assert.ok(part('title').textContent.endsWith('pressed you a record'));
  }
});
