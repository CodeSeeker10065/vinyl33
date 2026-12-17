// How a record's name is broken into lines and stretched on the web page
// (site/gift/title.js): without a browser, its letters' widths from a table.
// The app lays out the same titles the same way (BigWordsTests.swift).
import assert from 'node:assert/strict';
import { readFileSync, writeFileSync } from 'node:fs';
import { test } from 'node:test';
import { lay, pieces } from '../../site/gift/title.js';

const file = new URL('../Vinyl33Tests/Fixtures/big_words.json', import.meta.url);
const fixture = JSON.parse(readFileSync(file, 'utf8'));
const letters = (text) => Array.from(new Intl.Segmenter('en').segment(text), (part) => part.segment);

const measure = (text) => {
  const all = letters(text).map((letter) => fixture.letters[letter] ?? assert.fail(`no ${letter}`));
  const sum = (k) => all.reduce((sum, one) => sum + one[k], 0), most = (k) => Math.max(...all.map((one) => one[k]));
  return { widths: [sum(0), sum(1), sum(2)], left: all[0][3], right: all.at(-1)[4], top: most(5), bottom: most(6) };
};
const laid = (one) => lay(one.text, one.height, measure, one);
const words = (lines) => lines.map((line) => line.text);
const on = (text) => laid({ text, height: 0.915 });

if (process.env.WRITE_BIG_WORDS) {
  const round = (x) => Math.round(x * 1e7) / 1e7;
  for (const one of fixture.cases) {
    one.lines = laid(one).map((line) => [line.text, ...[line.x, line.y, line.size, line.width, line.stretch].map(round)]);
  }
  const rows = (list, row) => `[\n${list.map((one) => `    ${row(one)}`).join(',\n')}\n  ]`;
  writeFileSync(file, `{\n  "about": ${JSON.stringify(fixture.about)},\n  "letters": {\n${
    Object.entries(fixture.letters).map(([letter, one]) => `    ${JSON.stringify(letter)}: ${JSON.stringify(one)}`).join(',\n')}\n  },\n  "cases": ${
    rows(fixture.cases, (one) => JSON.stringify(one))}\n}\n`);
}

test('titles are laid out as the app lays them out', () => {
  for (const one of fixture.cases) {
    const lines = laid(one);
    assert.deepEqual(words(lines), one.lines.map((line) => line[0]), one.text);
    lines.forEach((line, i) => {
      [line.x, line.y, line.size, line.width, line.stretch].forEach((value, k) => {
        assert.ok(Math.abs(value - one.lines[i][k + 1]) < 1e-5, `${one.text}, line ${i}: ${value}, not ${one.lines[i][k + 1]}`);
      });
    });
  }
});

test('every line runs from edge to edge, and none is squeezed or cut too much', () => {
  for (const one of fixture.cases) {
    const lines = laid(one), crop = one.crop ?? 0.05, most = one.most ?? 6;
    assert.ok(lines.length <= most, one.text);
    for (const line of lines) {
      assert.ok(line.width >= 62 && line.width <= 125 && line.stretch > 0.71 && line.stretch < 1.34, `${one.text}: ${line.text} ${line.width} ${line.stretch}`);
      const at = measure(line.text), k = line.width;
      const long = k < 100 ? at.widths[0] + (at.widths[1] - at.widths[0]) * (k - 62) / 38 : at.widths[1] + (at.widths[2] - at.widths[1]) * (k - 100) / 25;
      const edge = at.right * long / at.widths[1]; // (its last letter's own empty side)
      const ends = line.x + (long - edge) * line.size * line.stretch;
      if (one.text === 'I') continue; // (as tall as the sleeve: that's as wide as it goes)
      assert.ok(line.x <= 0 && ends >= 0.98 && ends < 1.03, `${one.text}: ${line.text} ends at ${ends}`);
    }
    const last = lines.at(-1);
    if (last) assert.ok(last.y <= one.height * (1 + crop) + 1e-6 && last.y >= one.height * 0.9, `${one.text} stands at ${last.y}`);
  }
});

test('where it is broken', () => {
  assert.deepEqual(words(on('Songs for the night bus')), ['SONGS', 'FOR THE NIGHT', 'BUS']);
  assert.deepEqual(words(on('Hi')), ['HI']);
  assert.deepEqual(words(on('   ')), []);
  assert.deepEqual(pieces('drum-and-bass').map((piece) => piece.text), ['DRUM-', 'AND-', 'BASS']);
  assert.deepEqual(pieces('U2 and T-Pain').map((piece) => piece.text), ['U2', 'AND', 'T-PAIN']);
  // Every letter's there, whatever it's broken into.
  for (const { text } of fixture.cases) assert.equal(pieces(text).map((piece) => piece.text).join(''), text.toUpperCase().replace(/\s+/g, ''));
  // Chinese: a mark never begins a line, nor does an opening one end it.
  for (const line of words(on('下雨那個星期存下來的歌，關燈再聽。「第一首」'))) assert.doesNotMatch(line, /^[，。」]|「$/);
});
