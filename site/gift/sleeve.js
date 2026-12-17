// Draws big words (title.js lays them out) as lines of real text, each put in
// its place in shares of the box's width, so a window of any size needs no
// more than CSS. And sees to the fonts they're in.
import { lay, WIDTHS } from './title.js';

const FACES = '"V33 Archivo", "V33 Noto", system-ui, sans-serif';
const CHINESE = /[⺀-ヿ㐀-鿿豈-﫿＀-￯]|[\u{20000}-\u{3ffff}]/u;

/// The fonts `text` needs. The Chinese one is big: it's only asked for when
/// there's Chinese, and then only the parts of it that are used.
let chinese;
export async function fonts(text) {
  if (CHINESE.test(text)) {
    chinese ??= new Promise((done) => {
      const link = document.createElement('link');
      link.rel = 'stylesheet';
      link.href = 'fonts/chinese.css';
      link.onload = link.onerror = done;
      document.head.append(link);
    });
    await chinese;
  }
  // (Big words are in capitals.)
  const all = ['V33 Archivo', ...(chinese ? ['V33 Noto'] : [])].map((name) => document.fonts.load(`900 100px "${name}"`, text.toUpperCase()));
  await Promise.allSettled(all);
}

/// Measures letters in `box`, where they're to be drawn.
function measuring(box) {
  const probe = document.createElement('span'), foot = document.createElement('i');
  const ink = document.createElement('canvas').getContext('2d');
  probe.className = 'line';
  probe.style.fontSize = '200px';
  box.append(probe);
  ink.font = `900 200px ${FACES}`;
  // Where a line's baseline is, from its top: a thing of no size stands on it.
  foot.className = 'foot';
  probe.append('H', foot);
  const base = (foot.getBoundingClientRect().bottom - probe.getBoundingClientRect().top) / 200;
  return {
    base, done: () => probe.remove(),
    measure(text) {
      probe.textContent = text;
      const widths = WIDTHS.map((width) => {
        probe.style.fontStretch = width + '%';
        return probe.getBoundingClientRect().width / 200;
      });
      const m = ink.measureText(text);
      return {
        widths, left: -m.actualBoundingBoxLeft / 200, right: (m.width - m.actualBoundingBoxRight) / 200,
        top: m.actualBoundingBoxAscent / 200, bottom: m.actualBoundingBoxDescent / 200,
      };
    },
  };
}

/// Fills `box` with `text`: its width is the CSS length --wide, and it's
/// `height` of that tall. If anything's missing in an old browser, it's
/// simply there in big letters.
export function draw(box, text, height, options) {
  box.replaceChildren();
  box.classList.toggle('plain', false);
  try {
    const { base, measure, done } = measuring(box);
    const lines = lay(text, height, measure, options);
    done();
    const share = (value) => `calc(var(--wide) * ${value.toFixed(5)})`;
    box.append(...lines.map((line) => {
      const span = document.createElement('span');
      span.className = 'line';
      span.textContent = line.text;
      Object.assign(span.style, {
        left: share(line.x), top: share(line.y - base * line.size), fontSize: share(line.size),
        fontStretch: line.width.toFixed(2) + '%', transform: `scaleX(${line.stretch.toFixed(4)})`,
      });
      return span;
    }));
  } catch {
    box.textContent = text;
    box.classList.toggle('plain', true);
  }
}

/// How long one line of `text` is in `element`'s own font, in ems: it's
/// written as big as it fits (--ems, in the CSS).
export function fit(element, text) {
  element.textContent = text;
  element.style.fontSize = '100px';
  const wide = element.getBoundingClientRect().width / 100;
  element.style.fontSize = '';
  element.style.setProperty('--ems', (wide + 0.02).toFixed(3));
}
