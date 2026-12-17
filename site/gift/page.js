// Puts the record from the link on the page. Its words only ever go in as
// text, and its video IDs (checked by link.js) only into addresses.
import { read } from './link.js';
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
  const title = `${gift.to ? gift.to + ', ' : ''}${from} pressed you a record`;
  document.title = title;
  $('title').textContent = title;
  $('note').textContent = gift.note;
  $('note').hidden = !gift.note;
  $('label').textContent = gift.label;
  $('label').classList.toggle('long', [...gift.label].length > 22);
  $('for').textContent = gift.to && 'for ' + gift.to;
  $('stamp').textContent = `Pressed for ${gift.to || 'you'} · 1 of 1`;
  $('stamp').classList.toggle('long', [...gift.to].length > 9);
  $('listen').href = song(gift.songs[0].id);
  $('about').textContent = offer.about;
  $('open').href = 'vinyl33://gift#' + payload; // (read: nothing but letters, digits, - _ and .)
  $('songs').replaceChildren(...gift.songs.map(row));
  $('lost').hidden = true;
  $('gift').hidden = false;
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
}

$('open').hidden = !offer.open;
$('open').addEventListener('click', () => { $('about').textContent = offer.pressed; });
$('get').textContent = offer.get.text;
$('get').href = offer.get.href;
$('get').classList.toggle('dark', !offer.open); // (one main button, whichever it is)

addEventListener('hashchange', show);
show();
