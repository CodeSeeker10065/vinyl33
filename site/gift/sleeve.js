// Writes on a friend's record (handwriting.js says where every letter goes):
// ink on the sleeve's card, and over it the same words as real text nobody
// sees, for a screen reader and for selecting. And sees to the pens.
import { face, sleeve, tidy } from './handwriting.js';

const FAMILIES = {
  pen: '"V33 Pen"', han: '"V33 Pen Han", "V33 Pen"', hangul: '"V33 Pen Hangul", "V33 Pen"',
  plain: 'system-ui, sans-serif', picture: 'system-ui, "Apple Color Emoji", "Segoe UI Emoji", "Noto Color Emoji", sans-serif',
};
const font = (face, size) => `${face === 'plain' ? '600 ' : ''}${size}px ${FAMILIES[face]}`;
const INK = '#161314', ROUGH = { title: 0.0005, to: 0.00025, from: 0.00025, note: 0 };

/// The pens `text` needs. The Chinese and the Korean one are big: they're only
/// asked for when they're used, and the Chinese one then only in the parts it's used in.
let more;
export async function pens(text) {
  const used = new Map();
  for (const letter of tidy(text)) { const by = face(letter); if (by in FAMILIES) used.set(by, (used.get(by) ?? '') + letter); }
  if (used.has('han') || used.has('hangul')) {
    more ??= new Promise((done) => {
      const link = document.createElement('link');
      link.rel = 'stylesheet';
      link.href = 'fonts/pens.css';
      link.onload = link.onerror = done;
      document.head.append(link);
    });
    await more;
  }
  const names = { pen: 'V33 Pen', han: 'V33 Pen Han', hangul: 'V33 Pen Hangul' };
  await Promise.allSettled(Object.entries(names).filter(([by]) => used.has(by)).map(([by, name]) => document.fonts.load(`100px "${name}"`, used.get(by))));
}

let feel;
/// What makes it ink, once they're here: what its edge catches on, and where
/// the marker runs dry. → [grain, dry], null for one that never came.
export function texture() {
  feel ??= Promise.all(['grain.png', 'dry.png'].map((file) => new Promise((done) => {
    const picture = new Image();
    picture.onload = () => done(picture);
    picture.onerror = () => done(null);
    picture.src = file;
  })));
  return feel;
}

/// The card it's written on, in this record's shade.
export function card(box, [red, green, blue]) {
  box.style.backgroundColor = `rgb(${[red, green, blue].map((part) => Math.round(part * 255)).join(' ')})`;
}

function measuring() {
  const context = document.createElement('canvas').getContext('2d'), known = new Map();
  return (by, text) => {
    const key = by + text;
    if (!known.has(key)) {
      context.font = font(by, 400);
      const m = context.measureText(text);
      known.set(key, { wide: m.width / 400, left: -m.actualBoundingBoxLeft / 400, right: m.actualBoundingBoxRight / 400, top: m.actualBoundingBoxAscent / 400, bottom: m.actualBoundingBoxDescent / 400 });
    }
    return known.get(key);
  };
}

/// Puts the units on a canvas `side` pixels big, with a nib `more` broad.
function ink(context, units, side, more = 0) {
  context.fillStyle = context.strokeStyle = INK;
  context.lineJoin = context.lineCap = 'round';
  for (const one of units) {
    const size = one.size * side;
    context.setTransform(1, 0, 0, 1, one.x * side, one.y * side);
    context.rotate(one.turn);
    context.transform(one.across, 0, -one.lean * one.tall, one.tall, 0, 0);
    context.font = font(one.face, size);
    const left = -one.half * size;
    context.fillText(one.text, left, 0);
    const nib = one.nib + more * ROUGH[one.role];
    if (one.nib > 0 && nib > 0) {
      context.lineWidth = 2 * nib * side;
      context.strokeText(one.text, left, 0);
    }
  }
  context.setTransform(1, 0, 0, 1, 0, 0);
}

/// Writes `words` on `box`, the sleeve: { title, to, from, note, bare }.
/// If anything's missing in an old browser, the
/// words are simply there, plain and in sight.
export function draw(box, words, textures, pixels = Math.min(2400, Math.ceil(box.clientWidth * (globalThis.devicePixelRatio || 1)))) {
  const said = document.createElement('div');
  said.className = 'said';
  try {
    const { units, lines } = sleeve(words, measuring());
    const page = document.createElement('canvas'), context = page.getContext('2d');
    page.width = page.height = pixels;
    page.ariaHidden = 'true';
    const laid = (picture, size, how, strength = 1) => {
      context.globalCompositeOperation = how;
      context.globalAlpha = strength;
      context.fillStyle = context.createPattern(picture, 'repeat');
      context.scale(size * pixels / picture.naturalWidth, size * pixels / picture.naturalWidth);
      context.fillRect(0, 0, picture.naturalWidth / size, picture.naturalWidth / size);
      context.setTransform(1, 0, 0, 1, 0, 0);
      context.globalCompositeOperation = 'source-over';
      context.globalAlpha = 1;
    };
    const [grain, dry] = textures ?? [];
    if (grain) { // only here and there as broad as this…
      ink(context, units.filter((one) => ROUGH[one.role] > 0), pixels, 1);
      laid(grain, 0.25, 'destination-in');
    }
    ink(context, units, pixels, grain ? -1 : 0); // …everywhere as this
    if (grain) laid(grain, 0.35, 'destination-out', 0.035);
    const head = lines.filter((line) => line.role === 'title').at(-1), names = lines.find((line) => line.role !== 'title');
    if (dry && head) {
      context.save();
      context.beginPath();
      context.rect(0, 0, pixels, (names ? names.y - names.size : 1) * pixels);
      context.clip();
      laid(dry, 1, 'destination-out');
      context.restore();
    }
    said.append(...lines.map((line) => {
      const row = document.createElement('span');
      row.className = 'written';
      row.textContent = line.text + '\n';
      const share = (value) => (value * 100).toFixed(3) + 'cqw';
      Object.assign(row.style, { left: share(line.x), top: share(line.y - line.size), fontSize: share(line.size) });
      return row;
    }));
    box.replaceChildren(page, said);
    box.classList.toggle('plain', false);
  } catch {
    said.textContent = [words.title, words.to && `for ${words.to}`, words.note, words.from].filter(Boolean).join('\n');
    box.replaceChildren(said);
    box.classList.toggle('plain', true);
  }
}
