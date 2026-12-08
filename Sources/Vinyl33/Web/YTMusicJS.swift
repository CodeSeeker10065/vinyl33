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
        artist: (md && md.artist) || domArtist,
        artworkURL: art,
        isPlaying: !!(v && !v.paused && !v.ended),
        position: position,
        duration: duration
      });
    })();
    """

    static let playPause = """
    (() => {
      const b = document.querySelector('ytmusic-player-bar #play-pause-button');
      if (b) { b.click(); return '1'; }
      const v = document.querySelector('#movie_player video') || document.querySelector('video');
      if (v) { if (v.paused) { v.play(); } else { v.pause(); } return '1'; }
      return '0';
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
}
