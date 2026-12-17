// Where every letter of a record's sleeve goes on the web page
// (site/gift/handwriting.js): without a browser, its letters' measures from a
// table. The app writes the same words in the same places
// (HandwritingTests.swift).
import assert from 'node:assert/strict';
import { readFileSync, writeFileSync } from 'node:fs';
import { test } from 'node:test';
import { breaks, chance, face, isHan, RULES, shade, SHADES, sleeve, tidy } from '../../site/gift/handwriting.js';

const file = new URL('../Vinyl33Tests/Fixtures/handwriting.json', import.meta.url);
const fixture = JSON.parse(readFileSync(file, 'utf8'));
const letters = (text) => Array.from(new Intl.Segmenter('en').segment(text), (part) => part.segment);

// (A stretch in the device's own font is as long as its letters.)
const measure = (by, text) => {
  const all = letters(text).map((letter) => fixture.letters[letter] ?? [0.55, 0.05, 0.5, 0.7, 0.1]);
  const before = all.slice(0, -1).reduce((sum, one) => sum + one[0], 0);
  return { wide: before + all.at(-1)[0], left: all[0][1], right: before + all.at(-1)[2], top: Math.max(...all.map((one) => one[3])), bottom: Math.max(...all.map((one) => one[4])) };
};
const round = (x) => Math.round(x * 1e6) / 1e6;
const numbers = (unit) => ['x', 'y', 'size', 'across', 'tall', 'turn', 'lean', 'nib'].map((key) => round(unit[key]));

if (process.env.WRITE_HANDWRITING) {
  for (const one of fixture.cases) {
    const page = sleeve(one.words, measure);
    one.lines = page.lines.map((line) => [line.role, line.text, round(line.x), round(line.y), round(line.size)]);
    one.units = page.units.map((unit) => [unit.text, unit.face, unit.role, ...numbers(unit)]);
    one.box = page.box && ['left', 'right', 'top', 'bottom'].map((key) => round(page.box[key]));
  }
  const rows = (list) => `[\n${list.map((one) => '    ' + JSON.stringify(one)).join(',\n')}\n  ]`;
  writeFileSync(file, `{\n  "about": ${JSON.stringify(fixture.about)},\n  "letters": ${JSON.stringify(fixture.letters)},\n  "cases": ${rows(fixture.cases)}\n}\n`);
}

const near = (a, b, what) => a.forEach((value, i) => assert.ok(Math.abs(value - b[i]) < 2e-6, `${what}: ${a}, not ${b}`));

test('every letter is where the app puts it', () => {
  for (const one of fixture.cases) {
    const page = sleeve(one.words, measure), name = one.words.title || JSON.stringify(one.words);
    assert.deepEqual(page.lines.map((line) => [line.role, line.text]), one.lines.map((line) => line.slice(0, 2)), name);
    assert.deepEqual(page.units.map((unit) => [unit.text, unit.face, unit.role]), one.units.map((unit) => unit.slice(0, 3)), name);
    page.lines.forEach((line, i) => near([line.x, line.y, line.size], one.lines[i].slice(2), name));
    page.units.forEach((unit, i) => near(numbers(unit), one.units[i].slice(3), `${name} ${unit.text}`));
    if (one.box) near([page.box.left, page.box.right, page.box.top, page.box.bottom], one.box, name); else assert.equal(page.box, null);
  }
});

test('one group: one left edge, bare card on the right, as much above as below', () => {
  for (const { words } of fixture.cases) {
    const { box, lines } = sleeve(words, measure);
    if (!box) continue;
    const name = JSON.stringify(words);
    assert.ok(Math.abs(box.left - RULES.left) < 1e-9, name);
    assert.ok(box.right <= 0.8, `${name} ends at ${box.right}`);
    assert.ok(Math.abs(box.top - (1 - box.bottom)) < 1e-9 && box.top > 0.08, `${name}: ${box.top}`);
    for (const line of lines) if (line.role !== 'from' || !words.note) assert.ok(Math.abs(line.x - RULES.left) < 1e-9, `${name}: ${line.text}`);
  }
});

test('names and note keep their size, the title takes what is left', () => {
  const sizes = ({ words }) => Object.fromEntries(sleeve(words, measure).lines.map((line) => [line.role, line.size]));
  for (const one of fixture.cases) {
    const at = sizes(one), { title, to, from, note } = one.words, plain = ![title, to, from, note].some((text) => isHan(text ?? '') || /[가-힣]/.test(text ?? ''));
    if (plain && (to ?? '').length < 12 && at.to) assert.equal(at.to, RULES.names.size);
    if (plain && at.note && Math.max(to?.length ?? 0, from?.length ?? 0) < 17 && note.length < 141 && !note.includes('W')) assert.equal(at.note, RULES.note.size);
    if (at.title) assert.ok(at.title <= RULES.title.most + 1e-9, title);
  }
});

test('a long name goes over a few lines: whole, its words too, and no smaller than can be read', () => {
  const named = (words, role) => sleeve({ title: 'Hi', ...words }, measure).lines.filter((line) => line.role === role);
  const joined = (lines) => lines.map((line) => line.text).join(' ');
  for (const name of ['Christopher Wells', 'Grandma Rosalind and Grandpa Joe', 'Alexandra Konstantinopolskaya and the Northern Lighthouse Cr',
    '할머니와 할아버지 그리고 우리 동네의 모든 고양이들', 'Александра Константинопольская и все остальные']) {
    for (const note of ['', 'Loud.']) {
      const to = named({ to: name, note }, 'to'), from = named({ from: name, note }, 'from');
      assert.equal(joined(to), 'for ' + name); // (put together with spaces: no word was broken)
      assert.equal(joined(from), (note ? '' : 'from ') + name);
      assert.ok(to.length > 1 && to.every((line) => line.size > 0.04) || name.length < 20, name);
      assert.notEqual(to[0].text, 'for');
    }
  }
  assert.deepEqual(named({ to: 'Alexandra Featherstonehaugh-Cholmondeley' }, 'to').map((line) => line.text), ['for Alexandra', 'Featherstonehaugh-', 'Cholmondeley']);
  // One endless word is broken, as no line would take it.
  assert.ok(named({ to: 'W'.repeat(60) }, 'to').every((line) => line.size > 0.03));
  // Up to 16 letters it's on one line, as it always was.
  for (const name of ['Grandma Rosalind', 'W'.repeat(16), '夜'.repeat(16)]) assert.equal(named({ to: name }, 'to').length, 1);
});

test('what is said, and what is left out', () => {
  const said = (words) => sleeve(words, measure).lines.map((line) => line.text);
  assert.deepEqual(said({ title: 'Hi', to: 'Mei', from: 'Lena' }), ['Hi', 'for Mei', 'from Lena']);
  assert.deepEqual(said({ title: 'Hi', from: 'Lena', note: 'Loud.' }), ['Hi', 'for you', 'Loud.', 'Lena']);
  assert.deepEqual(said({ title: 'A record for you' }).join(' '), 'A record for you');
  assert.deepEqual(said({ title: 'A record from Lena', to: 'Mei', from: 'Lena' }).slice(-1), ['for Mei']); // once is enough
  assert.deepEqual(said({ title: 'Lost in the post', to: 'Mei', bare: true }).join(' '), 'Lost in the post');
  assert.deepEqual(said({}), ['for you']);
});

test('a name or a title a pen lacks a letter of is all in one other face', () => {
  const faces = (text, words = { title: text }) => [...new Set(sleeve(words, measure).units.filter((unit) => unit.role === 'title').map((unit) => unit.face))];
  assert.deepEqual(faces('Één liedje'), ['pen']);
  assert.deepEqual(faces('Mei 的 mix'), ['pen', 'han']);
  assert.deepEqual(faces('심야 버스'), ['hangul']);
  assert.deepEqual(faces('Party 🎉 time'), ['pen', 'picture']);
  for (const text of ['Песни', 'Nhạc đêm', 'ねこの歌', 'أغاني', 'Mei 的 ねこ']) assert.deepEqual(faces(text), ['plain'], text);
  const named = sleeve({ title: 'Hi', to: 'Аня' }, measure).units.filter((unit) => unit.role === 'to');
  assert.deepEqual(named.map((unit) => unit.text), ['f', 'o', 'r', 'Аня']);
});

test('a letter stays as it was written while more is written after it', () => {
  const start = (note) => sleeve({ title: 'Hi', to: 'Mei', note }, measure).units.filter((unit) => unit.role === 'note').slice(0, 5).map((unit) => [unit.across, unit.tall, unit.lean]);
  assert.deepEqual(start('Saved'), start('Saved these from the week'));
  const n = chance('title/0/S'), all = Array.from({ length: 2000 }, () => n());
  assert.ok(Math.abs(all.reduce((a, b) => a + b) / 2000) < 0.1 && Math.max(...all.map(Math.abs)) <= 3);
  assert.equal(chance('title/0/S')(), all[0]);
});

test('odds and ends', () => {
  assert.equal(tidy('  Café   noir \n  ok '), 'Café noir\nok');
  assert.deepEqual([face('a'), face('夜'), face('밤'), face('🎂'), face('❤️'), face('я')], ['pen', 'han', 'hangul', 'picture', 'picture', null]);
  assert.deepEqual(breaks('Hi', 0.5, 0.2, measure).lines, ['Hi']);
  for (const song of ['', 'madeupsong0', '-_-_AZaz09-']) assert.ok(SHADES.includes(shade(song)));
});
