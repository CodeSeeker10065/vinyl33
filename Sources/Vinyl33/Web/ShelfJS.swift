import Foundation

/// Page scripts for the shelf: the signed-in listener's saved albums, read
/// from YouTube Music's own internal API (the same `youtubei/v1/browse`
/// call its Library page makes), and playing one of them in-app.
///
/// The fetch bodies run through `callAsyncJavaScript` (they await
/// promises), so they are function bodies: `return` hands back a JSON
/// string and their inputs arrive as arguments, never spliced in.
enum ShelfJS {
    /// Shared helpers: auth header, a POST to browse, and a defensive
    /// walk over the response (YTM's nesting drifts, so nothing below
    /// relies on exact paths).
    private static let helpers = """
    const ORIGIN = 'https://music.youtube.com';
    const cfg = (key) => {
      try { return (window.ytcfg && typeof ytcfg.get === 'function') ? ytcfg.get(key) : undefined; }
      catch (e) { return undefined; }
    };
    const context = cfg('INNERTUBE_CONTEXT');
    const cookie = (name) => {
      for (const part of document.cookie.split(';')) {
        const i = part.indexOf('=');
        if (i > 0 && part.slice(0, i).trim() === name) { return part.slice(i + 1).trim(); }
      }
      return '';
    };
    // Google's first-party auth: SHA-1 of "<ts> <SAPISID> <origin>".
    const sapisid = cookie('SAPISID') || cookie('__Secure-3PAPISID');
    const authorization = async () => {
      const ts = Math.floor(Date.now() / 1000);
      const bytes = new TextEncoder().encode(ts + ' ' + sapisid + ' ' + ORIGIN);
      const digest = await crypto.subtle.digest('SHA-1', bytes);
      const hex = Array.from(new Uint8Array(digest), (b) => b.toString(16).padStart(2, '0')).join('');
      return 'SAPISIDHASH ' + ts + '_' + hex;
    };
    const post = async (body, query) => {
      const headers = {
        'Content-Type': 'application/json',
        'Authorization': await authorization(),
        'X-Origin': ORIGIN,
        // The signed-in account's slot (0 unless several are signed in).
        'X-Goog-AuthUser': String(cfg('SESSION_INDEX') ?? 0),
      };
      const clientName = cfg('INNERTUBE_CONTEXT_CLIENT_NAME');
      const clientVersion = cfg('INNERTUBE_CLIENT_VERSION');
      const visitor = cfg('VISITOR_DATA');
      if (clientName) { headers['X-Youtube-Client-Name'] = String(clientName); }
      if (clientVersion) { headers['X-Youtube-Client-Version'] = String(clientVersion); }
      if (visitor) { headers['X-Goog-Visitor-Id'] = String(visitor); }
      const abort = new AbortController();
      const timer = setTimeout(() => abort.abort(), 15000);
      try {
        const res = await fetch('/youtubei/v1/browse?prettyPrint=false' + (query || ''), {
          method: 'POST', credentials: 'include', headers,
          body: JSON.stringify(Object.assign({ context }, body)),
          signal: abort.signal,
        });
        if (res.status === 401 || res.status === 403) {
          const e = new Error('HTTP ' + res.status); e.signedOut = true; throw e;
        }
        if (!res.ok) { throw new Error('HTTP ' + res.status); }
        return await res.json();
      } finally {
        clearTimeout(timer);
      }
    };
    // visit(key, value) returning false skips that value's subtree.
    const walk = (node, visit, depth) => {
      if (!node || typeof node !== 'object' || depth > 64) { return; }
      if (Array.isArray(node)) { for (const x of node) { walk(x, visit, depth + 1); } return; }
      for (const key of Object.keys(node)) {
        if (visit(key, node[key]) === false) { continue; }
        walk(node[key], visit, depth + 1);
      }
    };
    const findString = (node, keys, test) => {
      let found = '';
      walk(node, (k, v) => {
        if (found) { return false; }
        if (keys.includes(k) && typeof v === 'string' && (!test || test(v))) { found = v; return false; }
      }, 0);
      return found;
    };
    const isAlbumPlaylist = (id) => id.startsWith('OLAK5uy_');
    """

    /// The library's saved albums, following continuations up to
    /// `maxAlbums`. JSON {status: ok | signedOut | notReady | error,
    /// albums: [{title, artist, year, thumbnail, browseId, playlistId}],
    /// error}; a later page failing keeps what was read (status ok, error set).
    static let libraryAlbums = helpers + """

    const reply = (status, albums, error) =>
      JSON.stringify({ status, albums: albums || [], error: error ? String(error) : '' });
    if (!context) { return reply('notReady', [], 'ytcfg not available yet'); }
    if (cfg('LOGGED_IN') === false || !sapisid) { return reply('signedOut'); }

    const text = (t) => !t ? '' : (t.simpleText || (t.runs || []).map((r) => r.text || '').join(''));
    const pageTypeOf = (run) => {
      const be = run.navigationEndpoint && run.navigationEndpoint.browseEndpoint;
      if (!be) { return ''; }
      const music = be.browseEndpointContextSupportedConfigs
        && be.browseEndpointContextSupportedConfigs.browseEndpointContextMusicConfig;
      return (music && music.pageType) || (/^UC/.test(be.browseId || '') ? 'ARTIST' : 'LINK');
    };

    // "Album • Artist • 2021", "Artist • 2021", "EP • A & B": split on the
    // bullets (in their own runs or inside one), then pick by shape.
    const parseSubtitle = (subtitle) => {
      const parts = [];
      let current = { text: '', artist: false };
      for (const run of (subtitle && subtitle.runs) || []) {
        const pieces = String(run.text || '').split(/\\s*[•·]\\s*/);
        pieces.forEach((piece, i) => {
          if (i > 0) { parts.push(current); current = { text: '', artist: false }; }
          current.text += piece;
        });
        const type = pageTypeOf(run);
        if (type.includes('ARTIST') || type.includes('USER_CHANNEL')) { current.artist = true; }
      }
      parts.push(current);
      const clean = parts.map((p) => ({ text: p.text.trim(), artist: p.artist })).filter((p) => p.text);
      const year = clean.find((p) => /^\\d{4}$/.test(p.text));
      const kind = /^(album|single|ep|playlist|compilation|live|soundtrack|mixtape|demo|audiobook)$/i;
      const artist = clean.find((p) => p.artist)
        || clean.find((p) => p !== year && !kind.test(p.text));
      return { artist: artist ? artist.text : '', year: year ? year.text : '' };
    };

    const parseItem = (r) => {
      const title = text(r.title);
      const browseId = findString(r.navigationEndpoint || r.title, ['browseId'], (v) => v.startsWith('MPRE'))
        || findString(r, ['browseId'], (v) => v.startsWith('MPRE'));
      // The play button on the cover carries the album's playlist.
      const playlistId = findString(r.thumbnailOverlay, ['playlistId'], isAlbumPlaylist)
        || findString(r, ['playlistId', 'audioPlaylistId'], isAlbumPlaylist)
        || findString(r.thumbnailOverlay, ['playlistId'])
        || '';
      let thumbnail = '';
      let width = -1;
      walk(r.thumbnailRenderer || r.thumbnail, (k, v) => {
        if (k !== 'thumbnails' || !Array.isArray(v)) { return; }
        for (const t of v) {
          if (t && typeof t.url === 'string' && (t.width || 0) > width) { thumbnail = t.url; width = t.width || 0; }
        }
        return false;
      }, 0);
      if (thumbnail.startsWith('//')) { thumbnail = 'https:' + thumbnail; }
      const sub = parseSubtitle(r.subtitle);
      return { title, artist: sub.artist, year: sub.year, thumbnail, browseId, playlistId };
    };

    const albums = [];
    const seen = new Set();
    const used = new Set();
    // One page: its album cards, and the next page's token (old-style
    // nextContinuationData goes in the URL, new-style continuationCommand
    // in the body).
    const read = (page) => {
      let next = null;
      walk(page, (k, v) => {
        if (k === 'musicTwoRowItemRenderer' && v && typeof v === 'object') {
          const album = parseItem(v);
          const key = album.browseId || album.playlistId || (album.title + '|' + album.artist);
          const isAlbum = album.browseId.startsWith('MPRE') || isAlbumPlaylist(album.playlistId);
          if (album.title && isAlbum && !seen.has(key)) { seen.add(key); albums.push(album); }
          return false;
        }
        if (k === 'nextContinuationData' && v && typeof v.continuation === 'string' && !next) {
          next = { token: v.continuation, style: 'query' };
        }
        // Only the grid's own "load more" item (not, say, a sort chip).
        if (k === 'continuationItemRenderer' && v && !next) {
          const token = findString(v, ['token']);
          if (token) { next = { token, style: 'body' }; }
          return false;
        }
      }, 0);
      return next && !used.has(next.token) ? next : null;
    };
    const fetchPage = (next) => {
      const encoded = encodeURIComponent(next.token);
      return next.style === 'query'
        ? post({}, '&ctoken=' + encoded + '&continuation=' + encoded + '&type=next')
        : post({ continuation: next.token });
    };

    try {
      let next = read(await post({ browseId: 'FEmusic_liked_albums' }));
      let pages = 1;
      while (next && albums.length < maxAlbums && pages < 25) {
        used.add(next.token);
        let page;
        try {
          page = await fetchPage(next);
        } catch (e) {
          if (e.signedOut) { throw e; }
          // The other continuation style, once.
          page = await fetchPage({ token: next.token, style: next.style === 'query' ? 'body' : 'query' });
        }
        pages += 1;
        next = read(page);
      }
      return reply('ok', albums.slice(0, maxAlbums));
    } catch (e) {
      if (e && e.signedOut) { return reply('signedOut', [], e.message); }
      // Whatever was read before a later page failed still lines up.
      if (albums.length) { return reply('ok', albums.slice(0, maxAlbums), (e && e.message) || e); }
      return reply('error', [], (e && e.name === 'AbortError') ? 'timed out' : ((e && e.message) || e));
    }
    """

    /// An album card without a playlist: read the album's own page for it.
    /// Returns its OLAK5uy_… ID, or '' (argument: `browseId`).
    static let albumPlaylistId = helpers + """

    if (!context || !sapisid) { return ''; }
    try {
      const page = await post({ browseId });
      return findString(page, ['playlistId', 'audioPlaylistId'], isAlbumPlaylist);
    } catch (e) {
      return '';
    }
    """

    /// The playlist the player is on now ('' if none), from the player or
    /// the watch URL.
    static let currentPlaylistId = """
    (() => {
      const mp = document.querySelector('#movie_player');
      if (mp && typeof mp.getPlaylistId === 'function') {
        const id = mp.getPlaylistId();
        if (id) { return String(id); }
      }
      if (location.pathname === '/watch') {
        return new URLSearchParams(location.search).get('list') || '';
      }
      return '';
    })();
    """

    /// In-app plays (no reload). `playlistId` must already be validated.
    static func softPlayAlbum(playlistId: String) -> String {
        YTMusicJS.navigate(endpoint: "{ watchEndpoint: { playlistId: '\(playlistId)' } }")
    }

    static func softPlayAlbumPlaylist(playlistId: String) -> String {
        YTMusicJS.navigate(endpoint: "{ watchPlaylistEndpoint: { playlistId: '\(playlistId)' } }")
    }

    /// Full page load of the album's playlist (last resort).
    static func hardPlayAlbum(playlistId: String) -> String {
        """
        (() => {
          location.assign('https://music.youtube.com/watch?list=\(playlistId)');
          return '1';
        })();
        """
    }
}
