// The words are the picture: a title broken into lines, each stretched to
// run from edge to edge, that together fill the sleeve. The same rules as the
// app's Sources/Vinyl33/Gift/BigWords.swift, where they're explained. Change
// both, and what both are tested with
// (Tests/Vinyl33Tests/Fixtures/big_words.json).
//
// Only arithmetic here: how wide letters are comes from `measure`, so it can
// be tested without a browser. sleeve.js measures them, and draws the lines.

/// Archivo's capitals, and the widths it comes in (its "wdth"), in ems and %.
export const CAP = 0.686, WIDTHS = [62, 100, 125];
const LATIN = [0.72, 1.3], STIFF = [0.8, 1.22]; // how far past that a line is squeezed and stretched
const GAP = 0.018;
const LONG = 10; // letters, before a word may be broken
const SMALL = new Set('A AN AND AS AT BY FOR FROM I IN IS IT MY OF ON OR SO THE THIS TO WE WITH YOU YOUR'.split(' '));

const IDEOGRAPH = /[⺀-⿟々-〇〡-〩぀-ヿ㐀-䶿一-鿿豈-﫿ｦ-ﾝ]|[\u{20000}-\u{3FFFF}]/u;
const SUPPLE = /^[ -ԯḀ-῿ -⯿]+$/; // Latin and its like, figures and marks
const NO_START = '，。、！？：；）」』】》〉〕…ー·々〻ぁぃぅぇぉっゃゅょゎァィゥェォッャュョヮ％!?,.:;)]}\'"’”%';
const NO_END = '（「『【《〈〔([{‘“';
const VOWEL = /[AEIOUYÀ-ÆÈ-ÏÒ-ÖØ-Ý]/;

const isLetter = (text) => /^\p{L}/u.test(text) && SUPPLE.test(text);
const letters = (text) => typeof Intl !== 'undefined' && Intl.Segmenter
  ? Array.from(new Intl.Segmenter('en').segment(text), (part) => part.segment) : [...text];

/// What a line may be broken between: words; each character of Chinese and
/// Japanese; and the parts of a very long word (`joint`: "word" or "hyphen").
export function pieces(text, breaks = true) {
  const out = [];
  for (const word of text.toUpperCase().split(/\s+/).filter(Boolean)) {
    let run = [];
    const first = out.length;
    const put = (text, joint) => out.push({ text, joint: out.length === first ? 'space' : joint });
    const part = (all) => {
      if (all.length <= LONG) return put(all.join(''), 'none');
      const count = Math.ceil(all.length / 7);
      let from = 0, joint = 'none';
      for (let part = 1; part <= count; part++) {
        let to = Math.round(part * all.length / count);
        if (part < count) {
          // Where it can be said: before a consonant with a vowel after it.
          to = [to, to - 1, to + 1].find((i) => isLetter(all[i]) && !VOWEL.test(all[i]) && VOWEL.test(all[i + 1] ?? '')) ?? to;
        }
        put(all.slice(from, to).join(''), joint);
        joint = isLetter(all[to - 1]) && isLetter(all[to] ?? '') ? 'hyphen' : 'none';
        from = to;
      }
    };
    const flush = () => {
      const all = run;
      run = [];
      if (!all.length) return;
      if (!breaks) return put(all.join(''), 'none');
      let from = 0; // (after a hyphen or a stroke of its own, in between words)
      for (let i = 3; i <= all.length - 3; i++) {
        if (i - from < 3 || !'-–—/'.includes(all[i - 1])) continue;
        part(all.slice(from, i));
        from = i;
      }
      part(all.slice(from));
    };
    for (const letter of letters(word)) {
      if (!IDEOGRAPH.test(letter)) {
        const last = out.at(-1);
        // A mark stays with the character before it.
        if (!run.length && out.length > first && NO_START.includes(letter) && IDEOGRAPH.test(last.text)) last.text += letter;
        else run.push(letter);
        continue;
      }
      if (run.length && NO_END.includes(run.at(-1))) { // …and an opening one with the one after
        const opening = run.pop();
        flush();
        put(opening + letter, 'none');
        continue;
      }
      flush();
      if (out.length > first && NO_START.includes(letter)) out.at(-1).text += letter;
      else put(letter, 'none');
    }
    flush();
  }
  return out;
}

/// The lines to draw for `text` in a box 1 wide and `height` tall:
///   [{ text, x, y, size, width, stretch }]
/// `x` and `y` are where the line's baseline begins, `size` the size of the
/// font, `width` its "wdth" and `stretch` what's still to be scaled across.
///
/// measure(text) → { widths: [at 62, 100, 125 %], left, right, top, bottom }:
/// the line's length and its empty edges, and how far its ink goes over and
/// under the baseline, all in ems.
export function lay(text, height, measure, { most = 6, crop = 0.05, breaks = true } = {}) {
  const all = pieces(text, breaks), count = all.length;
  if (!count) return [];
  const sizes = all.map((piece) => {
    const m = measure(piece.text), supple = SUPPLE.test(piece.text), square = IDEOGRAPH.test(piece.text);
    return {
      ...m, supple, small: SMALL.has(piece.text) || !/[\p{L}\p{N}\p{So}]/u.test(piece.text), length: letters(piece.text).length, square,
      // Capitals are all as tall as each other; accents and tails count when they're real.
      top: square ? 0.85 : supple && m.top < CAP + 0.04 ? CAP : Math.max(m.top, CAP),
      bottom: square ? 0.09 : supple && m.bottom < 0.05 ? 0 : Math.max(m.bottom, 0),
    };
  });
  const space = measure(' ').widths, hyphen = measure('-').widths;

  const spaced = all.some((piece, i) => i > 0 && piece.joint === 'space');
  const lines = new Map();
  const line = (from, to) => { // (pieces from..<to, once each)
    const key = from * 100 + to;
    if (lines.has(key)) return lines.get(key);
    const inside = sizes.slice(from, to), cut = to < count && all[to].joint === 'hyphen';
    const widths = WIDTHS.map((_, k) => {
      // (Its edges get narrower as the letters do.)
      const edge = (size, side) => side * size.widths[k] / Math.max(size.widths[1], 0.01);
      let wide = -edge(inside[0], inside[0].left) - (cut ? 0 : edge(inside.at(-1), inside.at(-1).right));
      inside.forEach((size, i) => { wide += size.widths[k] + (i && all[from + i].joint === 'space' ? space[k] : 0); });
      return Math.max(wide + (cut ? hyphen[k] : 0), 0.05);
    });
    const [squeezed, stretched] = inside.every((size) => size.supple) ? LATIN : STIFF;
    const one = {
      from, to, cut, widths, first: inside[0],
      torn: to < count && spaced && !cut && all[to].joint !== 'space', // in the middle of a word
      over: inside.every((size) => size.supple) ? 0.13 : 0.1,
      tall: Math.max(...inside.map((size) => size.top)) + Math.max(...inside.map((size) => size.bottom)),
      top: Math.max(...inside.map((size) => size.top)),
      natural: 1 / widths[1],
      // How much taller, and how much flatter, than it naturally is at full width.
      tallest: widths[1] / (Math.min(widths[0], widths[1]) * squeezed), flattest: widths[1] / (Math.max(widths[2], widths[1]) * stretched),
      small: inside.every((size) => size.small),
      hanging: to < count && inside.at(-1).small, // ("for the" goes with what comes after)
      // Alone on a line among others it's lost, or shouts.
      alone: inside.length === 1 && inside[0].square, short: inside.reduce((sum, size) => sum + size.length, 0) < 3 && !inside[0].square,
    };
    lines.set(key, one);
    return one;
  };

  /// All of them taller (or flatter) by as much, as far as each can go, to fill `goal`.
  const fill = (some, goal) => {
    const tall = (by) => some.reduce((sum, one) => sum + one.natural * one.tall * Math.min(Math.max(by, one.flattest), one.tallest), 0);
    let low = 0.1, high = 10;
    for (let i = 0; i < 24; i++) {
      const middle = Math.sqrt(low * high);
      if (tall(middle) < goal) low = middle; else high = middle;
    }
    return { by: Math.sqrt(low * high), tall: tall(high) };
  };
  const room = (some, crop) => height + crop - GAP * (some.length - 1);

  let best = null, least = Infinity;
  const judge = (some) => {
    const goal = room(some, height * crop), { tall } = fill(some, goal);
    const natural = some.reduce((sum, one) => sum + one.natural * one.tall, 0);
    const talls = some.map((one) => one.natural * one.tall);
    let cost = Math.abs(Math.log(goal / natural)) + 0.02 * some.length;
    cost += 2 * Math.max(goal - tall, 0) / height + 5 * Math.max(tall - goal, 0) / height;
    if (some.length > 1) {
      for (const one of some) cost += (one.small ? 0.7 : one.hanging ? 0.35 : 0) + (one.alone ? 1.3 : 0) + (one.short ? 0.8 : 0) + (one.cut ? 0.3 : 0) + (one.torn ? 0.15 : 0);
      if (Math.max(...talls) > 5 * Math.min(...talls)) cost += 0.5;
    }
    if (cost < least - 1e-9) { least = cost; best = some; }
  };
  const whole = line(0, count).widths[1], many = count > 12;
  const go = (from, some, left) => {
    if (left === 1) return judge([...some, line(from, count)]);
    for (let to = from + 1; to <= count - left + 1; to++) {
      if (many) { // (too many ways to try them all: only lines about as long as each other)
        const share = line(from, to).widths[1] * (some.length + left) / whole;
        if (share > 1.5) break;
        if (share < 0.6) continue;
      }
      go(to, [...some, line(from, to)], left - 1);
    }
  };
  for (let n = 1; n <= Math.min(most, count); n++) go(0, [], n);
  if (!best) judge([line(0, count)]);

  // The last line goes a little over the edge, never by much of its own height.
  let over = height * crop, filled;
  for (let i = 0; i < 3; i++) {
    filled = fill(best, room(best, over));
    const last = best.at(-1), by = Math.min(Math.max(filled.by, last.flattest), last.tallest);
    over = Math.min(height * crop, last.over * last.natural * last.tall * by);
  }
  const goal = room(best, over), shrink = Math.min(goal / filled.tall, 1);
  let y = height + over - filled.tall * shrink - GAP * (best.length - 1); // (what can't be filled stays empty above)
  return best.map((one) => {
    const size = one.natural * Math.min(Math.max(filled.by, one.flattest), one.tallest) * shrink;
    const past = Math.min(0.005, 0.0125 * size), target = (1 + 2 * past) * shrink / size;
    const [narrow, normal, wide] = one.widths;
    let width = 100;
    if (target < normal && narrow < normal) width = 62 + 38 * Math.max((target - narrow) / (normal - narrow), 0);
    if (target > normal && wide > normal) width = 100 + 25 * Math.min((target - normal) / (wide - normal), 1);
    const now = width < 100 ? narrow + (normal - narrow) * (width - 62) / 38 : normal + (wide - normal) * (width - 100) / 25;
    const stretch = target / now;
    const text = all.slice(one.from, one.to).map((piece, i) => (i && piece.joint === 'space' ? ' ' : '') + piece.text).join('') + (one.cut ? '-' : '');
    const left = one.first.left * now / normal;
    const placed = { text, x: -past - left * size * stretch, y: y + one.top * size, size, width, stretch };
    y += one.tall * size + GAP;
    return placed;
  });
}
