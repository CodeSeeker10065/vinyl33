// A pressed record, read from its link. The same format as the app's
// Sources/Vinyl33/Gift/GiftLink.swift, where it's described:
//
//     1.<words>.<video IDs>
//
// Change both, and the vectors both are tested with
// (Tests/Vinyl33Tests/Fixtures/gift_links.json).
//
// Nothing in a link is trusted: not its size, its characters, its video IDs
// nor its text. What comes out is plain text, for textContent only.

export const FORMAT = 1;
export const MOST_IN = 4000, MOST_OUT = 20000;
export const MOST_SONGS = 30;
const ROOM = { label: 30, name: 16, note: 140, title: 80, artist: 60, noteLines: 6 };

/// Why one can't be read: "broken", or "newer" (pressed by a newer Vinyl 33⅓).
export class Unreadable extends Error {
  constructor(why) { super(why); this.why = why; }
}

/// payload: what's after the #. → { label, to, from, note, songs: [{ id, title, artist }] }
export async function read(payload) {
  if (typeof payload !== 'string' || payload.length > MOST_IN) throw new Unreadable('broken');
  const parts = payload.split('.');
  if (parts[0] !== String(FORMAT)) {
    throw new Unreadable(parts.length > 1 && /^[0-9]{1,3}$/.test(parts[0]) && Number(parts[0]) > FORMAT ? 'newer' : 'broken');
  }
  const [, words, ids] = parts;
  if (parts.length !== 3 || !/^[A-Za-z0-9_-]+$/.test(words) || !/^[A-Za-z0-9_-]*$/.test(ids)) throw new Unreadable('broken');
  let text;
  try {
    text = new TextDecoder('utf-8', { fatal: true, ignoreBOM: true }).decode(await inflate(unbase64url(words), MOST_OUT));
  } catch { throw new Unreadable('broken'); }
  const lines = text.split('\n');
  if (lines.length < 5 || ids.length !== (lines.length - 4) * 11) throw new Unreadable('broken');
  const songs = lines.slice(4).map((line, index) => {
    const tab = line.indexOf('\t');
    return {
      id: ids.slice(index * 11, index * 11 + 11),
      title: tidy(tab < 0 ? line : line.slice(0, tab), ROOM.title),
      artist: tidy(tab < 0 ? '' : line.slice(tab + 1), ROOM.artist),
    };
  }).filter((song) => song.title).slice(0, MOST_SONGS);
  if (!songs.length) throw new Unreadable('broken');
  return {
    label: tidy(lines[0], ROOM.label), to: tidy(lines[1], ROOM.name), from: tidy(lines[2], ROOM.name),
    note: tidyNote(lines[3].replaceAll('\r', '\n')), songs,
  };
}

function unbase64url(text) {
  const raw = atob(text.replaceAll('-', '+').replaceAll('_', '/'));
  return Uint8Array.from(raw, (letter) => letter.charCodeAt(0));
}

/// Raw DEFLATE. It stops at `most` bytes, however much more there would be.
async function inflate(bytes, most) {
  const reader = new Blob([bytes]).stream().pipeThrough(new DecompressionStream('deflate-raw')).getReader();
  const out = new Uint8Array(most);
  let size = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) return out.subarray(0, size);
    if (size + value.length > most) {
      reader.cancel().catch(() => {});
      throw new Unreadable('broken');
    }
    out.set(value, size);
    size += value.length;
  }
}

// Text from outside: one line of plain text, with no control characters and
// nothing that turns the writing direction round.
function plain(text) {
  return text.replace(/[﻿‪-‮⁦-⁩]/g, '').replace(/\p{Cc}/gu, ' ').split(/\s+/u).filter(Boolean).join(' ');
}

function tidy(text, room) { return cut(plain(text), room); }

/// The same, but a note keeps its line breaks.
function tidyNote(text) {
  const kept = [];
  for (const line of text.split('\n').map(plain)) {
    if (!line && !kept.at(-1)) continue; // one blank line at most
    if (kept.length < ROOM.noteLines) kept.push(line); else kept[kept.length - 1] += ' ' + line;
  }
  return cut(kept.join('\n'), ROOM.note);
}

/// Counted in code points, as the app does, and never through the middle of
/// a character.
function cut(text, room) {
  if ([...text].length <= room) return text;
  let out = '', used = 0;
  const characters = typeof Intl.Segmenter === 'function'
    ? Array.from(new Intl.Segmenter('en').segment(text), (part) => part.segment) : [...text];
  for (const character of characters) {
    used += [...character].length;
    if (used > room) break;
    out += character;
  }
  return out.trim();
}
