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
      return JSON.stringify({
        bridge: 'ok',
        title: (md && md.title) || domTitle,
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

    static func navigateToSearch(query: String) -> String {
        let escaped = query
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
        return """
        (() => {
          location.assign('https://music.youtube.com/search?q=' + encodeURIComponent('\(escaped)'));
          return '1';
        })();
        """
    }

    static let clickTopSearchResult = """
    (() => {
      const item = document.querySelector('ytmusic-shelf-renderer ytmusic-responsive-list-item-renderer');
      if (!item) { return '0'; }
      const play = item.querySelector('ytmusic-play-button-renderer #button')
        || item.querySelector('ytmusic-play-button-renderer button')
        || item.querySelector('#play-button button');
      if (play) { play.click(); return '1'; }
      const link = item.querySelector('.title a') || item.querySelector('a.yt-simple-endpoint');
      if (link) { link.click(); return '1'; }
      return '0';
    })();
    """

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
