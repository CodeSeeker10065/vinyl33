// Puts the record from the link on the page. Its words only ever go in as
// text, and its video IDs (checked by link.js) only into addresses.
import { read } from './link.js';
import { draw, fit, fonts } from './sleeve.js';
import { song, ways } from './ways.js';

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
  $('name').textContent = gift.to;
  $('title').textContent = pressed;
  $('title').classList.toggle('alone', !gift.to);
  $('note').textContent = gift.note;
  $('note').hidden = !gift.note;
  $('names').textContent = gift.from && gift.to ? `${gift.from} for ${gift.to}` : gift.from ? `From ${gift.from}` : `For ${gift.to || 'you'}`;
  $('names').classList.toggle('long', $('names').textContent.length > 24);
  $('count').textContent = count;
  $('sleeve').ariaLabel = `${label}, ${count}`;
  $('listen').href = song(gift.songs[0].id);
  $('about').textContent = offer.about;
  $('open').href = 'vinyl33://gift#' + payload; // (read: nothing but letters, digits, - _ and .)
  $('songs').replaceChildren(...gift.songs.map(row));
  $('big').replaceChildren();
  $('lost').hidden = true;
  $('gift').hidden = false;
  write(label + gift.to, () => {
    draw($('big'), label, 0.915);
    if (gift.to) fit($('name'), gift.to);
  });
}

/// Draws once the fonts are in. When they're slow to come it's drawn without
/// them meanwhile, and again when they're there.
let turn = 0;
async function write(text, put) {
  const mine = ++turn, slow = setTimeout(() => { if (mine === turn) put(); }, 1500);
  await fonts(text).catch(() => {});
  clearTimeout(slow);
  if (mine === turn) put();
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
  $('lost-title').textContent = title;
  $('lost-words').textContent = words;
  $('gift').hidden = true;
  $('lost').hidden = false;
  write(title, () => {
    draw($('lost-big'), title, 0.56, { crop: 0 });
    $('lost-title').classList.toggle('said', true);
  });
}

$('open').hidden = !offer.open;
$('open').addEventListener('click', () => { $('about').textContent = offer.pressed; });
$('get').textContent = offer.get.text;
$('get').href = offer.get.href;
$('get').classList.toggle('dark', !offer.open); // (one main button, whichever it is)

addEventListener('hashchange', show);
show();
