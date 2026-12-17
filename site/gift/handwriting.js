// What's written on a friend's record, and where every letter goes: one
// group, low and left, with as much bare card above it as below. The app's
// Gift/Handwriting.swift follows the same rules with the same chance in them,
// so a record looks the same in both, every time: change both together. Both
// are tested with the same words (handwriting.json). Everything's in shares
// of the sleeve's side, down from its top left corner.
import { HAN, HANGUL, MARKS, PEN } from './pens.js';

export const RULES = {
  left: 0.135, width: 0.655, gap: 0.052,
  title: { width: 0.582, height: 0.262, most: 0.2153, lead: 0.9, nib: 0.00729, thick: 0.036, wild: 0.75, slope: 0.012, lines: 4, long: 30 }, // (longer, it's "A record from …" and a long name: its words are kept as a name's are)
  // (One with more code points than `short` goes over a few lines, `height` high together, rather than get
  // small on one. A word in it longer than `word`, in ems, may be broken.)
  names: { size: 0.0694, nib: 0.00156, wild: 0.85, short: 16, height: 0.165, word: 15 },
  note: { size: 0.043, lead: 1.05, nib: 0.00083, wild: 0.75, most: 0.5 },
  space: 0.3,
};
/// How each pen's letters sit beside the Latin one's: their size, how far on
/// the next is set, how broad the nib is.
export const FACES = {
  pen: { scale: 1, step: 1, nib: 1 },
  han: { scale: 0.86, step: 0.9, nib: 0.66 },
  hangul: { scale: 1.25, step: 1, nib: 0.66 },
  plain: { scale: 0.86, step: 1, nib: 0.4 }, // whatever the device has for other alphabets
  picture: { scale: 0.86, step: 1.06, nib: 0 }, // emoji and signs
};

// Chance

const seed = (text) => {
  let hash = 0x811c9dc5;
  for (let i = 0; i < text.length; i++) hash = Math.imul(hash ^ text.charCodeAt(i), 0x01000193);
  return hash >>> 0;
};
/// The same numbers every time for the same words: about -3 to 3, mostly near 0.
export function chance(text) {
  let state = seed(text);
  const next = () => {
    state = (state + 0x6d2b79f5) >>> 0;
    let t = Math.imul(state ^ (state >>> 15), state | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
  return () => (next() + next() + next() - 1.5) * 2;
}

// Letters and pens

const splitter = typeof Intl !== 'undefined' && Intl.Segmenter ? new Intl.Segmenter('en') : null;
const letters = (text) => (splitter ? Array.from(splitter.segment(text), (part) => part.segment) : Array.from(text));
const bits = (packed) => { const text = atob(packed); return (at) => at >= 0 && at < text.length * 8 && (text.charCodeAt(at >> 3) >> (at & 7) & 1) === 1; };
const han = bits(HAN), hangul = bits(HANGUL), pen = new Set(PEN), marks = new Set(MARKS);
const SIGN = /^[\p{S}\p{No}\p{Emoji_Presentation}]|[️⃣]/u;
const SAME = { '‐': '-', '‑': '-', '‒': '–', '―': '—', '′': "'", '″': '"', ' ': ' ', ' ': ' ', '　': ' ' };

/// The words as they're written: accents one with their letter, only plain spaces.
export const tidy = (text) => letters(text.normalize('NFC')).map((letter) => SAME[letter] ?? letter).join('').replace(/[^\S\n]+/g, ' ').replace(/ ?\n ?/g, '\n').trim();

/// The pen that has `letter`; none does: null.
export function face(letter) {
  const code = letter.codePointAt(0);
  if (letter.length === (code > 0xffff ? 2 : 1)) {
    if (pen.has(letter)) return 'pen';
    if (marks.has(letter) || han(code - 0x3400)) return 'han';
    if (hangul(code - 0xac00)) return 'hangul';
  }
  return SIGN.test(letter) ? 'picture' : null;
}
/// From one line of a long name to the next. (Korean letters stand taller.)
const nameLead = (name) => (isHan(name) || /[가-힣]/.test(name) ? 1.12 : 1);
const lacks = (text) => letters(text).some((letter) => letter !== ' ' && letter !== '\n' && !face(letter));
/// Chinese, Japanese: can be broken between any two letters.
const wide = (letter) => { const code = letter.codePointAt(0); return (code > 0x2e7f && code < 0xac00) || (code >= 0xf900 && code < 0x1f000) || (code >= 0x20000 && code < 0x32400); };
export const isHan = (text) => letters(text).some(wide);
const CLOSING = /^[，。、！？：；）」』》〉】…～ー々ぁぃぅぇぉっゃゅょァィゥェォッャュョ]/u, OPENING = /[（「『《〈【]$/u;

/// What a name may be broken into: its words; a double one after its hyphen;
/// and letters only where a whole line wouldn't take the word.
function nameParts(word, measure, plain) {
  const all = letters(word);
  if (isHan(word)) return runs(all);
  const parts = [[]];
  for (const letter of all) { parts.at(-1).push(letter); if (letter === '-') parts.push([]); }
  return parts.filter((part) => part.length).flatMap((part) => (long(part.join(''), measure, plain) > RULES.names.word ? part.map((letter) => [letter]) : [part]));
}

/// → [{ text, face }]: single letters where a pen has them, else whole
/// stretches in the device's own font. `plain`: all of it is.
function pieces(text, plain) {
  if (plain) return text ? [{ text, face: 'plain' }] : [];
  const out = [];
  for (const word of text.split(/( )/)) {
    if (word === '') continue;
    const all = letters(word);
    const parts = isHan(word) ? runs(all) : [all];
    for (const part of parts) {
      if (part.every((letter) => letter === ' ' || face(letter))) {
        out.push(...part.map((letter) => ({ text: letter, face: letter === ' ' ? null : face(letter) })));
      } else {
        const before = out.at(-1), gap = out.at(-2);
        if (before?.face === 'plain') before.text += part.join('');
        else if (before?.text === ' ' && gap?.face === 'plain') { out.pop(); gap.text += ' ' + part.join(''); } else out.push({ text: part.join(''), face: 'plain' });
      }
    }
  }
  return out;
}
/// In Chinese each letter's a word; Latin in it stays together.
function runs(all) {
  const out = [];
  all.forEach((letter, i) => {
    if (i > 0 && !wide(letter) && !wide(all[i - 1])) out.at(-1).push(letter); else out.push([letter]);
  });
  return out;
}

/// How long `text` is in ems, as it's set down.
export function long(text, measure, plain) {
  let at = 0;
  for (const piece of pieces(text, plain)) at += piece.face ? measure(piece.face, piece.text).wide * FACES[piece.face].scale * FACES[piece.face].step : RULES.space;
  return at;
}

// A few lines in one hand

/// → { units, left, right, top, bottom }: each letter where it's set down, the first line standing on 0,
/// and where the ink is. `before`: what the first one begins with in the pen, `plain` or not. A unit's turned and leant about the middle of its foot, at x, y.
export function write(lines, { role, size, nib, wild, measure, lead = 1, slope = 0, plain = false, before = '', right = null }) {
  const units = [], box = { left: Infinity, right: -Infinity, top: Infinity, bottom: -Infinity };
  let down = 0, count = 0;
  lines.forEach((text, row) => {
    const own = chance(`${role}/${row}`), tilt = own() * 0.012 * wild + slope, pitch = own(), shift = own();
    if (row > 0) down += lead * size * (1 + pitch * 0.02 * wild);
    let at = 0, walk = 0;
    const line = [];
    const start = row === 0 ? before : '';
    for (const piece of [...pieces(start, false), ...pieces(text.slice(start.length), plain)]) {
      const n = chance(`${role}/${count}/${piece.text}`);
      count += piece.text.length;
      if (!piece.face) { at += RULES.space * size * (1 + n() * 0.14 * wild); continue; }
      const { scale, step, nib: broad } = FACES[piece.face], m = measure(piece.face, piece.text);
      const loose = piece.face === 'plain' ? 0 : wild;
      walk = walk * 0.72 + n() * 0.016 * loose;
      const tall = scale * (1 + n() * 0.045 * loose), across = tall * (1 + n() * 0.035 * loose);
      const turn = n() * 2.2 * loose * Math.PI / 180, lean = n() * 0.045 * loose, half = m.wide * across * size / 2;
      line.push({ text: piece.text, face: piece.face, x: at + half, y: down - walk * size, size, across, tall, turn: -turn - tilt, lean, nib: nib * broad, m });
      at += m.wide * across * step * size + n() * 0.012 * loose * size;
    }
    const off = row > 0 ? shift * 0.02 * wild * size : 0;
    for (const unit of line) {
      unit.y -= unit.x * tilt;
      unit.x += off;
      const { m } = unit, middle = unit.x - m.wide * unit.across * size / 2;
      box.left = Math.min(box.left, middle + m.left * unit.across * size - unit.nib);
      box.right = Math.max(box.right, middle + m.right * unit.across * size + unit.nib);
      box.top = Math.min(box.top, unit.y - m.top * unit.tall * size - unit.nib);
      box.bottom = Math.max(box.bottom, unit.y + m.bottom * unit.tall * size + unit.nib);
    }
    units.push(...line);
  });
  if (right !== null) move({ units, ...box }, right - box.right, 0, box);
  return { units, ...box };
}
function move(block, x, y, box = block) {
  for (const unit of block.units) { unit.x += x; unit.y += y; }
  box.left += x; box.right += x; box.top += y; box.bottom += y;
  return block;
}

// The title's lines

const SMALL = new Set(['the', 'a', 'an', 'for', 'of', 'to', 'in', 'on', 'and', 'my']);
const LONGEST = 12; // a longer word may be broken

/// → { lines, size }: the lines that let it be written biggest. `before`: it's
/// a name, after this ("for "), which it stays on a line with.
export function breaks(text, width, height, measure, most = RULES.title.most, before = null) {
  const plain = lacks(text), asia = isHan(text), lead = before !== null ? nameLead(text) : asia ? 1 : RULES.title.lead;
  const parts = []; // { text, gap: a space before it, cost: of breaking there }
  const name = before === null ? null : before ? 1 : 0; // (the word it begins with)
  text.split(' ').forEach((word, i) => {
    const all = letters(word), inner = name !== null ? nameParts(word, measure, plain) : isHan(word) ? runs(all) : all.length > LONGEST ? all.map((letter) => [letter]) : [all];
    inner.forEach((part, k) => {
      const one = part.join('');
      parts.push({ text: one, gap: i > 0 && k === 0, cost: k === 0 ? (i > 0 && i === name ? 0 : 1) : !isHan(word) ? (name === null ? 0.6 : 0.9) : CLOSING.test(one) || OPENING.test(inner[k - 1].join('')) ? 0.3 : text.includes(' ') ? 0.8 : 1 });
    });
  });
  const n = parts.length, wides = parts.map((part) => long(part.text, measure, plain)), tall = (rows) => 1.02 + (rows - 1) * lead;
  const ends = [0];
  wides.forEach((one, i) => ends.push(ends[i] + one + (parts[i].gap ? RULES.space : 0)));
  const span = (a, b) => ends[b] - ends[a] - (parts[a].gap ? RULES.space : 0);
  const count = (a, b) => { let sum = 0; for (let i = a; i < b; i++) sum += parts[i].text.length; return sum; };
  let best = { score: 0, cuts: [0, n], size: most };
  const go = (cuts, longest, shortest, cost) => {
    const from = cuts.at(-1), rows = cuts.length, rest = span(from, n);
    const l = Math.max(longest, rest), s = Math.min(shortest, rest), size = Math.min(width / l, height / tall(rows), most);
    let score = size * (1 - 0.1 * (l - s) / l) * (1 - 0.02 * (rows - 1)) * cost;
    if (rows > 1 && !asia && count(from, n) < 2) score *= 0.7;
    if (score > best.score + 1e-9) best = { score, cuts: [...cuts, n], size };
    if (rows === RULES.title.lines) return;
    for (let to = from + 1; to < n; to++) {
      const here = span(from, to);
      let more = cost * parts[to].cost;
      if (SMALL.has(parts[to - 1].text.toLowerCase())) more *= 0.94;
      if (!asia && count(from, to) < 2) more *= 0.7;
      go([...cuts, to], Math.max(longest, here), Math.min(shortest, here), more);
    }
  };
  if (n > 0) go([0], 0, Infinity, 1);
  const lines = [];
  for (let i = 0; i + 1 < best.cuts.length; i++) {
    lines.push(parts.slice(best.cuts[i], best.cuts[i + 1]).map((part, k) => (part.gap && k > 0 ? ' ' : '') + part.text).join(''));
  }
  return { lines, size: best.size };
}

// The note's lines

function fill(text, width, measure, plain) {
  const out = [];
  for (const line of text.split('\n')) {
    let row = '', at = 0;
    line.split(' ').forEach((word, i) => {
      const all = letters(word);
      let inner = isHan(word) ? runs(all) : [all];
      if (inner.some((part) => long(part.join(''), measure, plain) > width)) inner = all.map((letter) => [letter]);
      const glued = [];
      for (const part of inner) {
        const one = part.join('');
        if (glued.length && (CLOSING.test(one) || OPENING.test(glued.at(-1)))) glued[glued.length - 1] += one; else glued.push(one);
      }
      glued.forEach((one, k) => {
        const gap = i > 0 && k === 0 && row ? ' ' : '', wideOne = long(one, measure, plain);
        if (row && at + (gap ? RULES.space : 0) + wideOne > width) { out.push(row); row = ''; at = 0; }
        at += (row && gap ? RULES.space : 0) + wideOne;
        row += (row ? gap : '') + one;
      });
    });
    out.push(row);
  }
  return out;
}
/// Even lines: narrower rather than one stray word at the end.
function wrap(text, width, measure, plain) {
  const first = fill(text, width, measure, plain);
  if (text.includes('\n')) return first;
  for (let narrow = width; narrow > width * 0.7; narrow *= 0.985) {
    const lines = fill(text, narrow, measure, plain);
    if (lines.length > first.length) break;
    const wides = lines.map((line) => long(line, measure, plain));
    if (lines.length === 1 || wides.at(-1) > 0.38 * Math.max(...wides)) return lines;
  }
  return first;
}

// The sleeve

/// `words`: { title, to, from, note }, and `bare` for one that says only its title.
/// → { units: [{ text, face, x, y, size, across, tall, turn, lean, nib, role }], lines: [{ role, text, x, y, size }], box }
export function sleeve(words, measure) {
  const R = RULES, [title, to, from, note] = [words.title, words.to, words.from, words.note].map((text) => tidy(text ?? ''));
  const said = title.toLowerCase(), blocks = [], lines = [];
  const name = words.bare ? '' : to ? 'for ' + to : said.includes('for you') ? '' : 'for you';
  const add = (role, block, rows, size, places) => {
    for (const unit of block.units) unit.role = role;
    rows.forEach((text, i) => lines.push({ role, text, x: block.left, y: places[i], size, block }));
    if (role === 'title') blocks.unshift(block); else blocks.push(block);
    return block;
  };
  // Names and note first: the title has what they leave.
  const N = R.names;
  // A long name's lines.
  const spread = (before, who) => ([...who].length > N.short
    ? breaks(before + who, R.width * 0.96, N.height, measure, N.size * (isHan(who) ? 0.95 : 1), before) : null);
  const toLines = name ? spread('for ', to) : null, fromLines = words.bare ? null : spread(note ? '' : 'from ', from);
  const signed = (before, who, role, y, options = {}) => {
    const name = role === 'to' ? toLines : fromLines;
    if (name) {
      const plain = lacks(who), { lines: rows, size } = name, lead = nameLead(who);
      const block = write(rows, { role, size, nib: N.nib * Math.pow(size / N.size, 0.6), wild: N.wild, lead, measure, ...options, plain, before: plain ? before : '' });
      return { block: move(block, 0, y), rows, size, full: Math.max(...rows.map((row) => long(row, measure, plain))) * size, lead: size * lead };
    }
    const plain = lacks(who), full = long(before, measure) + long(who, measure, plain);
    const size = Math.min(N.size * (isHan(who) ? 0.95 : 1), R.width * 0.96 / Math.max(full, 0.1)), nib = N.nib * Math.pow(size / N.size, 0.6);
    const rest = { role, size, nib, wild: N.wild, measure, ...options };
    let block = write([before && !plain ? before + who : before || who], { ...rest, plain: plain && !before });
    if (before && plain) { // ("for" stays in the pen; a name it lacks is all in one other face)
      const after = move(write([who], { ...rest, role: role + '/name', plain: true }), long(before, measure) * size, 0);
      block = { units: [...block.units, ...after.units], left: block.left, right: after.right, top: Math.min(block.top, after.top), bottom: Math.max(block.bottom, after.bottom) };
    }
    move(block, 0, y);
    return { block, rows: [before + who], size, full: full * size, lead: 0 };
  };
  const pack = (shrink) => {
    blocks.length = 0; lines.length = 0;
    let y = 0;
    const flush = (block) => move(block, R.left - block.left, 0);
    if (name) {
      const { block, rows, size, lead } = signed('for ', to || 'you', 'to', 0);
      add('to', flush(block), rows, size, rows.map((_, i) => i * lead));
      y = (rows.length - 1) * lead;
    }
    if (note) {
      const asia = isHan(note), size = R.note.size * (asia ? 1.16 : /[가-힣]/.test(note) ? 1.12 : 1) * shrink, lead = R.note.lead * (asia ? 1.1 : 1);
      const all = letters(note).filter((letter) => letter.trim()), plain = all.filter((letter) => !face(letter)).length > all.length / 3;
      const rows = wrap(note, R.width * 0.975 / size, measure, plain), wides = rows.map((row) => long(row, measure, plain) * size);
      y += (name ? N.size * 0.2 : 0) + size * 0.98;
      const first = y, block = write(rows, { role: 'note', size, nib: R.note.nib * shrink, wild: R.note.wild, lead, measure, plain });
      add('note', flush(move(block, 0, y)), rows, size, rows.map((_, i) => first + i * size * lead));
      y += (rows.length - 1) * size * lead;
      if (from && !words.bare) {
        const probe = signed('', from, 'from', 0), last = wides.at(-1), above = wides.at(-2) ?? 0;
        const beside = probe.rows.length === 1 && last + probe.full + size * 1.1 < R.width && above + probe.full * 0.9 < R.width;
        y += beside ? probe.size * 0.16 : probe.size * 0.84 + size * 0.26;
        if (fromLines) y += last * 0.04 + probe.size * (nameLead(from) - 1) * 1.5; // (a long one goes uphill under all of the note's last line)
        const right = R.left + Math.min(R.width, Math.max(Math.max(...wides, probe.full) + size * 0.4, beside ? last + probe.full + size * 1.1 : 0));
        const { block, rows: own, size: big, lead: step } = signed('', from, 'from', y, { slope: 0.04, right });
        add('from', block, own, big, own.map((_, i) => y + i * step));
      }
    } else if (from && !words.bare && !said.includes('from ' + from.toLowerCase())) {
      y += name ? N.size * 0.98 : 0;
      const { block, rows, size, lead } = signed('from ', from, 'from', y);
      add('from', flush(block), rows, size, rows.map((_, i) => y + i * lead));
    }
    return blocks.length ? { top: Math.min(...blocks.map((b) => b.top)), bottom: Math.max(...blocks.map((b) => b.bottom)) } : null;
  };
  let under = pack(1);
  for (let shrink = 0.95; under && under.bottom - under.top > R.note.most && shrink > 0.5; shrink *= 0.95) under = pack(shrink);
  const tall = under ? under.bottom - under.top : 0, gap = under && title ? R.gap : 0, words_ = [...blocks];
  const T = R.title, asia = isHan(title);
  let head = null;
  if (title) {
    const isLong = [...title].length > T.long;
    const { lines: rows, size } = breaks(title, T.width, Math.min(T.height * (words.bare ? 1.6 : 1), 1 - 1.7 * R.left - tall - gap), measure, T.most * (asia ? 0.92 : 1), isLong ? '' : null);
    const lead = isLong ? nameLead(title) : asia ? 1 : T.lead;
    head = write(rows, { role: 'title', size, nib: Math.min(T.nib, size * T.thick), wild: T.wild, slope: T.slope, lead, measure, plain: lacks(title) });
    move(head, R.left - head.left, 0);
    add('title', head, rows, size, rows.map((_, i) => i * size * lead));
  }
  const all = (head ? head.bottom - head.top : 0) + tall + gap, top = (1 - all) / 2;
  if (head) { const by = top - head.top; move(head, 0, by); for (const line of lines) if (line.block === head) line.y += by; }
  if (under) {
    const by = top + (head ? head.bottom - head.top + gap : 0) - under.top;
    for (const block of words_) move(block, 0, by);
    for (const line of lines) if (line.block !== head) line.y += by;
  }
  const box = blocks.length ? { left: Math.min(...blocks.map((b) => b.left)), right: Math.max(...blocks.map((b) => b.right)), top, bottom: top + all } : null;
  return {
    units: blocks.flatMap((block) => block.units).map(({ m, ...unit }) => ({ ...unit, half: m.wide / 2 })),
    lines: [...lines.filter((line) => line.role === 'title'), ...lines.filter((line) => line.role !== 'title')].map(({ block, ...line }) => line), box,
  };
}

/// The card's shade, the same for a record wherever it's seen: its first song says which.
export const SHADES = [[0.98, 0.955, 0.925], [0.95, 0.917, 0.889], [0.975, 0.955, 0.93], [0.91, 0.865, 0.81], [0.96, 0.95, 0.955], [0.925, 0.89, 0.86]];
export const shade = (song) => SHADES[seed(song ?? '') % SHADES.length];
