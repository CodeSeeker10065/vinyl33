import Foundation

/// All YouTube Music page scripting lives here so DOM-selector drift is a
/// one-file fix. Metadata prefers `navigator.mediaSession` (a web standard)
/// over YTM's DOM classes; time comes from the player bar's progress slider
/// because YTM streams gaplessly (the <video> clock spans multiple tracks).
enum YTMusicJS {
    static let state = """
    (() => {
      const v = document.querySelector('#movie_player video') || document.querySelector('video');
      const bar = document.querySelector('ytmusic-player-bar');
      if (!bar) { return JSON.stringify({bridge: 'notReady'}); }
      const md = navigator.mediaSession && navigator.mediaSession.metadata;
      const domTitle = bar.querySelector('.title') ? bar.querySelector('.title').textContent.trim() : '';
      const byline = bar.querySelector('.byline') ? bar.querySelector('.byline').textContent.trim() : '';
      const domArtist = byline.split('\\u2022')[0].trim();
      let art = '';
      if (md && md.artwork && md.artwork.length) { art = md.artwork[md.artwork.length - 1].src; }
      else { const img = bar.querySelector('img.image'); if (img) { art = img.src; } }
      let position = v ? v.currentTime : 0;
      let duration = (v && isFinite(v.duration)) ? v.duration : 0;
      const slider = bar.querySelector('#progress-bar');
      if (slider) {
        const now = parseFloat(slider.getAttribute('aria-valuenow'));
        const max = parseFloat(slider.getAttribute('aria-valuemax'));
        if (isFinite(max) && max > 0) {
          duration = max;
          if (isFinite(now)) { position = now; }
        }
      }
      const title = (md && md.title) || domTitle;
      // YTM's own shuffle and repeat ('' = no such button to drive).
      \(modeFunctions)
      const shuffle = vinylShuffleStatus(bar), repeatMode = vinylRepeatStatus(bar);
      // The video behind this track (so the crate can replay it directly):
      // the player's own data, else the watch page URL. Swift checks it
      // belongs to this title before trusting it.
      let videoId = '';
      let videoTitle = '';
      const mp = document.querySelector('#movie_player');
      if (mp && typeof mp.getVideoData === 'function') {
        try {
          const vd = mp.getVideoData() || {};
          videoId = vd.video_id || '';
          videoTitle = vd.title || '';
        } catch (e) {}
      }
      // A music video's artwork is a video thumbnail. When it has a song
      // version (YTM's Song/Video switch), the queue data holds that song's
      // real album cover — use it instead.
      let albumArt = '';
      if (art.indexOf('ytimg.com') !== -1 && videoId) {
        try {
          const wrappers = document.querySelectorAll('ytmusic-playlist-panel-video-wrapper-renderer');
          for (const w of wrappers) {
            const d = w.data || (w.__data && w.__data.data)
              || (w.polymerController && w.polymerController.data);
            if (!d) { continue; }
            const json = JSON.stringify(d);
            if (json.indexOf('"' + videoId + '"') === -1) { continue; }
            const start = json.indexOf('https://lh3.googleusercontent.com/');
            if (start !== -1) { albumArt = json.substring(start, json.indexOf('"', start)); break; }
          }
        } catch (e) {}
      }
      // The song's thumbs (signed in only: signed out, YTM's buttons just
      // ask you to sign in). '' = no like control to show.
      let likeStatus = '';
      if (window.ytcfg && typeof ytcfg.get === 'function' && ytcfg.get('LOGGED_IN')) {
        \(likeFunctions)
        const lr = vinylLikeRenderer();
        if (lr) { likeStatus = vinylLikeStatus(lr); }
      }
      let urlVideoId = '';
      if (location.pathname === '/watch') {
        urlVideoId = new URLSearchParams(location.search).get('v') || '';
      }
      return JSON.stringify({
        bridge: 'ok',
        title: title,
        videoId: videoId,
        videoTitle: videoTitle,
        albumArt: albumArt,
        urlVideoId: urlVideoId,
        likeStatus: likeStatus,
        artist: (md && md.artist) || domArtist,
        artworkURL: art,
        isPlaying: !!(v && !v.paused && !v.ended),
        position: position,
        duration: duration,
        shuffle: shuffle,
        repeatMode: repeatMode
      });
    })();
    """

    // MARK: Like / dislike (the player bar's own thumbs)

    /// The player bar's like control, its two buttons, and the song's
    /// status: 'LIKE' | 'DISLIKE' | 'INDIFFERENT' ('' when unreadable).
    /// Read from the renderer's reflected attribute, else its data, else
    /// which button is pressed.
    private static let likeFunctions = """
    const vinylLikeRenderer = () =>
      document.querySelector('ytmusic-player-bar ytmusic-like-button-renderer');
    const vinylLikeButtons = r => {
      const pick = sels => { for (const s of sels) { const b = r.querySelector(s); if (b) { return b; } } return null; };
      return {
        like: pick(['#button-shape-like button', '#button-shape-like', 'tp-yt-paper-icon-button.like', '.like']),
        dislike: pick(['#button-shape-dislike button', '#button-shape-dislike', 'tp-yt-paper-icon-button.dislike', '.dislike'])
      };
    };
    const vinylLikeStatus = r => {
      const known = s => (s === 'LIKE' || s === 'DISLIKE' || s === 'INDIFFERENT') ? s : '';
      let s = known(String(r.getAttribute('like-status') || '').toUpperCase());
      if (s) { return s; }
      const d = r.data || (r.__data && r.__data.data) || (r.polymerController && r.polymerController.data);
      s = known(String(r.likeStatus || (d && d.likeStatus) || '').toUpperCase());
      if (s) { return s; }
      const b = vinylLikeButtons(r);
      const pressed = el => !!el && (el.getAttribute('aria-pressed') === 'true'
        || !!(el.querySelector && el.querySelector('[aria-pressed="true"]')));
      if (pressed(b.like)) { return 'LIKE'; }
      if (pressed(b.dislike)) { return 'DISLIKE'; }
      return (b.like || b.dislike) ? 'INDIFFERENT' : '';
    };
    """

    /// Set the playing song's thumbs to `status` (LIKE | DISLIKE |
    /// INDIFFERENT) by clicking YTM's own button, as a listener would: the
    /// wanted thumb to set it, the lit one to clear it. Only when the song
    /// playing is still `videoId` ('' = don't check). '1' done (or already
    /// so), 'moved' the song changed, '0' no button to click.
    static func setLike(_ status: String, videoId: String) -> String {
        """
        (() => {
          \(likeFunctions)
          const want = \(jsString(status)), expect = \(jsString(videoId));
          const mp = document.querySelector('#movie_player');
          if (expect && mp && typeof mp.getVideoData === 'function') {
            try { if (((mp.getVideoData() || {}).video_id || '') !== expect) { return 'moved'; } } catch (e) {}
          }
          const r = vinylLikeRenderer();
          if (!r) { return '0'; }
          const cur = vinylLikeStatus(r);
          if (cur === want) { return '1'; }
          const which = want === 'INDIFFERENT' ? cur : want;
          if (which !== 'LIKE' && which !== 'DISLIKE') { return '1'; }
          const b = vinylLikeButtons(r);
          const target = which === 'LIKE' ? b.like : b.dislike;
          if (!target) { return '0'; }
          target.click();
          return '1';
        })();
        """
    }

    static let playPause = """
    (() => {
      const b = document.querySelector('ytmusic-player-bar #play-pause-button');
      if (b) { b.click(); return '1'; }
      const v = document.querySelector('#movie_player video') || document.querySelector('video');
      if (v) { if (v.paused) { v.play(); } else { v.pause(); } return '1'; }
      return '0';
    })();
    """

    static let resume = """
    (() => {
      const v = document.querySelector('#movie_player video') || document.querySelector('video');
      if (v && v.paused && !v.ended) { v.play().catch(() => {}); }
    })();
    """

    static let next = """
    (() => {
      const b = document.querySelector('ytmusic-player-bar .next-button');
      if (b) { b.click(); return '1'; }
      return '0';
    })();
    """

    static let previous = """
    (() => {
      const b = document.querySelector('ytmusic-player-bar .previous-button');
      if (b) { b.click(); return '1'; }
      return '0';
    })();
    """

    /// YTM streams gaplessly, so a track-relative seek offsets the stream
    /// clock by the slider's track position.
    static func seek(to seconds: Double) -> String {
        """
        (() => {
          const v = document.querySelector('#movie_player video') || document.querySelector('video');
          if (!v) { return '0'; }
          const target = \(String(format: "%.2f", seconds));
          const slider = document.querySelector('ytmusic-player-bar #progress-bar');
          if (slider) {
            const now = parseFloat(slider.getAttribute('aria-valuenow'));
            if (isFinite(now)) { v.currentTime = v.currentTime - now + target; return '1'; }
          }
          v.currentTime = target;
          return '1';
        })();
        """
    }

    /// Swift string → JS string literal (JSON-encoded, so any text is safe).
    private static func jsString(_ text: String) -> String {
        guard let data = try? JSONEncoder().encode(text),
              let literal = String(data: data, encoding: .utf8) else { return "''" }
        return literal
    }

    /// Full page load of a search (stops playback; last resort).
    static func navigateToSearch(query: String) -> String {
        """
        (() => {
          location.assign('https://music.youtube.com/search?q=' + encodeURIComponent(\(jsString(query))));
          return '1';
        })();
        """
    }

    /// In-app navigation through YTM's own router, so the music keeps
    /// playing: the same `yt-navigate` event its links fire.
    private static func navigate(endpoint: String) -> String {
        """
        (() => {
          const from = document.querySelector('ytmusic-player-bar') || document.querySelector('ytmusic-app');
          if (!from) { return '0'; }
          from.dispatchEvent(new CustomEvent('yt-navigate', {
            bubbles: true, composed: true,
            detail: { endpoint: \(endpoint) }
          }));
          return '1';
        })();
        """
    }

    static func softSearch(query: String) -> String {
        navigate(endpoint: "{ searchEndpoint: { query: \(jsString(query)) } }")
    }

    /// Fallback for soft search: type into YTM's own search box and submit.
    static func searchBoxSearch(query: String) -> String {
        """
        (() => {
          const box = document.querySelector('ytmusic-search-box');
          const input = box && box.querySelector('input');
          if (!input) { return '0'; }
          input.focus();
          input.value = \(jsString(query));
          input.dispatchEvent(new Event('input', { bubbles: true }));
          input.dispatchEvent(new KeyboardEvent('keydown', {
            key: 'Enter', code: 'Enter', keyCode: 13, which: 13, bubbles: true
          }));
          return '1';
        })();
        """
    }

    static let isOnSearchPage = """
    (() => location.pathname === '/search' ? '1' : '0')();
    """

    /// `videoId` must already be validated (alphanumerics, - and _).
    static func softPlay(videoId: String) -> String {
        navigate(endpoint: "{ watchEndpoint: { videoId: '\(videoId)' } }")
    }

    /// A song inside a list (an album's), so YTM plays on through the list.
    /// Both IDs must already be validated.
    /// `videoType` says it's the song (ATV) or a music video, as YTM's own
    /// album buttons do: without it YTM can flip its Song/Video switch to
    /// Video and play the albums' music videos instead.
    static func softPlay(videoId: String, playlistId: String, videoType: String) -> String {
        navigate(endpoint: """
            { watchEndpoint: { videoId: '\(videoId)', playlistId: '\(playlistId)', \
            watchEndpointMusicSupportedConfigs: { watchEndpointMusicConfig: { musicVideoType: '\(videoType)' } } } }
            """)
    }

    /// A whole list (a mix, a playlist, an album's list) from its start,
    /// as YTM's own play buttons on Home do. The ID (and `params`, when
    /// given) must already be validated.
    static func softPlayList(playlistId: String, params: String?) -> String {
        let extra = params.map { ", params: '\($0)'" } ?? ""
        return navigate(endpoint: "{ watchPlaylistEndpoint: { playlistId: '\(playlistId)'\(extra) } }")
    }

    static func hardPlayList(playlistId: String) -> String {
        """
        (() => {
          location.assign('https://music.youtube.com/watch?list=\(playlistId)');
          return '1';
        })();
        """
    }

    /// The list the player is playing from ('' when none or unknown).
    static let currentPlaylistId = """
    (() => {
      const mp = document.querySelector('#movie_player');
      if (mp && typeof mp.getPlaylistId === 'function') { return mp.getPlaylistId() || ''; }
      return '';
    })();
    """

    static func hardPlay(videoId: String, playlistId: String) -> String {
        """
        (() => {
          location.assign('https://music.youtube.com/watch?v=\(videoId)&list=\(playlistId)');
          return '1';
        })();
        """
    }

    static func hardPlay(videoId: String) -> String {
        """
        (() => {
          location.assign('https://music.youtube.com/watch?v=\(videoId)');
          return '1';
        })();
        """
    }

    static let currentVideoId = """
    (() => {
      const mp = document.querySelector('#movie_player');
      if (mp && typeof mp.getVideoData === 'function') {
        const vd = mp.getVideoData();
        if (vd && vd.video_id) { return vd.video_id; }
      }
      return '';
    })();
    """

    /// On a search results page: the video ID of the result whose title
    /// matches (from the result's own watch link), else the first song link.
    /// JSON {id, matched}; id is '' while the results haven't rendered.
    static func searchResultVideoId(title: String) -> String {
        """
        (() => {
          const out = (id, matched) => JSON.stringify({ id: id, matched: matched });
          if (location.pathname !== '/search') { return out('', false); }
          const want = \(jsString(title)).trim().toLowerCase();
          const root = document.querySelector('ytmusic-search-page') || document;
          const links = Array.from(root.querySelectorAll('a[href*="watch?v="]'));
          const idOf = a => {
            try { return new URL(a.getAttribute('href'), location.origin).searchParams.get('v') || ''; }
            catch (e) { return ''; }
          };
          let first = '';
          let partial = '';
          for (const a of links) {
            const id = idOf(a);
            if (!id) { continue; }
            if (!first) { first = id; }
            const text = (a.textContent || '').trim().toLowerCase();
            if (!text || !want) { continue; }
            if (text === want) { return out(id, true); }
            if (!partial && (text.includes(want) || want.includes(text))) { partial = id; }
          }
          if (partial) { return out(partial, true); }
          return out(first, false);
        })();
        """
    }

    // MARK: Queue (the "Up next" list, autoplay included)

    /// Shared by the queue reader and the queue player: YTM's queue items in
    /// order, one per song. The queue lives in the player page's side panel,
    /// which stays in the page even while hidden behind the deck. A song with
    /// a Song/Video switch sits in a wrapper holding both versions — only the
    /// one showing counts. Each item gets a stable key (videoId + which
    /// occurrence of it) so the crate can find it again to play it.
    private static let queueItemsFunction = """
    const vinylQueueItems = () => {
      const root = document.querySelector('ytmusic-player-queue') || document.querySelector('#queue');
      if (!root) { return []; }
      const itemSel = 'ytmusic-player-queue-item, ytmusic-playlist-panel-video-renderer';
      const dataOf = el => el ? (el.data || (el.__data && el.__data.data)
        || (el.polymerController && el.polymerController.data) || null) : null;
      const hiddenWithin = (el, stop) => {
        for (let n = el; n && n !== stop; n = n.parentElement) {
          if (n.hidden || n.hasAttribute('hidden')) { return true; }
          if (getComputedStyle(n).display === 'none') { return true; }
        }
        return false;
      };
      const picked = [];
      const wrappers = new Map();
      for (const el of root.querySelectorAll(itemSel)) {
        if (el.parentElement && el.parentElement.closest(itemSel)) { continue; }
        const wrapper = el.closest('ytmusic-playlist-panel-video-wrapper-renderer');
        if (!wrapper) { picked.push({ el: el, wrapper: null }); continue; }
        const hidden = hiddenWithin(el, wrapper);
        const seen = wrappers.get(wrapper);
        if (!seen) {
          wrappers.set(wrapper, { index: picked.length, hidden: hidden });
          picked.push({ el: el, wrapper: wrapper });
        } else if (seen.hidden && !hidden) {
          picked[seen.index] = { el: el, wrapper: wrapper };
          seen.hidden = false;
        }
      }
      const counts = {};
      return picked.map((p, i) => {
        const d = dataOf(p.el);
        let videoId = (d && (d.videoId || (d.navigationEndpoint && d.navigationEndpoint.watchEndpoint
          && d.navigationEndpoint.watchEndpoint.videoId))) || '';
        if (!videoId) {
          const a = p.el.querySelector('a[href*="watch?v="]');
          if (a) { try { videoId = new URL(a.getAttribute('href'), location.origin).searchParams.get('v') || ''; } catch (e) {} }
        }
        counts[videoId] = (counts[videoId] || 0) + 1;
        const key = videoId ? videoId + '#' + counts[videoId] : 'i' + i;
        return { el: p.el, wrapper: p.wrapper, data: d, wrapperData: dataOf(p.wrapper), videoId: videoId, key: key };
      });
    };
    """

    /// JSON {ok, current, items:[{key, videoId, title, artist, duration,
    /// artwork, current, autoplay}]}: up to 15 played songs before the one
    /// playing and 60 after it. `current` indexes `items` (-1 = none).
    static let queue = queueScript(copy: false)

    /// For a mixtape: JSON {ok, name, items:[…]} — every song in Up next
    /// except autoplay's, and the name of what it's playing from (the
    /// "Playing from" line over the queue, when YTM shows one).
    static let queueCopy = queueScript(copy: true)

    private static func queueScript(copy: Bool) -> String {
    """
    (() => {
      \(queueItemsFunction)
      const text = t => !t ? '' : (t.simpleText || (t.runs || []).map(r => r.text).join(''));
      const items = vinylQueueItems();
      const mp = document.querySelector('#movie_player');
      let playingId = '';
      if (mp && typeof mp.getVideoData === 'function') {
        try { playingId = (mp.getVideoData() || {}).video_id || ''; } catch (e) {}
      }
      const out = [];
      let current = -1;
      for (const it of items) {
        const el = it.el, d = it.data;
        const pick = sel => { const n = el.querySelector(sel); return n ? (n.getAttribute('title') || n.textContent || '').trim() : ''; };
        const title = pick('.song-title') || (d ? text(d.title) : '');
        let artist = pick('.byline') || (d ? text(d.shortBylineText || d.longBylineText) : '');
        artist = artist.split('\\u2022')[0].trim();
        const duration = pick('.duration') || (d ? text(d.lengthText) : '');
        let artwork = '';
        if (d && d.thumbnail && d.thumbnail.thumbnails && d.thumbnail.thumbnails.length) {
          artwork = d.thumbnail.thumbnails[d.thumbnail.thumbnails.length - 1].url || '';
        }
        if (!artwork) {
          const img = el.querySelector('img');
          if (img && img.src && img.src.indexOf('data:') !== 0) { artwork = img.src; }
        }
        // A music video's thumbnail: its song version's album cover, when
        // the wrapper holds one (same trick as the deck's artwork).
        if (artwork.indexOf('ytimg.com') !== -1 && it.wrapperData) {
          try {
            const json = JSON.stringify(it.wrapperData);
            const start = json.indexOf('https://lh3.googleusercontent.com/');
            if (start !== -1) { artwork = json.substring(start, json.indexOf('"', start)); }
          } catch (e) {}
        }
        const selected = el.hasAttribute('selected') || !!(d && d.selected);
        if (selected && current === -1) { current = out.length; }
        out.push({
          key: it.key, videoId: it.videoId, title: title, artist: artist,
          duration: duration, artwork: artwork, current: false,
          autoplay: !!el.closest('#automix-contents')
        });
      }
      if (current === -1 && playingId) { current = out.findIndex(i => i.videoId === playingId); }
      if (current !== -1) { out[current].current = true; }
      if (\(copy)) {
        let name = '';
        const header = document.querySelector('ytmusic-queue-header-renderer');
        const hd = header ? (header.data || (header.__data && header.__data.data) || null) : null;
        if (hd) { name = text(hd.subtitle) || ''; }
        if (!name && header) {
          const sub = header.querySelector('.subtitle, #subtitle, yt-formatted-string.subtitle');
          if (sub) { name = (sub.textContent || '').trim(); }
        }
        return JSON.stringify({ ok: true, name: name, items: out.filter(i => !i.autoplay && i.title) });
      }
      const from = current === -1 ? 0 : Math.max(0, current - 15);
      const to = Math.min(out.length, (current === -1 ? 0 : current) + 61);
      return JSON.stringify({ ok: true, current: current === -1 ? -1 : current - from, items: out.slice(from, to) });
    })();
    """
    }

    /// Play a queue item the way a click in YTM's queue panel does, so the
    /// rest of the queue stays as it is.
    static func clickQueueItem(key: String) -> String {
        """
        (() => {
          \(queueItemsFunction)
          const it = vinylQueueItems().find(i => i.key === \(jsString(key)));
          if (!it) { return '0'; }
          const target = it.el.querySelector('.song-title') || it.el.querySelector('.song-info') || it.el;
          target.click();
          return '1';
        })();
        """
    }

    /// Fallback: navigate with the queue item's own watch endpoint (it
    /// carries the playlist and position, so the queue survives).
    static func navigateToQueueItem(key: String) -> String {
        """
        (() => {
          \(queueItemsFunction)
          const it = vinylQueueItems().find(i => i.key === \(jsString(key)));
          const endpoint = it && it.data && it.data.navigationEndpoint;
          if (!endpoint) { return '0'; }
          const from = document.querySelector('ytmusic-player-bar') || document.querySelector('ytmusic-app');
          if (!from) { return '0'; }
          from.dispatchEvent(new CustomEvent('yt-navigate', {
            bubbles: true, composed: true, detail: { endpoint: endpoint }
          }));
          return '1';
        })();
        """
    }

    // MARK: Queue editing (YTM's own queue store — what its drag-to-reorder
    // and "Remove from queue" use)

    /// The queue element's store (a Redux-style store: dispatch/getState)
    /// and helpers to find an item in its list by our key (videoId#n: the
    /// nth item holding that video). Autoplay picks aren't in this list.
    private static let queueStoreFunctions = """
    const vinylQueueStore = () => {
      const els = [document.querySelector('ytmusic-player-queue#queue'),
                   document.querySelector('#queue'), document.querySelector('ytmusic-player-queue')];
      for (const q of els) {
        if (!q) { continue; }
        const cands = [q.queue && q.queue.store && q.queue.store.store, q.queue && q.queue.store,
                       q.store && q.store.store, q.store];
        for (const s of cands) {
          if (s && typeof s.dispatch === 'function' && typeof s.getState === 'function') { return s; }
        }
      }
      return null;
    };
    const vinylStoreItems = s => {
      try { const st = s.getState(); return (st && st.queue && st.queue.items) || null; }
      catch (e) { return null; }
    };
    const vinylStoreIndex = (items, key) => {
      const m = /^(.*)#(\\d+)$/.exec(key || '');
      if (!m || !items) { return -1; }
      const needle = '"' + m[1] + '"';
      let n = parseInt(m[2], 10);
      for (let i = 0; i < items.length; i++) {
        let json = '';
        try { json = JSON.stringify(items[i]); } catch (e) {}
        if (json.indexOf(needle) !== -1) { n -= 1; if (n === 0) { return i; } }
      }
      return -1;
    };
    """

    // MARK: Jumping within the queue (a song clicked on the back of the sleeve)

    /// A store item's song, with its other version's when it has a
    /// Song/Video switch, and YTM's own number for the item: it stays with
    /// the item, and YTM's router jumps to the item that has it.
    private static let queueSongFunctions = """
    \(queueStoreFunctions)
    const vinylSongs = it => {
      const w = it && it.playlistPanelVideoWrapperRenderer;
      return (w ? [w.primaryRenderer].concat((w.counterpart || []).map(c => c && c.counterpartRenderer)) : [it])
        .map(r => r && r.playlistPanelVideoRenderer).filter(Boolean);
    };
    const vinylWatch = r => (r && r.navigationEndpoint && r.navigationEndpoint.watchEndpoint) || {};
    const vinylNumber = it => { const n = vinylWatch(vinylSongs(it)[0]).index; return typeof n === 'number' ? n : -1; };
    const vinylNumbered = n => (vinylStoreItems(vinylQueueStore()) || []).find(it => vinylNumber(it) === n);
    """

    /// Every song of the queue but autoplay's, as JSON [{key, ids, title,
    /// artist, current}] (QueuedSong). From YTM's store, which has all of a
    /// long queue (its panel shows 250 at most); else from the panel.
    static let playing = """
    (() => {
      \(queueSongFunctions)
      \(queueItemsFunction)
      const text = t => !t ? '' : (t.simpleText || (t.runs || []).map(r => r.text).join(''));
      const idOf = r => (r && (r.videoId || vinylWatch(r).videoId)) || '';
      const song = (key, all, current) => ({
        key: key, ids: all.map(idOf).filter(Boolean), title: text(all[0] && all[0].title),
        artist: text(all[0] && (all[0].shortBylineText || all[0].longBylineText)).split('\\u2022')[0].trim(),
        current: current
      });
      const items = vinylStoreItems(vinylQueueStore());
      if (items && items.every(it => vinylNumber(it) !== -1)) {
        return JSON.stringify(items.map(it => {
          const all = vinylSongs(it);
          return song('@' + vinylNumber(it), all, !!all[0].selected);
        }));
      }
      return JSON.stringify(vinylQueueItems().filter(it => !it.el.closest('#automix-contents')).map(it => {
        const all = [it.data || { videoId: it.videoId }];
        if (it.wrapperData) { all.push(...vinylSongs({ playlistPanelVideoWrapperRenderer: it.wrapperData })); }
        return song(it.key, all, it.el.hasAttribute('selected') || !!all[0].selected);
      }));
    })();
    """

    /// Jump to the item with this number, through YTM's own router: given an
    /// item's endpoint it moves to that item, and the queue, shuffle and
    /// repeat stay as they are.
    static func jumpInQueue(to number: Int) -> String {
        """
        (() => {
          \(queueSongFunctions)
          const it = vinylNumbered(\(number));
          const from = document.querySelector('ytmusic-player-bar') || document.querySelector('ytmusic-app');
          if (!it || !from) { return '0'; }
          from.dispatchEvent(new CustomEvent('yt-navigate', {
            bubbles: true, composed: true, detail: { endpoint: vinylSongs(it)[0].navigationEndpoint }
          }));
          return '1';
        })();
        """
    }

    static func isSelectedInQueue(_ number: Int) -> String {
        """
        (() => {
          \(queueSongFunctions)
          const it = vinylNumbered(\(number));
          return it && vinylSongs(it)[0].selected ? '1' : '0';
        })();
        """
    }

    /// Move a queued song so it sits right before `beforeKey` ('' = the end
    /// of the listener's queue, before autoplay). Checks the result in the
    /// store and corrects once if the move landed one off. '1' moved,
    /// '0' failed, 'nostore' when YTM's store can't be found.
    static func moveQueueItem(key: String, beforeKey: String) -> String {
        """
        (() => {
          \(queueStoreFunctions)
          const key = \(jsString(key)), before = \(jsString(beforeKey));
          const s = vinylQueueStore();
          const items = s && vinylStoreItems(s);
          if (!items) { return 'nostore'; }
          const where = () => {
            const its = vinylStoreItems(s) || [];
            return { held: vinylStoreIndex(its, key),
                     target: before ? vinylStoreIndex(its, before) : its.length };
          };
          let w = where();
          if (w.held < 0 || w.target < 0) { return '0'; }
          if (w.held === w.target - 1) { return '1'; }
          for (let attempt = 0; attempt < 2; attempt++) {
            const to = w.held < w.target ? w.target - 1 : w.target;
            s.dispatch({ type: 'MOVE_ITEM', payload: { fromIndex: w.held, toIndex: to } });
            w = where();
            if (w.held >= 0 && w.held === w.target - 1) { return '1'; }
          }
          return '0';
        })();
        """
    }

    /// Take a song out of the queue. '1' removed, '0' failed, 'nostore'.
    static func removeQueueItem(key: String) -> String {
        """
        (() => {
          \(queueStoreFunctions)
          const s = vinylQueueStore();
          const items = s && vinylStoreItems(s);
          if (!items) { return 'nostore'; }
          const index = vinylStoreIndex(items, \(jsString(key)));
          if (index < 0) { return '0'; }
          const count = items.length;
          s.dispatch({ type: 'REMOVE_ITEM', payload: index });
          return ((vinylStoreItems(s) || []).length === count - 1) ? '1' : '0';
        })();
        """
    }

    // MARK: Shuffle / repeat (the player bar's own buttons)

    /// The player bar's shuffle and repeat buttons, and their state:
    /// shuffle 'ON' | 'OFF', repeat 'NONE' | 'ALL' | 'ONE' ('' with no
    /// button). Read from the bar's reflected attributes, else its data or
    /// the queue's store, else the button itself (pressed, then its label).
    private static let modeFunctions = """
    \(queueStoreFunctions)
    const vinylModeButtons = bar => {
      const pick = sels => { for (const s of sels) { const b = bar.querySelector(s); if (b) { return b; } } return null; };
      return {
        shuffle: pick(['.right-controls-buttons .shuffle', 'tp-yt-paper-icon-button.shuffle', 'yt-icon-button.shuffle', '.shuffle']),
        repeat: pick(['.right-controls-buttons .repeat', 'tp-yt-paper-icon-button.repeat', 'yt-icon-button.repeat', '.repeat'])
      };
    };
    const vinylPressed = el => !!el && (el.getAttribute('aria-pressed') === 'true'
      || !!(el.querySelector && el.querySelector('[aria-pressed="true"]')));
    const vinylShuffleStatus = bar => {
      const b = vinylModeButtons(bar).shuffle;
      if (!b) { return ''; }
      if (bar.hasAttribute('shuffle-on') || bar.shuffleOn === true || vinylPressed(b)) { return 'ON'; }
      return 'OFF';
    };
    const vinylRepeatStatus = bar => {
      const b = vinylModeButtons(bar).repeat;
      if (!b) { return ''; }
      const known = s => (s === 'NONE' || s === 'ALL' || s === 'ONE') ? s : '';
      let s = known(String(bar.getAttribute('repeat-mode_') || bar.getAttribute('repeat-mode') || '').toUpperCase());
      if (s) { return s; }
      s = known(String(bar.repeatMode_ || bar.repeatMode || '').toUpperCase());
      if (s) { return s; }
      try {
        const st = vinylQueueStore() && vinylQueueStore().getState();
        s = known(String((st && st.queue && st.queue.repeatMode) || '').toUpperCase());
        if (s) { return s; }
      } catch (e) {}
      const label = String(b.getAttribute('title') || b.getAttribute('aria-label') || '').toLowerCase();
      if (/\\bone\\b|\\b1\\b/.test(label)) { return 'ONE'; }
      if (/\\ball\\b/.test(label)) { return 'ALL'; }
      return 'NONE';
    };
    """

    /// Turn YTM's shuffle 'ON' or 'OFF' by clicking its own button, as a
    /// listener would. '1' done (or already so), '0' no button to click.
    static func setShuffle(_ status: String) -> String {
        """
        (() => {
          const bar = document.querySelector('ytmusic-player-bar');
          if (!bar) { return '0'; }
          \(modeFunctions)
          const b = vinylModeButtons(bar).shuffle;
          if (!b) { return '0'; }
          \(orderSignatureFunction)
          // Note the queue as it is, so shuffleAnswered can tell when the
          // new order lands in YTM's store (before its list re-renders).
          const st = vinylQueueStore(), items = st ? vinylStoreItems(st) : null;
          window.vinylShuffleWatch = items ? { items: items, order: vinylOrderSignature(items) } : null;
          if (vinylShuffleStatus(bar) !== \(jsString(status))) { b.click(); }
          return '1';
        })();
        """
    }

    /// The store's queue items as one string of video ids (the song each
    /// item plays), enough to tell one order from another.
    static let orderSignatureFunction = """
    const vinylOrderSignature = items => (items || []).map(it => {
      try {
        const w = it.playlistPanelVideoWrapperRenderer;
        const r = it.playlistPanelVideoRenderer
          || (w && w.primaryRenderer && w.primaryRenderer.playlistPanelVideoRenderer);
        if (r && r.videoId) { return r.videoId; }
        const m = /"videoId":"([^"]+)"/.exec(JSON.stringify(it));
        return m ? m[1] : '?';
      } catch (e) { return '?'; }
    }).join(',');
    """

    /// After a shuffle press: has YTM's new order landed in its store?
    /// YTM's shuffle button asks YouTube's server for a freshly shuffled
    /// queue (one watch-next round trip) and swaps the store's items when
    /// the answer comes. '1' it has (asked once: the watch ends), '0' not
    /// yet, '' nothing to watch (no store, or no press armed it).
    static let shuffleAnswered = """
    (() => {
      \(queueStoreFunctions)
      \(orderSignatureFunction)
      const w = window.vinylShuffleWatch, st = vinylQueueStore();
      if (!w || !st) { return ''; }
      const items = vinylStoreItems(st);
      if (!items || items === w.items) { return '0'; }
      w.items = items;
      if (vinylOrderSignature(items) === w.order) { return '0'; }
      window.vinylShuffleWatch = null;
      return '1';
    })();
    """

    /// Set YTM's repeat to 'NONE' | 'ALL' | 'ONE': its button steps off →
    /// all → one → off, so click it as many times as it takes from where it
    /// is. '1' done (or already so), '0' no button to click.
    static func setRepeat(_ status: String) -> String {
        """
        (() => {
          const bar = document.querySelector('ytmusic-player-bar');
          if (!bar) { return '0'; }
          \(modeFunctions)
          const b = vinylModeButtons(bar).repeat;
          if (!b) { return '0'; }
          const order = ['NONE', 'ALL', 'ONE'];
          const from = order.indexOf(vinylRepeatStatus(bar)), to = order.indexOf(\(jsString(status)));
          if (from < 0 || to < 0) { return '0'; }
          for (let i = 0; i < (to - from + 3) % 3; i++) { b.click(); }
          return '1';
        })();
        """
    }

    // MARK: Lyrics (from YTM's own Lyrics tab — invisible in deck mode)

    static let openLyricsTab = """
    (() => {
      const tabs = Array.from(document.querySelectorAll('ytmusic-player-page tp-yt-paper-tab'));
      if (!tabs.length) { return '0'; }
      const lyricsTab = tabs.find(t => (t.textContent || '').trim().toLowerCase() === 'lyrics') || tabs[1];
      lyricsTab.click();
      return '1';
    })();
    """

    static let readLyrics = """
    (() => {
      const page = document.querySelector('ytmusic-player-page');
      if (!page) { return JSON.stringify({status:'unavailable'}); }
      const timed = page.querySelector('ytmusic-timed-lyrics-renderer');
      if (timed) {
        const text = (timed.innerText || '').trim();
        if (text) { return JSON.stringify({status:'ok', source:'YouTube Music', lyrics:text}); }
      }
      const shelf = page.querySelector('ytmusic-description-shelf-renderer');
      if (shelf) {
        const body = shelf.querySelector('.non-expandable') || shelf.querySelector('yt-formatted-string.description') || shelf;
        const footer = shelf.querySelector('yt-formatted-string.footer');
        const text = (body.innerText || '').trim();
        if (text) {
          return JSON.stringify({status:'ok', source: footer ? (footer.innerText || '').trim() : '', lyrics:text});
        }
      }
      const msg = page.querySelector('ytmusic-tab-renderer ytmusic-message-renderer');
      if (msg && (msg.innerText || '').trim()) { return JSON.stringify({status:'none'}); }
      return JSON.stringify({status:'loading'});
    })();
    """

    static let restoreTab = """
    (() => {
      const tabs = Array.from(document.querySelectorAll('ytmusic-player-page tp-yt-paper-tab'));
      if (tabs.length) { tabs[0].click(); return '1'; }
      return '0';
    })();
    """

    /// The albums saved in the signed-in listener's YouTube Music library,
    /// through YTM's own request helper (it signs the requests; nothing of
    /// the session leaves the page). An async function body, for
    /// callAsyncJavaScript. {signedIn, items:[{title,kind,artist,browseId,
    /// thumb}]} — or {error}.
    static let libraryAlbums = """
      const app = document.querySelector('ytmusic-app');
      const nm = app && (app.networkManager || app.networkManager_);
      const signedIn = !!(window.ytcfg && ytcfg.get('LOGGED_IN'));
      if (!signedIn) return JSON.stringify({signedIn: false, items: []});
      if (!nm || typeof nm.fetch !== 'function') return JSON.stringify({error: 'no request helper'});
      const text = n => ((n && n.runs) || []).map(r => r.text).join('');
      const items = [], seen = new Set();
      let token = null;
      const take = (node) => {
        let next = null;
        (function walk(n) {
          if (!n || typeof n !== 'object') return;
          const t = n.musicTwoRowItemRenderer;
          if (t) {
            const id = t.navigationEndpoint && t.navigationEndpoint.browseEndpoint
              && t.navigationEndpoint.browseEndpoint.browseId;
            if (id && id.startsWith('MPREb_') && !seen.has(id)) {
              seen.add(id);
              const runs = (t.subtitle && t.subtitle.runs) || [];
              const linked = runs.filter(r => r.navigationEndpoint && r.navigationEndpoint.browseEndpoint)
                                 .map(r => r.text);
              const parts = text(t.subtitle).split('•').map(x => x.trim()).filter(Boolean);
              const thumbs = (((t.thumbnailRenderer || {}).musicThumbnailRenderer || {}).thumbnail || {}).thumbnails || [];
              items.push({title: text(t.title), kind: parts[0] || '',
                          artist: linked.length ? linked.join(', ') : (parts[1] || ''),
                          browseId: id, thumb: thumbs.length ? thumbs[thumbs.length - 1].url : ''});
            }
          }
          if (n.nextContinuationData && n.nextContinuationData.continuation) next = n.nextContinuationData.continuation;
          if (n.continuationCommand && n.continuationCommand.token) next = n.continuationCommand.token;
          for (const k in n) walk(n[k]);
        })(node);
        return next;
      };
      try {
        token = take(await nm.fetch('/browse', {browseId: 'FEmusic_liked_albums'}));
        for (let page = 0; token && page < 40; page++) {
          const before = items.length, used = token;
          token = take(await nm.fetch('/browse', {continuation: used}));
          if (items.length === before || token === used) break;
        }
      } catch (e) {
        if (!items.length) return JSON.stringify({error: String(e)});
      }
      return JSON.stringify({signedIn: true, items});
    """

    /// YouTube Music's Home feed (quick picks, mixes, recommended albums)
    /// through YTM's own request helper, like `libraryAlbums`: the first
    /// page and up to two more. Raw responses, parsed in Swift
    /// (HomeFeed.parse), so the parsing is testable. An async function
    /// body, for callAsyncJavaScript. {signedIn, pages:[…]} — or {error}.
    static let homeFeed = """
      const app = document.querySelector('ytmusic-app');
      const nm = app && (app.networkManager || app.networkManager_);
      const signedIn = !!(window.ytcfg && ytcfg.get('LOGGED_IN'));
      if (!nm || typeof nm.fetch !== 'function') return JSON.stringify({error: 'no request helper'});
      const nextToken = (node) => {
        let found = null;
        (function walk(n) {
          if (found || !n || typeof n !== 'object') return;
          if (n.nextContinuationData && n.nextContinuationData.continuation) { found = n.nextContinuationData.continuation; return; }
          if (n.continuationCommand && n.continuationCommand.token) { found = n.continuationCommand.token; return; }
          for (const k in n) walk(n[k]);
        })(node);
        return found;
      };
      const pages = [];
      try {
        let page = await nm.fetch('/browse', {browseId: 'FEmusic_home'});
        pages.push(page);
        for (let i = 0; i < 2; i++) {
          const token = nextToken(page.continuationContents || page.contents || page);
          if (!token) break;
          page = await nm.fetch('/browse', {continuation: token});
          pages.push(page);
        }
      } catch (e) {
        if (!pages.length) return JSON.stringify({error: String(e)});
      }
      return JSON.stringify({signedIn, pages});
    """

    // MARK: Page check (is everything above still where it was?)

    /// Which of the page parts the scripts above drive can be found, with
    /// what's going on (so PageCheck knows which ought to be there): JSON
    /// {app, playing, track, signedIn, found:{part: bool}}. Keep its
    /// selectors in step with the scripts that use them.
    static let probe = """
    (() => {
      \(modeFunctions)
      \(likeFunctions)
      const has = sel => !!document.querySelector(sel);
      const v = document.querySelector('#movie_player video') || document.querySelector('video');
      const bar = document.querySelector('ytmusic-player-bar');
      const md = typeof navigator !== 'undefined' && navigator.mediaSession && navigator.mediaSession.metadata;
      const domTitle = bar && bar.querySelector('.title');
      const like = vinylLikeRenderer();
      const likeButtons = like ? vinylLikeButtons(like) : {};
      const modes = bar ? vinylModeButtons(bar) : {};
      return JSON.stringify({
        app: has('ytmusic-app'),
        playing: !!(v && !v.paused && !v.ended),
        track: !!((md && md.title) || (domTitle && domTitle.textContent.trim())),
        signedIn: !!(window.ytcfg && typeof ytcfg.get === 'function' && ytcfg.get('LOGGED_IN')),
        found: {
          bar: !!bar,
          video: !!v,
          playPause: has('ytmusic-player-bar #play-pause-button'),
          next: has('ytmusic-player-bar .next-button'),
          previous: has('ytmusic-player-bar .previous-button'),
          progress: has('ytmusic-player-bar #progress-bar'),
          title: !!domTitle,
          shuffle: !!modes.shuffle,
          repeat: !!modes.repeat,
          like: !!(likeButtons.like || likeButtons.dislike),
          queue: has('ytmusic-player-queue') || has('#queue'),
          lyrics: document.querySelectorAll('ytmusic-player-page tp-yt-paper-tab').length > 0,
          search: has('ytmusic-search-box')
        }
      });
    })();
    """
}
