// Puts the record from the link on the page. Its words only ever go in as
// text, and its video IDs (checked by link.js) only into addresses.
import { read } from './link.js';
import { RULES, shade } from './handwriting.js';
import { card, draw, pens, texture } from './sleeve.js';
import { hint, song, ways } from './ways.js';

const $ = (id) => document.getElementById(id);
const offer = ways(navigator);

async function show() {
  const payload = location.hash.slice(1);
  let gift;
  try {
    if (!payload) return lost('Someone pressed you a record', 'But this link has no record in it. Open the whole link they sent you, or ask for it again.');
    gift = await read(payload);
  } catch (problem) {
    if (typeof DecompressionStream === 'undefined') {
      return lost('This browser is a little old', 'It can’t open the record. Try the link in a newer one.');
    }
    if (problem.why === 'newer') {
      return lost('Pressed by a newer Vinyl 33⅓', 'Load this page again in a little while, and the record should be here.');
    }
    return lost('Lost in the post', 'A record was meant for you, but its link got damaged on the way. Ask for it to be sent again.');
  }
  if (payload !== location.hash.slice(1)) return; // (another was opened meanwhile)

  const from = gift.from || (gift.to ? 'someone' : 'Someone');
  const pressed = `${from} pressed you a record`, count = gift.songs.length === 1 ? '1 song' : `${gift.songs.length} songs`;
  // (As the app names one that has no name.)
  const label = gift.label || (gift.from ? `A record from ${gift.from}` : 'A record for you');
  document.title = (gift.to ? gift.to + ', ' : '') + pressed;
  $('title').textContent = pressed;
  $('title').classList.toggle('korean', /[가-힣]/.test(pressed));
  $('note').textContent = gift.note;
  $('note').hidden = !gift.note;
  $('label').textContent = label;
  $('label-to').textContent = gift.to && `for ${gift.to}`;
  $('label-count').textContent = count;
  $('about').textContent = offer.about;
  $('open').href = 'vinyl33://gift#' + payload; // (read: nothing but letters, digits, - _ and .)
  $('hint').textContent = hint(navigator, gift.songs.length);
  $('songs').replaceChildren(...gift.songs.map(row));
  $('lost').hidden = true;
  $('gift').hidden = false;
  $('label-to').classList.toggle('long', [...gift.to].length > RULES.names.short);
  fit($('label'), 14, 0.31);
  fit($('label-to'), 8.5, 0.145);
  write($('sleeve'), { title: label, to: gift.to, from: gift.from, note: gift.note }, shade(gift.songs[0].id));
}

/// Writes on a sleeve once the pens are in. When they're slow to come it's
/// written without them meanwhile, and again when they're there. In a window
/// made bigger it's written again, as sharp.
let turn = 0, again = () => {};
async function write(sleeve, words, tint) {
  const mine = ++turn, said = [words.title, words.to, words.from, words.note].join('');
  let wide = 0;
  const put = (textures) => { if (mine === turn) { wide = sleeve.clientWidth; draw(sleeve, words, textures); } };
  card(sleeve, tint);
  sleeve.replaceChildren();
  again = () => {};
  const slow = setTimeout(put, 2500);
  const [, textures] = await Promise.all([pens(said).catch(() => {}), texture().catch(() => {})]);
  clearTimeout(slow);
  put(textures);
  if (mine === turn) again = () => { if (sleeve.clientWidth > wide * 1.08) put(textures); };
}

/// As big as there's room for on the label, as the app has it.
async function fit(words, most, share) {
  await document.fonts?.load('900 20px "V33 Archivo"', words.textContent).catch(() => {});
  const room = words.parentNode?.clientWidth * share;
  let size = most;
  words.style.overflowWrap = '';
  const put = () => { words.style.fontSize = size.toFixed(1) + 'cqw'; };
  for (put(); size > most * 0.35 && (words.offsetHeight > room || words.scrollWidth > words.clientWidth); put()) size -= most / 35;
  if (size <= most * 0.35) words.style.overflowWrap = 'anywhere'; // (one endless word)
}

function row({ id, title, artist }) {
  const item = document.createElement('li'), link = document.createElement('a');
  const cover = document.createElement('span'), words = document.createElement('span');
  const name = document.createElement('b'), by = document.createElement('span');
  link.href = song(id);
  link.target = '_blank';
  link.rel = 'noopener noreferrer';
  cover.className = 'cover';
  const picture = new Image();
  picture.alt = '';
  picture.loading = 'lazy';
  picture.referrerPolicy = 'no-referrer';
  // (For a video that's gone YouTube sends a small grey picture.)
  picture.addEventListener('load', () => { if (picture.naturalWidth <= 120) picture.remove(); });
  picture.addEventListener('error', () => picture.remove());
  picture.src = `https://i.ytimg.com/vi/${encodeURIComponent(id)}/mqdefault.jpg`;
  cover.append(picture);
  words.className = 'song';
  name.textContent = title;
  name.dir = by.dir = 'auto';
  by.textContent = artist;
  words.append(name, by);
  link.append(cover, words);
  item.append(link);
  return item;
}

function lost(title, words) {
  document.title = title;
  $('lost-words').textContent = words;
  $('gift').hidden = true;
  $('lost').hidden = false;
  write($('lost-title'), { title, bare: true }, shade());
}

$('open').hidden = !offer.open;
$('open').addEventListener('click', () => { $('about').textContent = offer.pressed; });
$('get').textContent = offer.get.text;
$('get').href = offer.get.href;
$('get').classList.toggle('main', !offer.open); // (one main button, whichever it is)

addEventListener('hashchange', show);
let resized;
addEventListener('resize', () => { clearTimeout(resized); resized = setTimeout(() => again(), 200); });
show();
