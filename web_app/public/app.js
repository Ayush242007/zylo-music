(() => {
  'use strict';

  const STORAGE_KEY = 'zylo_web_state_v1';
  const MOODS = [
    { label: 'Bollywood Chill', sub: 'Soft Hindi melodies', q: 'arijit singh chill hindi', bg: 'linear-gradient(135deg,#7b2ff7,#f107a3)' },
    { label: 'Lo-Fi Beats', sub: 'Focus & late nights', q: 'prateek kuhad chill', bg: 'linear-gradient(135deg,#1a2980,#26d0ce)' },
    { label: 'Workout', sub: 'High-energy anthems', q: 'karan aujla workout', bg: 'linear-gradient(135deg,#ff416c,#ff4b2b)' },
    { label: 'Indie India', sub: 'Dreamy & fresh vocals', q: 'anuv jain bayaan indie', bg: 'linear-gradient(135deg,#11998e,#38ef7d)' },
    { label: 'Late Night Drive', sub: 'Smooth midnight vibes', q: 'the weeknd late night', bg: 'linear-gradient(135deg,#0f2027,#2c5364)' },
    { label: 'Punjabi Hits', sub: 'Chart-topping bangers', q: 'diljit dosanjh hits', bg: 'linear-gradient(135deg,#f7971e,#ffd200)' },
  ];

  const ICONS = {
    play: '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M7.4 5.5c0-1.12 1.22-1.8 2.18-1.22l10.2 6.4c.92.57.92 1.87 0 2.44l-10.2 6.4c-.96.58-2.18-.1-2.18-1.22V5.5z"/></svg>',
    pause: '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><rect x="6" y="4.2" width="4.4" height="15.6" rx="1.7"/><rect x="13.6" y="4.2" width="4.4" height="15.6" rx="1.7"/></svg>',
    heartOutline: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M12 20.2c-.3 0-.6-.1-.8-.3l-6.6-6.2a4.9 4.9 0 0 1 0-7.1 5.1 5.1 0 0 1 7.2 0l.2.2.2-.2a5.1 5.1 0 0 1 7.2 0 4.9 4.9 0 0 1 0 7.1l-6.6 6.2c-.2.2-.5.3-.8.3z"/></svg>',
    heartFill: '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M12 20.2c-.3 0-.6-.1-.8-.3l-6.6-6.2a4.9 4.9 0 0 1 0-7.1 5.1 5.1 0 0 1 7.2 0l.2.2.2-.2a5.1 5.1 0 0 1 7.2 0 4.9 4.9 0 0 1 0 7.1l-6.6 6.2c-.2.2-.5.3-.8.3z"/></svg>',
    repeat: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M17 2l4 4-4 4"/><path d="M3 11v-1a4 4 0 0 1 4-4h14"/><path d="M7 22l-4-4 4-4"/><path d="M21 13v1a4 4 0 0 1-4 4H3"/></svg>',
    repeatOne: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M17 2l4 4-4 4"/><path d="M3 11v-1a4 4 0 0 1 4-4h14"/><path d="M7 22l-4-4 4-4"/><path d="M21 13v1a4 4 0 0 1-4 4H3"/><path d="M10.8 10.6l1.4-.9v4.8" stroke-width="1.9"/></svg>',
    plus: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" aria-hidden="true"><path d="M12 5v14M5 12h14"/></svg>',
    close: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" aria-hidden="true"><path d="M18 6L6 18M6 6l12 12"/></svg>',
    bolt: '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M13 2L4.5 13h6l-1 9L19.5 10h-6L13 2z"/></svg>',
    chevronRight: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M9 6l6 6-6 6"/></svg>',
    volLow: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><polygon points="11 5 6 9 2 9 2 15 6 15 11 19 11 5"/></svg>',
    volMute: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><polygon points="11 5 6 9 2 9 2 15 6 15 11 19 11 5"/><line x1="23" y1="9" x2="17" y2="15"/><line x1="17" y1="9" x2="23" y2="15"/></svg>',
    more: '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><circle cx="5" cy="12" r="1.9"/><circle cx="12" cy="12" r="1.9"/><circle cx="19" cy="12" r="1.9"/></svg>',
    grip: '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" aria-hidden="true"><line x1="5" y1="8.5" x2="19" y2="8.5"/><line x1="5" y1="15.5" x2="19" y2="15.5"/></svg>',
    pin: '<svg viewBox="0 0 24 24" fill="currentColor" aria-hidden="true"><path d="M16 3l5 5-1.5 1.5-1.2-.5-3.8 3.8.5 4.2-1.4 1.4-4-4-4.9 4.9-1.4-1.4 4.9-4.9-4-4L5.6 9l4.2.5 3.8-3.8-.5-1.2L16 3z"/></svg>',
  };

  const SUGGESTED_SEARCHES = [
    'Safar', 'Arijit Singh', 'Diljit Dosanjh', 'Anuv Jain',
    'Taare', 'Tame Impala', 'AP Dhillon', 'The Weeknd',
    'Karan Aujla', 'Prateek Kuhad',
  ];

  const defaultState = {
    liked: [],
    recent: [],
    playlists: [],
    queueState: { tracks: [], index: -1 },
    taste: { artists: {}, skips: [], skipArtists: [] },
    settings: { quality: 'high', preload: true, autoplay: true, volume: 1, shuffle: false },
  };

  let state = loadState();
  let queue = [];
  let unshuffledQueue = [];
  let currentIndex = -1;
  let shuffle = Boolean(state.settings.shuffle);
  let repeat = 'off';
  let npView = 'art';
  let lyricsLines = [];
  let lastActiveLyric = -1;
  let currentDetailPlaylist = null;
  let discoverTracks = [];
  let searchTimer = null;
  let hlsInstance = null;
  const preloadCache = new Map();
  const ambientCache = new Map();
  const artworkRepairTried = new Set();
  const artworkRepairInFlight = new Map();
  let preloadInFlight = new Set();
  let loadGen = 0;
  let npHistoryPushed = false;
  let currentTopColor = '#1c1824';
  let currentBottomColor = '#12101a';
  let currentAmbientUrl = '';
  let isScrubbing = false;
  let pendingSeekPct = 0;
  let seekIgnoreUntil = 0;
  let autoplayInFlight = false;
  let autoplayLastSeedId = '';
  let lastSkipAdaptToastAt = 0;
  let tasteBoostedTrackId = '';
  let queueDirty = false;
  let saveTimer = 0;
  let isBuffering = false;
  let pendingPlaylistTrack = null;
  let pendingMenuTrack = null;
  let pendingMenuContext = null;
  let activePopupAnchorEl = null;
  let isQueueDragging = false;
  let confirmCallback = null;
  let lastNonZeroVolume = 1;
  const PRELOAD_TTL_SAAVN_MS = 12 * 60 * 1000;
  const PRELOAD_TTL_SC_MS = 6 * 60 * 1000;
  let pausedAt = 0;
  let lastKnownPos = 0;
  let resumeWatchdogTimer = 0;
  let retriedTrackId = '';
  let recoveringStream = false;
  let uiDirtyOnResume = false;
  let suppressNextClickUntil = 0;

  const isIos = /iphone|ipad|ipod/i.test(navigator.userAgent);
  const $ = (id) => document.getElementById(id);
  let audio = $('audioPlayer');
  const npSheet = $('nowPlayingSheet');
  const npBgLayer = $('npBgLayer');
  const npAmbient = $('npAmbient');
  const scrubberWrap = $('scrubberWrap');
  const scrubberTrack = $('scrubberTrack');
  const scrubberFill = $('scrubberFill');
  const miniProgress = $('miniProgress');
  const npPlayBtn = $('npPlayBtn');
  const miniPlayBtn = $('miniPlayBtn');

  function loadState() {
    try {
      const raw = localStorage.getItem(STORAGE_KEY);
      if (!raw) return structuredClone(defaultState);
      const parsed = JSON.parse(raw);
      const qs = parsed.queueState;
      const ts = parsed.taste;
      return {
        liked: Array.isArray(parsed.liked) ? parsed.liked : [],
        recent: Array.isArray(parsed.recent) ? parsed.recent : [],
        playlists: Array.isArray(parsed.playlists) ? parsed.playlists : [],
        queueState: qs && Array.isArray(qs.tracks)
          ? { tracks: qs.tracks.slice(0, 120), index: Number.isInteger(qs.index) ? qs.index : -1 }
          : { tracks: [], index: -1 },
        taste: ts && typeof ts === 'object'
          ? {
              artists: ts.artists && typeof ts.artists === 'object' ? ts.artists : {},
              skips: Array.isArray(ts.skips) ? ts.skips.slice(0, 30) : [],
              skipArtists: Array.isArray(ts.skipArtists) ? ts.skipArtists.slice(0, 10) : [],
            }
          : { artists: {}, skips: [], skipArtists: [] },
        settings: { ...defaultState.settings, ...(parsed.settings || {}) },
      };
    } catch {
      return structuredClone(defaultState);
    }
  }
  function saveQueueState() {
    state.queueState = {
      tracks: queue.slice(0, 120),
      index: queue.length ? Math.max(0, Math.min(currentIndex, Math.min(queue.length, 120) - 1)) : -1,
    };
    saveState();
  }
  function flushSaveState() {
    if (saveTimer) { clearTimeout(saveTimer); saveTimer = 0; }
    try { localStorage.setItem(STORAGE_KEY, JSON.stringify(state)); } catch {}
  }
  function saveState() {
    if (saveTimer) clearTimeout(saveTimer);
    saveTimer = setTimeout(flushSaveState, 180);
  }
  window.addEventListener('pagehide', flushSaveState);
  document.addEventListener('visibilitychange', () => {
    if (document.visibilityState === 'hidden') {
      flushSaveState();
      if (isCrossfading) {
        cancelAutoMix();
      }
    } else if (document.visibilityState === 'visible') {
      if (uiDirtyOnResume && queue[currentIndex]) {
        uiDirtyOnResume = false;
        const t = queue[currentIndex];
        syncTrackChrome(t, { deferHeavy: false });
        syncPlayButtons();
        syncMediaPosition();
      }
      // Safety net if iOS suspended JS right as the song ended
      if (audio.ended && queue.length) {
        nextTrack({ forcePlay: true, fromEnded: true });
      }
    }
  });

  const reducedMotionQuery = window.matchMedia('(prefers-reduced-motion: reduce)');
  const prefersReducedMotion = () => reducedMotionQuery.matches;

  const npAmbientB = $('npAmbientB');
  const scrubberGlow = $('scrubberGlow');
  const scrubberThumb = $('scrubberThumb');
  let activeAmbientSlot = 'A';
  let lastTabIndex = 0;

  function openSheet(id) {
    const el = $(id);
    if (!el) return;
    el.classList.remove('hidden');
    // Force layout flush so CSS transition plays cleanly from closed -> open
    void el.offsetWidth;
    el.classList.add('open');
  }

  function closeSheet(id) {
    const el = $(id);
    if (!el || el.classList.contains('hidden')) return;
    el.classList.remove('open');
    const delay = prefersReducedMotion() ? 0 : 240;
    setTimeout(() => {
      if (!el.classList.contains('open')) el.classList.add('hidden');
    }, delay);
  }

  let toastTimer = null;
  let toastHideTimer = null;
  function toast(msg) {
    const el = $('toast');
    el.textContent = msg;
    clearTimeout(toastTimer);
    clearTimeout(toastHideTimer);
    el.classList.remove('hidden');
    void el.offsetWidth;
    el.classList.add('show');
    toastTimer = setTimeout(() => {
      el.classList.remove('show');
      toastHideTimer = setTimeout(() => {
        if (!el.classList.contains('show')) el.classList.add('hidden');
      }, prefersReducedMotion() ? 0 : 220);
    }, 2200);
  }

  function fmtTime(sec) {
    const s = Math.max(0, Math.floor(sec || 0));
    return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, '0')}`;
  }

  function fmtSongs(n) {
    const c = Number(n) || 0;
    return c === 1 ? '1 song' : `${c} songs`;
  }

  function esc(str) {
    return String(str || '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
  }

  function isPlaceholderArt(url) {
    const s = String(url || '').trim();
    return !s || s === '/icon-192.png' || s === '/icon-512.png' || s.endsWith('/icon-192.png') || s.endsWith('/icon-512.png');
  }

  function artSrc(track) {
    return track?.artworkUrl && !isPlaceholderArt(track.artworkUrl) ? track.artworkUrl : '/icon-192.png';
  }

  function normArtKey(track) {
    return `${String(track?.title || '').trim().toLowerCase()}|${String(track?.artist || '').trim().toLowerCase()}`;
  }

  function persistKnownArtwork(track, newUrl, newAlbum = '') {
    const url = String(newUrl || '').trim();
    if (!track || isPlaceholderArt(url)) return false;
    const prev = track.artworkUrl || '';
    const matchKey = normArtKey(track);
    let changed = false;

    const patchItem = (item) => {
      if (!item) return;
      if (item.id === track.id || (matchKey.length > 2 && normArtKey(item) === matchKey)) {
        if (item.artworkUrl !== url) {
          item.artworkUrl = url;
          changed = true;
        }
        if (newAlbum && !item.album) {
          item.album = newAlbum;
          changed = true;
        }
      }
    };

    patchItem(track);
    for (const list of [queue, state.liked, state.recent, ...state.playlists.map((p) => p.tracks)]) {
      for (const item of list) patchItem(item);
    }
    if (changed) saveQueueState();

    // Update visible thumbnails immediately without re-rendering whole lists
    if (track.id) {
      try {
        document.querySelectorAll(`.track-row[data-tid="${CSS.escape(String(track.id))}"] img`).forEach((img) => {
          if (img.dataset.artFixed !== url) {
            img.dataset.artFixed = url;
            img.src = url;
          }
        });
      } catch {}
    }

    const active = queue[currentIndex];
    if (active && (active.id === track.id || normArtKey(active) === matchKey)) {
      if (prev !== url || $('npArt').src.includes('/icon-')) {
        $('npArt').src = url;
        $('miniArt').src = url;
        buildFastAmbient(url);
        updateMediaSession(active);
      }
    }
    return true;
  }

  async function fetchArtworkRepair(track) {
    if (!track || !track.title) return '';
    const key = normArtKey(track);
    if (!key || artworkRepairTried.has(key)) return '';
    if (artworkRepairInFlight.has(key)) return artworkRepairInFlight.get(key);
    artworkRepairTried.add(key);

    const p = (async () => {
      try {
        const params = new URLSearchParams({ title: track.title });
        if (track.artist && track.artist !== 'Unknown Artist') params.set('artist', track.artist);
        const res = await fetch(`/api/artwork?${params.toString()}`);
        if (!res.ok) return '';
        const data = await res.json();
        if (data?.artworkUrl && !isPlaceholderArt(data.artworkUrl)) {
          persistKnownArtwork(track, data.artworkUrl, data.album || '');
          return data.artworkUrl;
        }
      } catch {}
      return '';
    })();
    artworkRepairInFlight.set(key, p);
    p.finally(() => artworkRepairInFlight.delete(key));
    return p;
  }

  async function hydrateMissingArtwork(tracks, maxCount = 24) {
    if (!Array.isArray(tracks) || !tracks.length) return;
    const missing = [];
    const seen = new Set();
    for (const t of tracks) {
      if (!t || !t.title || !isPlaceholderArt(t.artworkUrl)) continue;
      const k = normArtKey(t);
      if (artworkRepairTried.has(k) || seen.has(k)) continue;
      seen.add(k);
      missing.push(t);
      if (missing.length >= maxCount) break;
    }
    if (!missing.length) return;
    let cursor = 0;
    const worker = async () => {
      while (cursor < missing.length) {
        const t = missing[cursor++];
        await fetchArtworkRepair(t);
      }
    };
    await Promise.all([worker(), worker(), worker()]);
  }

  // Global capture fallback for any broken cover art (yt3 403/network glitches, etc.)
  document.addEventListener('error', (e) => {
    const img = e.target;
    if (!img || img.tagName !== 'IMG') return;
    const curSrc = img.getAttribute('src') || '';
    if (isPlaceholderArt(curSrc)) return;
    img.src = '/icon-192.png';
    if (img.id === 'npArt' || img.id === 'miniArt') {
      const t = queue[currentIndex];
      if (t) {
        buildFastAmbient('/icon-192.png');
        fetchArtworkRepair(t);
      }
    } else {
      const row = img.closest('.track-row');
      if (row) {
        const tid = row.dataset.tid;
        const container = row.parentElement;
        const meta = container && listHandlers.get(container);
        const t = meta?.tracks?.find((x) => String(x.id) === String(tid));
        if (t) fetchArtworkRepair(t);
      }
    }
  }, true);

  function setBuffering(active) {
    isBuffering = Boolean(active);
    npPlayBtn.classList.toggle('loading', isBuffering);
    miniPlayBtn.classList.toggle('loading', isBuffering);
  }

  function setStatusError(msg) {
    const el = $('npStatus');
    el.textContent = msg;
    el.classList.remove('hidden');
  }
  function clearStatus() {
    const el = $('npStatus');
    el.textContent = '';
    el.classList.add('hidden');
  }

  function setScrubberPercent(pct) {
    const ratio = Math.min(1, Math.max(0, pct / 100));
    scrubberFill.style.transform = `scaleX(${ratio})`;
    if (scrubberGlow) scrubberGlow.style.transform = `scaleX(${ratio})`;
    if (scrubberThumb) {
      const trackW = scrubberTrack.clientWidth || 1;
      const thumbScale = scrubberWrap.classList.contains('dragging') ? 1 : 0;
      scrubberThumb.style.transform = `translate3d(${ratio * trackW}px, 0, 0) scale(${thumbScale})`;
    }
    scrubberWrap.setAttribute('aria-valuenow', String(Math.round(ratio * 100)));
  }

  function updateThemeColor(color) {
    const meta = $('themeColorMeta');
    if (meta && color) meta.setAttribute('content', color);
  }

  function applyAmbientState({ dataUrl, topColor, bottomColor, fallbackUrl }) {
    currentTopColor = topColor || '#1c1824';
    currentBottomColor = bottomColor || '#12101a';
    currentAmbientUrl = dataUrl || '';

    document.documentElement.style.setProperty('--np-top-color', currentTopColor);
    document.documentElement.style.setProperty('--np-bottom-color', currentBottomColor);

    const incoming = activeAmbientSlot === 'A' ? npAmbientB : npAmbient;
    const outgoing = activeAmbientSlot === 'A' ? npAmbient : npAmbientB;
    activeAmbientSlot = activeAmbientSlot === 'A' ? 'B' : 'A';

    if (dataUrl) {
      incoming.classList.remove('css-fallback');
      incoming.style.backgroundImage = `url("${dataUrl}")`;
      incoming.classList.add('is-active');
      outgoing.classList.remove('is-active');
      if (!npSheet.classList.contains('hidden')) {
        document.documentElement.style.backgroundImage = `url("${dataUrl}")`;
        document.body.style.backgroundImage = `url("${dataUrl}")`;
        updateThemeColor(currentTopColor);
      }
    } else {
      incoming.classList.add('css-fallback');
      incoming.style.backgroundImage = fallbackUrl && !isPlaceholderArt(fallbackUrl)
        ? `url("${fallbackUrl}")`
        : `linear-gradient(180deg, ${currentTopColor} 0%, ${currentBottomColor} 100%)`;
      incoming.classList.add('is-active');
      outgoing.classList.remove('is-active');
      if (!npSheet.classList.contains('hidden')) {
        document.documentElement.style.backgroundImage = `linear-gradient(180deg, ${currentTopColor} 0%, ${currentBottomColor} 100%)`;
        document.body.style.backgroundImage = `linear-gradient(180deg, ${currentTopColor} 0%, ${currentBottomColor} 100%)`;
        updateThemeColor(currentTopColor);
      }
    }
  }

  function buildFastAmbient(srcUrl) {
    // Never blur the bright pink Zylo placeholder icon into a red backdrop!
    if (isPlaceholderArt(srcUrl)) {
      applyAmbientState({ dataUrl: '', topColor: '#1f1c29', bottomColor: '#0e0d14' });
      return;
    }
    if (ambientCache.has(srcUrl)) {
      applyAmbientState(ambientCache.get(srcUrl));
      return;
    }

    const probe = new Image();
    probe.crossOrigin = 'anonymous';
    probe.referrerPolicy = 'no-referrer';
    probe.onload = () => {
      try {
        const makeCanvas = (w, h) => {
          const c = document.createElement('canvas');
          c.width = w;
          c.height = h;
          return c;
        };
        const c1 = makeCanvas(32, 32);
        c1.getContext('2d').drawImage(probe, 0, 0, 32, 32);
        const c2 = makeCanvas(8, 8);
        c2.getContext('2d').drawImage(c1, 0, 0, 8, 8);
        const c3 = makeCanvas(24, 24);
        const ctx3 = c3.getContext('2d');
        ctx3.drawImage(c2, 0, 0, 24, 24);

        const img = ctx3.getImageData(0, 0, 24, 24);
        const d = img.data;
        let tr = 0, tg = 0, tb = 0, tn = 0;
        let br = 0, bg = 0, bb = 0, bn = 0;
        for (let y = 0; y < 24; y++) {
          const scrim = y < 5 ? 0.86 + (y / 5) * 0.14 : y > 14 ? 1 - ((y - 14) / 9) * 0.32 : 1;
          for (let x = 0; x < 24; x++) {
            const i = (y * 24 + x) * 4;
            const avg = (d[i] + d[i + 1] + d[i + 2]) / 3;
            const mult = 0.44 * scrim;
            const r = Math.min(255, Math.max(0, Math.round((avg + (d[i] - avg) * 1.45) * mult)));
            const g = Math.min(255, Math.max(0, Math.round((avg + (d[i + 1] - avg) * 1.45) * mult)));
            const b = Math.min(255, Math.max(0, Math.round((avg + (d[i + 2] - avg) * 1.45) * mult)));
            d[i] = r; d[i + 1] = g; d[i + 2] = b;
            if (y < 5) { tr += r; tg += g; tb += b; tn += 1; }
            if (y >= 20) { br += r; bg += g; bb += b; bn += 1; }
          }
        }
        ctx3.putImageData(img, 0, 0);

        const result = {
          dataUrl: c3.toDataURL('image/jpeg', 0.8),
          topColor: `rgb(${Math.round(tr / tn)}, ${Math.round(tg / tn)}, ${Math.round(tb / tn)})`,
          bottomColor: `rgb(${Math.round(br / bn)}, ${Math.round(bg / bn)}, ${Math.round(bb / bn)})`,
        };
        if (ambientCache.size > 24) {
          const first = ambientCache.keys().next().value;
          if (first) ambientCache.delete(first);
        }
        ambientCache.set(srcUrl, result);
        if (artSrc(queue[currentIndex]) === srcUrl) applyAmbientState(result);
      } catch {
        applyAmbientState({ fallbackUrl: srcUrl, topColor: '#1e1928', bottomColor: '#12101a' });
      }
    };
    probe.onerror = () => {
      applyAmbientState({ fallbackUrl: '', topColor: '#1f1c29', bottomColor: '#0e0d14' });
    };
    probe.src = srcUrl;
  }

  function isLiked(track) {
    return Boolean(track && state.liked.some((t) => t.id === track.id));
  }

  function baseTitleKey(raw) {
    return String(raw || '')
      .toLowerCase()
      .replace(/\s*\([^)]*\)/g, ' ')
      .replace(/\s*\[[^\]]*\]/g, ' ')
      .replace(/\s*-\s*(?:from|ost|slowed|reverb|lofi|lo-fi|remix|acoustic|reprise|unplugged|live|version|instrumental|karaoke|cover|8d|sped up|nightcore|radio edit|edit|extended|original|male|female|sad|duet).*$/i, '')
      .replace(/\s+(?:feat|ft)\.?\s+.*$/i, '')
      .replace(/[^a-z0-9\u0900-\u097F]+/gi, ' ')
      .trim();
  }

  function extractArtistNames(artistStr) {
    return String(artistStr || '')
      .split(/\s*(?:,|&|\bfeat\.?\b|\bft\.?\b|\bx\b|\band\b)\s*/i)
      .map((s) => s.trim())
      .filter((s) => s.length >= 2 && s.toLowerCase() !== 'unknown artist')
      .slice(0, 3);
  }

  function bumpArtistTaste(track, delta = 1) {
    if (!track?.artist) return;
    if (!state.taste || typeof state.taste !== 'object') state.taste = { artists: {}, skips: [] };
    if (!state.taste.artists || typeof state.taste.artists !== 'object') state.taste.artists = {};
    for (const a of extractArtistNames(track.artist)) {
      const prev = Number(state.taste.artists[a]) || 0;
      const next = Math.max(-10, Math.min(200, prev + delta));
      if (next === 0) delete state.taste.artists[a];
      else state.taste.artists[a] = next;
      // If user explicitly plays/likes a previously skipped artist, un-ban them
      if (delta > 0 && Array.isArray(state.taste.skipArtists)) {
        const lower = a.toLowerCase();
        state.taste.skipArtists = state.taste.skipArtists.filter((x) => x.toLowerCase() !== lower);
      }
    }
    // Keep profile compact (top 45 entries by magnitude)
    const keys = Object.keys(state.taste.artists);
    if (keys.length > 45) {
      keys.sort((a, b) => Math.abs(state.taste.artists[b]) - Math.abs(state.taste.artists[a]));
      const trimmed = {};
      for (const k of keys.slice(0, 45)) trimmed[k] = state.taste.artists[k];
      state.taste.artists = trimmed;
    }
    saveState();
  }

  function recordEarlySkip(track) {
    if (!track) return;
    bumpArtistTaste(track, -2);
    const bk = baseTitleKey(track.title);
    if (bk) {
      state.taste.skips = [bk, ...(state.taste.skips || []).filter((x) => x !== bk)].slice(0, 25);
    }
    const primary = extractArtistNames(track.artist)[0];
    if (primary) {
      const cur = Array.isArray(state.taste.skipArtists) ? state.taste.skipArtists : [];
      state.taste.skipArtists = [primary, ...cur.filter((x) => x.toLowerCase() !== primary.toLowerCase())].slice(0, 8);
    }
    saveState();
  }

  function getTopTasteArtists(limit = 5, excludeArtist = '') {
    const scores = new Map();
    const addScore = (artistStr, pts) => {
      for (const a of extractArtistNames(artistStr)) {
        const key = a.toLowerCase();
        const prev = scores.get(key) || { name: a, score: 0 };
        prev.score += pts;
        scores.set(key, prev);
      }
    };
    // Seed from learned taste scores
    for (const [name, pts] of Object.entries(state.taste?.artists || {})) {
      if (Number(pts) > 0) addScore(name, Number(pts));
    }
    // Also immediately reflect existing Liked Songs & Recent history from day 1
    for (const t of state.liked.slice(0, 40)) addScore(t.artist, 3);
    for (const t of state.recent.slice(0, 25)) addScore(t.artist, 1);

    const exLower = extractArtistNames(excludeArtist)[0]?.toLowerCase() || '';
    return Array.from(scores.values())
      .filter((x) => x.score > 0 && x.name.toLowerCase() !== exLower)
      .sort((a, b) => b.score - a.score)
      .slice(0, limit)
      .map((x) => x.name);
  }

  function toggleLike(track) {
    if (!track) return;
    const nowLiked = !isLiked(track);
    if (!nowLiked) {
      state.liked = state.liked.filter((t) => t.id !== track.id);
      bumpArtistTaste(track, -2);
      toast('Removed from Liked Songs');
    } else {
      state.liked.unshift(track);
      bumpArtistTaste(track, 6);
      toast('Added to Liked Songs');
    }
    saveState();
    syncLikeButton();
    if (nowLiked && !prefersReducedMotion()) {
      const btn = $('npLikeBtn');
      btn.classList.remove('heart-pop');
      void btn.offsetWidth;
      btn.classList.add('heart-pop');
      setTimeout(() => btn.classList.remove('heart-pop'), 350);
    }
    renderLibraryCounts();
  }

  function recordRecent(track) {
    if (!track) return;
    state.recent = [track, ...state.recent.filter((t) => t.id !== track.id)].slice(0, 40);
    bumpArtistTaste(track, 2);
    saveState();
    renderJumpBack();
    renderLibraryCounts();
  }

  // ---------------------------------------------------------------------------
  // Audio Engine + Native Safari HLS + RAM-Only 2-Song Pre-Resolution
  // ---------------------------------------------------------------------------

  function destroyHls() {
    if (hlsInstance) {
      try { hlsInstance.destroy(); } catch {}
      hlsInstance = null;
    }
  }

  function getFreshCachedStream(track) {
    if (!track) return null;
    const cached = preloadCache.get(track.id);
    if (!cached || cached.quality !== state.settings.quality) return null;
    const ttl = cached.source === 'soundcloud' ? PRELOAD_TTL_SC_MS : PRELOAD_TTL_SAAVN_MS;
    if (!cached.resolvedAt || Date.now() - cached.resolvedAt > ttl) {
      preloadCache.delete(track.id);
      return null;
    }
    return cached;
  }

  async function resolveStream(track, { fresh = false } = {}) {
    if (!fresh) {
      const cached = getFreshCachedStream(track);
      if (cached) return cached;
    }

    const params = new URLSearchParams({
      id: track.id || '',
      title: track.title || '',
      artist: track.artist || '',
      album: track.album || '',
      duration: String(track.duration || 0),
      quality: state.settings.quality,
    });
    if (fresh) params.set('fresh', '1');
    const res = await fetch(`/api/stream?${params.toString()}`);
    if (!res.ok) throw new Error('Stream unavailable');
    const data = await res.json();
    if (data.artworkUrl && isPlaceholderArt(track.artworkUrl)) {
      persistKnownArtwork(track, data.artworkUrl, data.album || '');
    }
    const enriched = { ...data, quality: state.settings.quality, resolvedAt: Date.now() };
    preloadCache.set(track.id, enriched);
    return enriched;
  }

  const artworkImgCache = new Map();
  let artFlipGen = 0;
  let activeArtAnim = null;
  let lastTrackDirection = 1;
  let lastDisplayedArtSrc = '';
  let lastDisplayedTrackId = '';

  function preloadImageUrl(url) {
    if (!url || artworkImgCache.has(url)) return;
    const img = new Image();
    img.referrerPolicy = 'no-referrer';
    img.decoding = 'async';
    img.onload = () => artworkImgCache.set(url, true);
    img.src = url;
  }

  function preloadAdjacentArtwork() {
    if (!queue.length) return;
    const nextIdx = currentIndex + 1 < queue.length ? currentIndex + 1 : -1;
    const prevIdx = currentIndex - 1 >= 0 ? currentIndex - 1 : -1;
    if (nextIdx >= 0) preloadImageUrl(artSrc(queue[nextIdx]));
    if (prevIdx >= 0) preloadImageUrl(artSrc(queue[prevIdx]));
    if (currentIndex + 2 < queue.length) preloadImageUrl(artSrc(queue[currentIndex + 2]));
  }

  function swapImgWhenReady(imgEl, nextSrc, gen, onSwapped) {
    if (!nextSrc || isPlaceholderArt(nextSrc)) {
      if (onSwapped) onSwapped();
      return;
    }
    if (artworkImgCache.get(nextSrc)) {
      imgEl.src = nextSrc;
      lastDisplayedArtSrc = nextSrc;
      if (onSwapped) onSwapped();
      return;
    }
    // Keep showing previous artwork — NEVER flash grey music-note placeholder!
    const loader = new Image();
    loader.referrerPolicy = 'no-referrer';
    loader.decoding = 'async';
    loader.onload = () => {
      artworkImgCache.set(nextSrc, true);
      if (gen !== artFlipGen) return;
      imgEl.src = nextSrc;
      lastDisplayedArtSrc = nextSrc;
      if (onSwapped) onSwapped();
    };
    loader.src = nextSrc;
  }

  function animateArtworkFlip(track, newArt, direction = 1) {
    const npArt = $('npArt');
    const npText = document.querySelector('#nowPlayingSheet .np-text');
    if (!npArt) return;

    const gen = ++artFlipGen;
    if (activeArtAnim) {
      try { activeArtAnim.cancel(); } catch {}
      activeArtAnim = null;
    }
    // Always clear any lingering forward-filled animation so artwork can NEVER stay shrunk!
    if (typeof npArt.getAnimations === 'function') {
      try { npArt.getAnimations().forEach((a) => a.cancel()); } catch {}
    }
    npArt.style.transform = '';
    npArt.style.boxShadow = '';
    npArt.style.opacity = '';

    const isSame = track.id === lastDisplayedTrackId && newArt === lastDisplayedArtSrc;
    lastDisplayedTrackId = track.id;

    // Respect iOS Reduce Motion or hidden/initial load
    if (isSame || prefersReducedMotion() || document.visibilityState === 'hidden' || npSheet.classList.contains('hidden') || !lastDisplayedArtSrc) {
      swapImgWhenReady(npArt, newArt, gen);
      $('npTitle').textContent = track.title;
      $('npArtist').textContent = track.artist;
      npText?.classList.remove('is-switching');
      return;
    }

    const isLand = window.matchMedia && window.matchMedia('(orientation: landscape) and (min-width: 560px), (min-width: 900px)').matches;
    npText?.classList.add('is-switching');

    // LANDSCAPE: Keep the full-bleed poster strictly edge-to-edge (NEVER shrink below 1.0!)
    // Use a silky GPU opacity + gentle inward settle (1.05 -> 1.0) so no hard edges ever appear.
    if (isLand) {
      const landOut = npArt.animate(
        [
          { opacity: 1, transform: 'translateZ(0) scale(1)' },
          { opacity: 0.35, transform: 'translateZ(0) scale(1.03)' },
        ],
        { duration: 150, easing: 'ease-in', fill: 'none' },
      );
      activeArtAnim = landOut;
      landOut.onfinish = () => {
        if (gen !== artFlipGen) return;
        swapImgWhenReady(npArt, newArt, gen);
        $('npTitle').textContent = track.title;
        $('npArtist').textContent = track.artist;
        npText?.classList.remove('is-switching');
        const landIn = npArt.animate(
          [
            { opacity: 0.35, transform: 'translateZ(0) scale(1.05)' },
            { opacity: 1, transform: 'translateZ(0) scale(1)' },
          ],
          { duration: 300, easing: 'cubic-bezier(0.22, 1, 0.36, 1)', fill: 'none' },
        );
        activeArtAnim = landIn;
        landIn.onfinish = () => {
          if (gen === artFlipGen) {
            activeArtAnim = null;
            npArt.style.transform = '';
            npArt.style.opacity = '';
          }
        };
      };
      return;
    }

    // PORTRAIT: Full 3-stage Apple Music 3D card-flip (always ends at clean scale(1.0)!)
    const dir = direction < 0 ? -1 : 1;
    const outAngle = 90 * dir;
    const inAngle = -90 * dir;
    const restingShadow = '0 26px 56px rgba(0, 0, 0, 0.52)';
    const shrunkShadow = '0 10px 24px rgba(0, 0, 0, 0.28)';

    // Stage 1 (0–150ms): Shrink anticipation 1.0 -> 0.85
    const a1 = npArt.animate(
      [
        { transform: 'scale(1) rotateY(0deg)', boxShadow: restingShadow },
        { transform: 'scale(0.85) rotateY(0deg)', boxShadow: shrunkShadow },
      ],
      { duration: 150, easing: 'ease-in-out', fill: 'none' },
    );
    activeArtAnim = a1;

    a1.onfinish = () => {
      if (gen !== artFlipGen) return;
      // Stage 2a (150–330ms): 3D rotate 0 -> +-90deg (edge-on)
      const a2 = npArt.animate(
        [
          { transform: 'scale(0.85) rotateY(0deg)', boxShadow: shrunkShadow },
          { transform: `scale(0.85) rotateY(${outAngle}deg)`, boxShadow: shrunkShadow },
        ],
        { duration: 180, easing: 'ease-in', fill: 'none' },
      );
      activeArtAnim = a2;

      a2.onfinish = () => {
        if (gen !== artFlipGen) return;
        // Exact edge-on midpoint: swap cover (only if loaded, else retain old cover!) + text
        swapImgWhenReady(npArt, newArt, gen);
        $('npTitle').textContent = track.title;
        $('npArtist').textContent = track.artist;
        npText?.classList.remove('is-switching');

        // Stage 2b (330–530ms): Rotate -+90deg -> 0deg (single continuous direction, never mirrored)
        const a3 = npArt.animate(
          [
            { transform: `scale(0.85) rotateY(${inAngle}deg)`, boxShadow: shrunkShadow },
            { transform: 'scale(0.85) rotateY(0deg)', boxShadow: shrunkShadow },
          ],
          { duration: 200, easing: 'ease-out', fill: 'none' },
        );
        activeArtAnim = a3;

        a3.onfinish = () => {
          if (gen !== artFlipGen) return;
          // Stage 3 (530–750ms): Gentle spring settle 0.85 -> 1.0
          const a4 = npArt.animate(
            [
              { transform: 'scale(0.85) rotateY(0deg)', boxShadow: shrunkShadow },
              { transform: 'scale(1) rotateY(0deg)', boxShadow: restingShadow },
            ],
            { duration: 220, easing: 'cubic-bezier(0.34, 1.32, 0.64, 1)', fill: 'none' },
          );
          activeArtAnim = a4;
          a4.onfinish = () => {
            if (gen === artFlipGen) {
              activeArtAnim = null;
              npArt.style.transform = '';
              npArt.style.boxShadow = '';
            }
          };
        };
      };
    };
  }

  function syncTrackChrome(track, { deferHeavy = false, direction = null } = {}) {
    if (!track) return;
    const art = artSrc(track);
    const dir = direction != null ? direction : lastTrackDirection;
    $('miniPlayer').classList.remove('hidden');
    if (art && !isPlaceholderArt(art)) {
      if (artworkImgCache.get(art)) {
        $('miniArt').src = art;
      } else {
        const ml = new Image();
        ml.referrerPolicy = 'no-referrer';
        ml.onload = () => {
          artworkImgCache.set(art, true);
          if (queue[currentIndex]?.id === track.id) $('miniArt').src = art;
        };
        ml.src = art;
      }
    }
    $('miniTitle').textContent = track.title;
    $('miniArtist').textContent = track.artist;

    animateArtworkFlip(track, art, dir);

    setScrubberPercent(0);
    miniProgress.style.transform = 'scaleX(0)';
    $('npCurrentTime').textContent = '0:00';
    $('npRemainingTime').textContent = track.duration ? `-${fmtTime(track.duration)}` : '-0:00';
    syncLikeButton();

    if (deferHeavy) {
      uiDirtyOnResume = true;
      queueDirty = true;
      return;
    }
    uiDirtyOnResume = false;
    buildFastAmbient(art);
    preloadAdjacentArtwork();
    if (isPlaceholderArt(track.artworkUrl)) fetchArtworkRepair(track);
    if (npView === 'queue') renderQueue();
    else queueDirty = true;
    fetchLyrics(track);
  }

  function attachStreamSource(stream, { callLoad = false } = {}) {
    destroyHls();
    const isHls = Boolean(stream.isHls || String(stream.url).includes('.m3u8'));
    if (isHls && !audio.canPlayType('application/vnd.apple.mpegurl') && window.Hls && window.Hls.isSupported()) {
      hlsInstance = new window.Hls({ maxBufferLength: 30 });
      hlsInstance.loadSource(stream.url);
      hlsInstance.attachMedia(audio);
    } else {
      audio.src = stream.url;
      if (callLoad) audio.load();
    }
  }

  function clearResumeWatchdog() {
    if (resumeWatchdogTimer) {
      clearTimeout(resumeWatchdogTimer);
      resumeWatchdogTimer = 0;
    }
  }

  async function recoverStreamAtPosition(posSec = 0) {
    const track = queue[currentIndex];
    if (!track || recoveringStream) return;
    recoveringStream = true;
    const gen = ++loadGen;
    clearResumeWatchdog();
    setBuffering(true);
    setPlayIconState(true);
    clearStatus();

    try {
      const fresh = await resolveStream(track, { fresh: true });
      if (gen !== loadGen) return;
      if (fresh.artworkUrl && isPlaceholderArt(track.artworkUrl)) {
        persistKnownArtwork(track, fresh.artworkUrl, fresh.album || '');
      }
      const targetPos = Math.max(0, Number(posSec) || 0);
      attachStreamSource(fresh, { callLoad: true });

      if (targetPos > 1) {
        await new Promise((resolve) => {
          const onReady = () => {
            audio.removeEventListener('loadedmetadata', onReady);
            clearTimeout(fallbackT);
            try { audio.currentTime = targetPos; } catch {}
            resolve();
          };
          const fallbackT = setTimeout(onReady, 2200);
          audio.addEventListener('loadedmetadata', onReady, { once: true });
        });
      }
      if (gen !== loadGen) return;
      await audio.play();
      pausedAt = 0;
      setBuffering(false);
      clearStatus();
      syncMediaPosition();
    } catch {
      if (gen !== loadGen) return;
      setBuffering(false);
      setPlayIconState(false);
      setStatusError("Couldn't resume this track. Tap Play to retry.");
    } finally {
      recoveringStream = false;
    }
  }

  function fisherYatesShuffle(arr) {
    const out = arr.slice();
    for (let i = out.length - 1; i > 0; i--) {
      const j = Math.floor(Math.random() * (i + 1));
      const tmp = out[i];
      out[i] = out[j];
      out[j] = tmp;
    }
    return out;
  }

  function syncShuffleButtons() {
    $('npShuffleBtn')?.classList.toggle('active', shuffle);
    $('npQueueShuffleBtn')?.classList.toggle('active', shuffle);
  }

  async function shufflePlayQueue(tracks) {
    if (!tracks?.length) return;
    unshuffledQueue = tracks.slice();
    shuffle = true;
    state.settings.shuffle = true;
    queue = fisherYatesShuffle(tracks);
    currentIndex = 0;
    syncShuffleButtons();
    saveQueueState();
    toast(`Shuffling ${fmtSongs(queue.length)}`);
    await loadCurrentTrack({ autoplay: true });
    maybeEnsureAutoplay();
  }

  function toggleShuffle() {
    const curTrack = queue[currentIndex] || null;
    shuffle = !shuffle;
    state.settings.shuffle = shuffle;
    if (shuffle) {
      if (queue.length > 1) {
        unshuffledQueue = queue.slice();
        const rest = queue.filter((_, i) => i !== currentIndex);
        const shuffledRest = fisherYatesShuffle(rest);
        if (curTrack) {
          queue = [curTrack, ...shuffledRest];
          currentIndex = 0;
        } else {
          queue = shuffledRest;
        }
      }
      toast('Shuffle On');
    } else {
      if (unshuffledQueue.length) {
        const restored = unshuffledQueue.slice();
        const idx = curTrack ? restored.findIndex((t) => t.id === curTrack.id) : 0;
        queue = restored;
        currentIndex = idx >= 0 ? idx : 0;
        unshuffledQueue = [];
      }
      toast('Shuffle Off');
    }
    syncShuffleButtons();
    saveQueueState();
    if (npView === 'queue') renderQueue();
    else queueDirty = true;
    schedulePreloadNext2();
  }

  async function playQueue(tracks, index = 0) {
    if (!tracks.length) return;
    const safeIdx = Math.max(0, Math.min(index, tracks.length - 1));
    unshuffledQueue = tracks.slice();
    if (shuffle && tracks.length > 1) {
      const first = tracks[safeIdx];
      const rest = tracks.filter((_, i) => i !== safeIdx);
      queue = [first, ...fisherYatesShuffle(rest)];
      currentIndex = 0;
    } else {
      queue = tracks.slice();
      currentIndex = safeIdx;
    }
    syncShuffleButtons();
    saveQueueState();
    await loadCurrentTrack({ autoplay: true });
    maybeEnsureAutoplay();
  }

  async function playFromSearch(track) {
    if (!track) return;
    // Do NOT queue all search results (they often share the same song title like "Safar")!
    // Play only the tapped track and immediately fill Up Next with matching-vibe Smart Play songs.
    unshuffledQueue = [];
    queue = [track];
    currentIndex = 0;
    autoplayLastSeedId = '';
    saveQueueState();
    await loadCurrentTrack({ autoplay: true });
    maybeEnsureAutoplay({ force: true, showToast: true });
  }

  async function loadCurrentTrack({ autoplay = true, fromEnded = false } = {}) {
    const track = queue[currentIndex];
    if (!track) return;
    const gen = ++loadGen;
    cancelAutoMix();
    clearResumeWatchdog();
    retriedTrackId = '';
    tasteBoostedTrackId = '';
    lastKnownPos = 0;
    pausedAt = 0;
    saveQueueState();

    const isHidden = document.visibilityState === 'hidden';
    syncTrackChrome(track, { deferHeavy: isHidden });
    clearStatus();
    setBuffering(true);
    updateMediaSession(track);
    if (queue.length - 1 - currentIndex <= 6) {
      maybeEnsureAutoplay();
    }

    // Grab cached stream SYNCHRONOUSLY before any await so iOS lock-screen `ended`
    // swaps src + calls play() in the exact same tick without dropping AVAudioSession!
    const cachedStream = getFreshCachedStream(track);

    if (cachedStream) {
      try {
        if (cachedStream.artworkUrl && isPlaceholderArt(track.artworkUrl)) {
          persistKnownArtwork(track, cachedStream.artworkUrl, cachedStream.album || '');
        }
        // Do NOT call audio.pause() when advancing from `ended` — keep iOS audio session hot!
        attachStreamSource(cachedStream, { callLoad: !fromEnded });
        if (autoplay) {
          setPlayIconState(true);
          const playPromise = audio.play();
          if (playPromise && typeof playPromise.then === 'function') {
            await playPromise;
          }
          if (gen !== loadGen) return;
          recordRecent(track);
        } else {
          if (!fromEnded) try { audio.pause(); } catch {}
          setPlayIconState(false);
        }
        setBuffering(false);
        clearStatus();
        syncMediaPosition();
        schedulePreloadNext2();
        syncPlayButtons();
        return;
      } catch {
        // Cached URL expired/failed — fall through silently to fresh fetch!
        preloadCache.delete(track.id);
      }
    }

    // Only pause on explicit foreground track switch (never on background `ended` auto-advance!)
    if (!fromEnded && !isHidden) {
      try { audio.pause(); } catch {}
      destroyHls();
    }

    try {
      const stream = await resolveStream(track, { fresh: true });
      if (gen !== loadGen) return;
      if (stream.artworkUrl && isPlaceholderArt(track.artworkUrl)) {
        persistKnownArtwork(track, stream.artworkUrl, stream.album || '');
      }
      attachStreamSource(stream, { callLoad: !fromEnded });
      updateMediaSession(track);
      if (autoplay) {
        setPlayIconState(true);
        await audio.play();
        if (gen !== loadGen) return;
        recordRecent(track);
      } else {
        setPlayIconState(false);
      }
      setBuffering(false);
      clearStatus();
      syncMediaPosition();
      schedulePreloadNext2();
    } catch {
      if (gen !== loadGen) return;
      setBuffering(false);
      setPlayIconState(false);
      setStatusError("Couldn't play this track. Tap Next to skip.");
    }
    syncPlayButtons();
  }

  function getUpcomingTracks(count = 2) {
    if (!queue.length || currentIndex < 0 || repeat === 'one') return [];
    const out = [];
    for (let i = 1; i <= count; i++) {
      let idx = currentIndex + i;
      if (idx < queue.length) out.push(queue[idx]);
      else if (repeat === 'all' && queue.length > 1) {
        idx = idx % queue.length;
        if (idx !== currentIndex) out.push(queue[idx]);
      }
    }
    return out;
  }

  const preloadFailCooldown = new Map();
  const warmedByteIds = new Set();

  function warmStreamHeaderBytes(trackId, stream) {
    if (!trackId || !stream?.url || stream.isHls || warmedByteIds.has(trackId)) return;
    if (!String(stream.url).startsWith('/api/audio-proxy')) return;
    warmedByteIds.add(trackId);
    if (warmedByteIds.size > 12) {
      const oldest = warmedByteIds.values().next().value;
      warmedByteIds.delete(oldest);
    }
    fetch(stream.url, { headers: { Range: 'bytes=0-131071' }, priority: 'low' })
      .then((res) => res.arrayBuffer())
      .catch(() => { warmedByteIds.delete(trackId); });
  }

  async function schedulePreloadNext2() {
    if (!state.settings.preload) return;
    const upcoming = getUpcomingTracks(2);
    const keepIds = new Set([queue[currentIndex]?.id, ...upcoming.map((t) => t.id)]);
    for (const key of preloadCache.keys()) {
      if (!keepIds.has(key)) preloadCache.delete(key);
    }

    const now = Date.now();
    for (let i = 0; i < upcoming.length; i++) {
      const t = upcoming[i];
      if (!t) continue;
      const existing = getFreshCachedStream(t);
      if (existing) {
        if (i === 0) warmStreamHeaderBytes(t.id, existing);
        continue;
      }
      if (preloadInFlight.has(t.id)) continue;
      if ((preloadFailCooldown.get(t.id) || 0) > now) continue;
      preloadInFlight.add(t.id);
      if (document.visibilityState === 'visible') {
        if (npView === 'queue') renderQueue();
        else queueDirty = true;
      }
      try {
        const resolved = await resolveStream(t);
        preloadFailCooldown.delete(t.id);
        if (i === 0 && resolved) warmStreamHeaderBytes(t.id, resolved);
      } catch {
        preloadFailCooldown.set(t.id, Date.now() + 20000);
      } finally {
        preloadInFlight.delete(t.id);
        if (document.visibilityState === 'visible') {
          if (npView === 'queue') renderQueue();
          else queueDirty = true;
        }
      }
    }
  }

  async function maybeEnsureAutoplay({ force = false, showToast = false, seedOverride = null, fromSkip = false } = {}) {
    if (!queue.length || autoplayInFlight) return;
    if (!force && !state.settings.autoplay) return;
    const remaining = queue.length - 1 - currentIndex;
    if (!force && remaining > 6) return;

    // Rotate seed organically on long sessions so suggestions NEVER freeze or repeat!
    const pickSeed = () => {
      if (seedOverride) return seedOverride;
      if (remaining > 2) return queue[queue.length - 1];
      const cur = queue[currentIndex];
      if (cur && cur.id !== autoplayLastSeedId) return cur;
      if (state.liked.length && Math.random() < 0.35) {
        return state.liked[Math.floor(Math.random() * Math.min(state.liked.length, 15))];
      }
      return queue[queue.length - 1] || cur;
    };
    const seed = pickSeed();
    if (!seed) return;
    if (!force && seed.id === autoplayLastSeedId && remaining > 2) return;

    autoplayInFlight = true;
    autoplayLastSeedId = seed.id;
    try {
      const topArtists = getTopTasteArtists(5, seed.artist);
      const excludeTitles = [
        ...queue.slice(-30).map((t) => baseTitleKey(t.title)),
        ...(state.taste?.skips || []).slice(0, 15),
      ].filter(Boolean);
      const uniqueExTitles = [...new Set(excludeTitles)].slice(0, 32);
      const excludeIds = queue.slice(-55).map((t) => t.id).filter(Boolean);
      const skipArtists = (state.taste?.skipArtists || []).slice(0, 8);

      const params = new URLSearchParams({
        artist: seed.artist || '',
        title: seed.title || '',
        limit: '14',
      });
      if (topArtists.length) params.set('topArtists', topArtists.join('|'));
      if (uniqueExTitles.length) params.set('excludeTitles', uniqueExTitles.join('|'));
      if (excludeIds.length) params.set('excludeIds', excludeIds.join(','));
      if (skipArtists.length) params.set('excludeArtists', skipArtists.join('|'));

      const res = await fetch(`/api/related?${params.toString()}`);
      const data = await res.json();
      const existingIds = new Set(queue.map((t) => t.id));
      const existingTitles = new Set(queue.map((t) => baseTitleKey(t.title)).filter(Boolean));
      let added = 0;
      for (const t of (data.tracks || [])) {
        const bk = baseTitleKey(t.title);
        if (!t.id || existingIds.has(t.id) || (bk && existingTitles.has(bk))) continue;
        queue.push(t);
        existingIds.add(t.id);
        if (bk) existingTitles.add(bk);
        added += 1;
        if (added >= 12) break;
      }
      if (added > 0) {
        saveQueueState();
        if (npView === 'queue' && document.visibilityState === 'visible') renderQueue();
        else queueDirty = true;
        schedulePreloadNext2();
        if (showToast) toast(`Smart Play • ${added} similar songs queued`);
        else if (fromSkip && Date.now() - lastSkipAdaptToastAt > 5000) {
          lastSkipAdaptToastAt = Date.now();
          toast('Adjusted suggestions to your vibe');
        }
      } else {
        // Never stay permanently stuck on a seed that returned 0 new tracks
        autoplayLastSeedId = '';
      }
    } catch {
      autoplayLastSeedId = '';
    } finally {
      autoplayInFlight = false;
    }
  }

  function adaptQueueOnSkip(skippedTrack) {
    if (!skippedTrack) return;
    recordEarlySkip(skippedTrack);
    if (!state.settings.autoplay) return;
    const skippedPrimary = extractArtistNames(skippedTrack.artist)[0]?.toLowerCase() || '';
    const likedIds = new Set(state.liked.map((t) => t.id));
    let removed = 0;
    if (skippedPrimary && skippedPrimary.length >= 2) {
      for (let i = queue.length - 1; i > currentIndex; i--) {
        const t = queue[i];
        if (!t || likedIds.has(t.id)) continue;
        const p = extractArtistNames(t.artist)[0]?.toLowerCase() || '';
        if (p === skippedPrimary) {
          queue.splice(i, 1);
          removed += 1;
        }
      }
    }
    if (removed > 0 || queue.length - 1 - currentIndex <= 8) {
      autoplayLastSeedId = '';
      const nextSeed = queue[currentIndex + 1] || state.liked[0] || state.recent[0] || null;
      saveQueueState();
      if (npView === 'queue') renderQueue();
      else queueDirty = true;
      maybeEnsureAutoplay({ force: true, seedOverride: nextSeed, fromSkip: true });
    }
  }

  // ---------------------------------------------------------------------------
  // Foreground Dual-Audio Equal-Power AutoMix Blend (Apple Music–style)
  // NOTE: On locked/hidden iOS Safari screens, WebKit suspends secondary <audio>,
  // so we automatically fall back to our rock-solid single-deck gapless swap.
  // ---------------------------------------------------------------------------
  let mixStandbyAudio = $('audioPlayerStandby') || null;
  let mixStandbyBound = false;
  let mixPreparedTrackId = '';
  let isCrossfading = false;
  let mixTimer = 0;
  let naturalEndCleanupTimer = 0;
  const MIX_PREP_WINDOW_SEC = 14;
  const MIX_DURATION_SEC = 5.5;

  function ensureStandbyBound() {
    if (!mixStandbyAudio) {
      mixStandbyAudio = $('audioPlayerStandby') || new Audio();
      mixStandbyAudio.playsInline = true;
      mixStandbyAudio.preload = 'auto';
      mixStandbyAudio.setAttribute('playsinline', '');
      mixStandbyAudio.setAttribute('webkit-playsinline', '');
    }
    if (!mixStandbyBound) {
      mixStandbyBound = true;
      bindDeckListeners(mixStandbyAudio);
    }
    return mixStandbyAudio;
  }

  function cancelAutoMix() {
    if (mixTimer) {
      clearInterval(mixTimer);
      mixTimer = 0;
    }
    if (naturalEndCleanupTimer) {
      clearTimeout(naturalEndCleanupTimer);
      naturalEndCleanupTimer = 0;
    }
    if (mixStandbyAudio) {
      try { mixStandbyAudio.pause(); } catch {}
    }
    isCrossfading = false;
    mixPreparedTrackId = '';
    try { audio.volume = Math.max(0, Math.min(1, state.settings.volume ?? 1)); } catch {}
    const pill = $('npStatus');
    if (pill && pill.dataset.mixBadge === '1') {
      pill.dataset.mixBadge = '';
      clearStatus();
    }
  }

  function showMixBadge(nextTitle) {
    const el = $('npStatus');
    if (!el) return;
    el.dataset.mixBadge = '1';
    el.textContent = `Mixing into ${nextTitle}…`;
    el.classList.remove('hidden');
  }

  function prepareStandbyForMix() {
    if (isCrossfading || document.visibilityState !== 'visible') return;
    if (repeat === 'one' || currentIndex + 1 >= queue.length) return;
    const nextT = queue[currentIndex + 1];
    if (!nextT || mixPreparedTrackId === nextT.id) return;
    const cached = getFreshCachedStream(nextT);
    if (!cached || cached.isHls) return; // Keep native HLS single-deck for safety

    const standby = ensureStandbyBound();
    mixPreparedTrackId = nextT.id;
    try {
      standby.volume = 0;
      standby.src = cached.url;
      standby.load();
    } catch {
      mixPreparedTrackId = '';
    }
  }

  function startEqualPowerBlend() {
    if (isCrossfading || document.visibilityState !== 'visible') return false;
    if (repeat === 'one' || currentIndex + 1 >= queue.length) return false;
    const nextT = queue[currentIndex + 1];
    if (!nextT || !mixStandbyAudio || mixPreparedTrackId !== nextT.id) return false;
    // Wait until standby deck has buffered metadata/audio before fading in
    if (mixStandbyAudio.readyState < 1) return false;

    const targetVol = Math.max(0, Math.min(1, state.settings.volume ?? 1));
    isCrossfading = true;
    showMixBadge(nextT.title);

    try { mixStandbyAudio.currentTime = 0; } catch {}
    try { mixStandbyAudio.volume = 0; } catch {}
    const playPromise = mixStandbyAudio.play();
    if (playPromise && typeof playPromise.catch === 'function') {
      playPromise.catch(() => {
        cancelAutoMix();
      });
    }

    const startTs = performance.now();
    const durationMs = MIX_DURATION_SEC * 1000;
    const outAudio = audio;
    const inAudio = mixStandbyAudio;

    mixTimer = setInterval(() => {
      if (!isCrossfading) {
        clearInterval(mixTimer);
        mixTimer = 0;
        return;
      }
      const p = Math.min(1, (performance.now() - startTs) / durationMs);
      // True equal-power S-curve (no volume dip in the middle!)
      const outGain = Math.cos(p * Math.PI * 0.5) * targetVol;
      const inGain = Math.sin(p * Math.PI * 0.5) * targetVol;
      try {
        outAudio.volume = Math.max(0, Math.min(1, outGain));
        inAudio.volume = Math.max(0, Math.min(1, inGain));
      } catch {}

      if (p >= 1) {
        clearInterval(mixTimer);
        mixTimer = 0;
        isCrossfading = false;
        mixPreparedTrackId = '';
        const pill = $('npStatus');
        if (pill && pill.dataset.mixBadge === '1') {
          pill.dataset.mixBadge = '';
          clearStatus();
        }
        currentIndex += 1;
        saveQueueState();
        const activeTrack = queue[currentIndex];

        // If standby failed to start, fall back cleanly to normal load
        if (inAudio.paused || inAudio.error) {
          try { outAudio.pause(); } catch {}
          try { inAudio.pause(); } catch {}
          loadCurrentTrack({ autoplay: true, fromEnded: true });
          return;
        }

        // TRUE zero-reload dual-deck swap (same rock-solid audio flow as v1.0.24):
        // Song 2 keeps playing on `inAudio` with ZERO pause, ZERO reload, ZERO restart!
        audio = inAudio;
        mixStandbyAudio = outAudio;
        try { audio.volume = targetVol; } catch {}

        const syncNowPlaying = () => {
          if (audio !== inAudio || audio.paused) return;
          if (queue[currentIndex]?.id !== activeTrack?.id) return;
          updateMediaSession(activeTrack);
          setPlayIconState(true);
          syncMediaPosition();
        };

        // On iOS Safari, NEVER call outAudio.pause(), outAudio.muted = true, or
        // removeAttribute('src') — let outAudio finish naturally (`ended`) so WebKit
        // transfers Dynamic Island & Control Center to the still-playing `inAudio`!
        if (isIos) {
          const outDur = outAudio.duration;
          const outRem = Number.isFinite(outDur) ? (outDur - (outAudio.currentTime || 0)) : 0;
          if (!outAudio.ended && Number.isFinite(outDur) && outRem > 0.6) {
            try { outAudio.currentTime = Math.max(0, outDur - 0.05); } catch {}
          }
          const onOutEnded = () => {
            if (naturalEndCleanupTimer) {
              clearTimeout(naturalEndCleanupTimer);
              naturalEndCleanupTimer = 0;
            }
            syncNowPlaying();
          };
          if (!outAudio.ended) {
            outAudio.addEventListener('ended', onOutEnded, { once: true });
            naturalEndCleanupTimer = setTimeout(() => {
              outAudio.removeEventListener('ended', onOutEnded);
              naturalEndCleanupTimer = 0;
              if (mixStandbyAudio === outAudio && !outAudio.paused && !outAudio.ended) {
                try { outAudio.pause(); } catch {}
              }
              syncNowPlaying();
            }, 1400);
          }
        } else {
          // Desktop & Android Chrome: volume is already 0.0, safe to pause immediately
          try { outAudio.pause(); } catch {}
        }

        const livePos = audio.currentTime || 0;
        const liveDur = audio.duration || activeTrack?.duration || 0;
        lastKnownPos = livePos;
        pausedAt = 0;
        retriedTrackId = '';
        tasteBoostedTrackId = '';
        setBuffering(false);
        clearStatus();
        setPlayIconState(true);
        syncTrackChrome(activeTrack, { deferHeavy: false });
        if (liveDur > 0 && livePos > 0) {
          const pct = Math.min(100, Math.max(0, (livePos / liveDur) * 100));
          miniProgress.style.transform = `scaleX(${pct / 100})`;
          setScrubberPercent(pct);
          $('npCurrentTime').textContent = fmtTime(livePos);
          $('npRemainingTime').textContent = `-${fmtTime(Math.max(0, liveDur - livePos))}`;
        }
        persistKnownDuration(activeTrack, audio.duration);
        syncNowPlaying();
        recordRecent(activeTrack);
        schedulePreloadNext2();
        maybeEnsureAutoplay();
      }
    }, 55);
    return true;
  }

  function resumePlayback() {
    if (!queue.length) return;
    const resumePos = Math.max(0, audio.currentTime || lastKnownPos || 0);
    const pauseDuration = pausedAt ? Date.now() - pausedAt : 0;

    // If audio element lost source, errored, or dropped network completely, recover immediately
    if (!audio.src || audio.error || audio.networkState === 3) {
      recoverStreamAtPosition(resumePos);
      return;
    }

    setPlayIconState(true);
    setBuffering(true);
    clearStatus();
    clearResumeWatchdog();

    // Watchdog for iOS Safari dead HTTP sockets / expired signed URLs after pausing 15s+
    if (pauseDuration > 15000) {
      resumeWatchdogTimer = setTimeout(() => {
        resumeWatchdogTimer = 0;
        const curPos = audio.currentTime || 0;
        if (audio.paused || Math.abs(curPos - resumePos) < 0.15) {
          recoverStreamAtPosition(resumePos);
        }
      }, 2200);
    }

    audio.play()
      .then(() => {
        pausedAt = 0;
        setBuffering(false);
        clearStatus();
        // If playback actually started right away, cancel watchdog only once time moves
        if (audio.readyState >= 3) clearResumeWatchdog();
      })
      .catch(() => {
        // Play rejected (likely expired socket/URL after long pause) -> silent fresh recovery
        recoverStreamAtPosition(resumePos);
      });
  }

  function togglePlayPause() {
    if (!queue.length) return;
    if (audio.paused) {
      resumePlayback();
    } else {
      cancelAutoMix();
      clearResumeWatchdog();
      setPlayIconState(false);
      setBuffering(false);
      audio.pause();
    }
  }

  function nextTrack({ forcePlay = false, fromEnded = false } = {}) {
    if (!queue.length) return;
    lastTrackDirection = 1;
    cancelAutoMix();
    const prevTrack = queue[currentIndex];
    const prevDur = audio.duration || prevTrack?.duration || 0;
    const isEarlyManualSkip = !fromEnded && prevTrack && audio.currentTime > 2 &&
      (audio.currentTime < 30 || (prevDur > 40 && audio.currentTime / prevDur < 0.4));
    if (isEarlyManualSkip) {
      adaptQueueOnSkip(prevTrack);
    }
    const wasPlaying = forcePlay || (!audio.paused && !audio.ended);
    if (repeat === 'one' && fromEnded) {
      try {
        audio.currentTime = 0;
        audio.play().catch(() => recoverStreamAtPosition(0));
      } catch {
        recoverStreamAtPosition(0);
      }
      return;
    }
    if (currentIndex + 1 < queue.length) {
      currentIndex += 1;
      loadCurrentTrack({ autoplay: wasPlaying, fromEnded });
      maybeEnsureAutoplay();
    } else if (repeat === 'all') {
      currentIndex = 0;
      loadCurrentTrack({ autoplay: wasPlaying, fromEnded });
    } else {
      // Queue hit end — force fresh endless suggestions and play immediately!
      autoplayLastSeedId = '';
      maybeEnsureAutoplay({ force: true }).then(() => {
        if (currentIndex + 1 < queue.length) {
          currentIndex += 1;
          loadCurrentTrack({ autoplay: wasPlaying, fromEnded });
        }
      });
    }
  }

  function prevTrack() {
    if (!queue.length) return;
    if (audio.currentTime > 3) {
      audio.currentTime = 0;
      return;
    }
    lastTrackDirection = -1;
    const wasPlaying = !audio.paused && !audio.ended;
    currentIndex = currentIndex > 0 ? currentIndex - 1 : (repeat === 'all' ? queue.length - 1 : 0);
    loadCurrentTrack({ autoplay: wasPlaying });
  }

  function seekBy(deltaSec) {
    const dur = audio.duration || queue[currentIndex]?.duration || 0;
    if (!dur) return;
    const target = Math.min(dur, Math.max(0, (audio.currentTime || 0) + deltaSec));
    seekIgnoreUntil = Date.now() + 650;
    try { audio.currentTime = target; } catch {}
    const pct = (target / dur) * 100;
    setScrubberPercent(pct);
    miniProgress.style.transform = `scaleX(${pct / 100})`;
    $('npCurrentTime').textContent = fmtTime(target);
    $('npRemainingTime').textContent = `-${fmtTime(Math.max(0, dur - target))}`;
    syncMediaPosition();
  }

  function updateMediaSession(track) {
    if (!('mediaSession' in navigator)) return;
    navigator.mediaSession.metadata = new MediaMetadata({
      title: track.title,
      artist: track.artist,
      album: track.album || 'Zylo',
      artwork: [{ src: artSrc(track), sizes: '512x512', type: 'image/jpeg' }],
    });
    const safeBind = (action, handler) => {
      try { navigator.mediaSession.setActionHandler(action, handler); } catch {}
    };
    safeBind('play', resumePlayback);
    safeBind('pause', () => { clearResumeWatchdog(); audio.pause(); });
    safeBind('previoustrack', prevTrack);
    safeBind('nexttrack', () => nextTrack({ forcePlay: !audio.paused }));
    // Explicitly clear 10s skip handlers so iOS Dynamic Island & Lock Screen show
    // Previous / Next TRACK buttons instead of ⟲10 / ⟳10!
    safeBind('seekbackward', null);
    safeBind('seekforward', null);
    safeBind('seekto', (d) => {
      if (typeof d.seekTime === 'number') {
        seekIgnoreUntil = Date.now() + 650;
        audio.currentTime = d.seekTime;
        lastKnownPos = d.seekTime;
        syncMediaPosition();
      }
    });
  }

  function persistKnownDuration(track, durSec) {
    const d = Math.round(Number(durSec) || 0);
    if (!track || !d || !Number.isFinite(d) || d <= 0) return;
    if (track.duration && Math.abs(track.duration - d) <= 1) return;
    track.duration = d;
    let changed = false;
    for (const list of [state.liked, state.recent, ...state.playlists.map((p) => p.tracks)]) {
      for (const item of list) {
        if (item.id === track.id && item.duration !== d) {
          item.duration = d;
          changed = true;
        }
      }
    }
    if (changed) saveState();
  }

  function syncMediaPosition() {
    if (!('mediaSession' in navigator) || typeof navigator.mediaSession.setPositionState !== 'function') return;
    const dur = audio.duration;
    if (!Number.isFinite(dur) || dur <= 0) return;
    try {
      navigator.mediaSession.setPositionState({
        duration: dur,
        playbackRate: audio.playbackRate || 1,
        position: Math.min(dur, Math.max(0, audio.currentTime || 0)),
      });
    } catch {}
  }

  function setPlayIconState(playing) {
    const icon = playing ? ICONS.pause : ICONS.play;
    $('miniPlayIcon').innerHTML = icon;
    npPlayBtn.innerHTML = icon;
    $('npArt').classList.toggle('paused', !playing);
    document.querySelectorAll('.eq-bars').forEach((el) => el.classList.toggle('paused', !playing));
    if ('mediaSession' in navigator) {
      try { navigator.mediaSession.playbackState = playing ? 'playing' : 'paused'; } catch {}
    }
  }

  function syncPlayButtons() {
    setPlayIconState(!audio.paused && !audio.ended);
  }

  function syncLikeButton() {
    const liked = isLiked(queue[currentIndex]);
    $('npLikeBtn').innerHTML = liked ? ICONS.heartFill : ICONS.heartOutline;
    $('npLikeBtn').classList.toggle('liked', liked);
  }

  function syncRepeatButton() {
    $('npRepeatBtn').innerHTML = repeat === 'one' ? ICONS.repeatOne : ICONS.repeat;
    $('npRepeatBtn').classList.toggle('active', repeat !== 'off');
  }

  function bindDeckListeners(el) {
    el.addEventListener('play', () => {
      if (el !== audio) return;
      pausedAt = 0;
      syncPlayButtons();
      clearStatus();
      syncMediaPosition();
    });
    el.addEventListener('playing', () => {
      if (el !== audio) return;
      pausedAt = 0;
      clearResumeWatchdog();
      setBuffering(false);
      clearStatus();
      syncPlayButtons();
    });
    el.addEventListener('canplay', () => {
      if (el !== audio) return;
      setBuffering(false);
    });
    el.addEventListener('pause', () => {
      if (el !== audio) return;
      if (!el.ended) pausedAt = Date.now();
      setBuffering(false);
      syncPlayButtons();
      syncMediaPosition();
    });
    el.addEventListener('waiting', () => {
      if (el !== audio) return;
      if (queue[currentIndex] && !el.paused) setBuffering(true);
    });
    el.addEventListener('seeking', () => {
      if (el !== audio) return;
      if (queue[currentIndex]) setBuffering(true);
    });
    el.addEventListener('seeked', () => {
      if (el !== audio) return;
      setBuffering(false);
      syncMediaPosition();
    });
    el.addEventListener('loadedmetadata', () => {
      if (el !== audio) return;
      persistKnownDuration(queue[currentIndex], el.duration);
      syncMediaPosition();
    });
    el.addEventListener('ended', () => {
      if (el !== audio) return;
      clearResumeWatchdog();
      if (isCrossfading) return;
      nextTrack({ forcePlay: true, fromEnded: true });
    });
    el.addEventListener('error', () => {
      if (el !== audio) return;
      const cur = queue[currentIndex];
      // Auto-recover once with a fresh stream URL (handles expired signed URLs / dropped sockets)
      if (cur && retriedTrackId !== cur.id && !recoveringStream) {
        retriedTrackId = cur.id;
        recoverStreamAtPosition(lastKnownPos);
        return;
      }
      setBuffering(false);
      setPlayIconState(false);
      setStatusError("Couldn't play this track. Tap Next to skip.");
    });
    el.addEventListener('timeupdate', () => {
      if (el !== audio) return;
      const dur = el.duration || queue[currentIndex]?.duration || 0;
      const pos = el.currentTime || 0;
      if (pos > 0) lastKnownPos = pos;
      const curTrack = queue[currentIndex];
      if (curTrack && dur > 30 && pos / dur > 0.45 && tasteBoostedTrackId !== curTrack.id) {
        tasteBoostedTrackId = curTrack.id;
        bumpArtistTaste(curTrack, 3);
      }
      if (resumeWatchdogTimer && !el.paused && pos > 0.2) {
        clearResumeWatchdog();
      }
      if (dur > 0 && !isScrubbing && Date.now() > seekIgnoreUntil && document.visibilityState === 'visible') {
        const pct = Math.min(100, Math.max(0, (pos / dur) * 100));
        miniProgress.style.transform = `scaleX(${pct / 100})`;
        setScrubberPercent(pct);
        $('npCurrentTime').textContent = fmtTime(pos);
        $('npRemainingTime').textContent = `-${fmtTime(Math.max(0, dur - pos))}`;
      }
      if (!isScrubbing && document.visibilityState === 'visible') syncLyricsHighlight(pos);
      const rem = dur - pos;
      // Keep upcoming suggestions & stream URLs fresh well before song ends
      if (dur > 45 && rem < 45) {
        maybeEnsureAutoplay();
        schedulePreloadNext2();
      } else if (dur > 20 && rem < 20) {
        schedulePreloadNext2();
      }
      // Foreground Apple Music–style AutoMix equal-power blend (no silent gap!)
      if (!el.paused && dur > 35 && document.visibilityState === 'visible' && repeat !== 'one') {
        if (rem <= MIX_PREP_WINDOW_SEC && rem > MIX_DURATION_SEC) {
          prepareStandbyForMix();
        } else if (rem <= MIX_DURATION_SEC && rem > 0.4 && !isCrossfading) {
          prepareStandbyForMix();
          startEqualPowerBlend();
        }
      }
    });
  }

  bindDeckListeners(audio);

  // ---------------------------------------------------------------------------
  // Volume Control (Desktop / non-iOS only)
  // ---------------------------------------------------------------------------

  const volRow = $('npVolumeRow');
  const volWrap = $('volumeWrap');
  const volTrack = $('volumeTrack');
  const volFill = $('volumeFill');
  const muteBtn = $('npMuteBtn');

  function setVolume(val, save = true) {
    const v = Math.min(1, Math.max(0, val));
    audio.volume = v;
    if (v > 0.02) lastNonZeroVolume = v;
    volFill.style.transform = `scaleX(${v})`;
    volWrap.setAttribute('aria-valuenow', String(Math.round(v * 100)));
    muteBtn.innerHTML = v === 0 ? ICONS.volMute : ICONS.volLow;
    if (save) {
      state.settings.volume = v;
      saveState();
    }
  }

  if (!isIos) {
    volRow.classList.remove('hidden');
    setVolume(typeof state.settings.volume === 'number' ? state.settings.volume : 1, false);
    muteBtn.addEventListener('click', () => {
      if (audio.volume > 0) setVolume(0);
      else setVolume(lastNonZeroVolume || 0.8);
    });
    let draggingVol = false;
    const applyVolX = (clientX) => {
      const rect = volTrack.getBoundingClientRect();
      setVolume((clientX - rect.left) / Math.max(1, rect.width));
    };
    volWrap.addEventListener('pointerdown', (e) => {
      draggingVol = true;
      volWrap.classList.add('dragging');
      try { volWrap.setPointerCapture(e.pointerId); } catch {}
      applyVolX(e.clientX);
    });
    volWrap.addEventListener('pointermove', (e) => {
      if (draggingVol) applyVolX(e.clientX);
    });
    const endVol = () => { draggingVol = false; volWrap.classList.remove('dragging'); };
    volWrap.addEventListener('pointerup', endVol);
    volWrap.addEventListener('pointercancel', endVol);
  }

  // ---------------------------------------------------------------------------
  // Synced LRCLIB Lyrics
  // ---------------------------------------------------------------------------

  function parseLrc(lrc) {
    const out = [];
    for (const line of String(lrc || '').split('\n')) {
      const m = line.match(/\[(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?\](.*)/);
      if (!m) continue;
      const ms = m[3] ? Number(m[3].padEnd(3, '0').slice(0, 3)) : 0;
      const time = Number(m[1]) * 60 + Number(m[2]) + ms / 1000;
      const text = m[4].trim();
      if (text) out.push({ time, text });
    }
    return out.sort((a, b) => a.time - b.time);
  }

  async function fetchLyrics(track) {
    lyricsLines = [];
    lastActiveLyric = -1;
    const box = $('npLyricsView');
    box.innerHTML = '<div class="lyrics-empty">Loading lyrics…</div>';
    try {
      const params = new URLSearchParams({
        title: track.title,
        artist: track.artist,
        album: track.album || '',
        duration: String(track.duration || 0),
      });
      const res = await fetch(`/api/lyrics?${params.toString()}`);
      const data = await res.json();
      if (queue[currentIndex]?.id !== track.id) return;
      if (data.instrumental) {
        box.innerHTML = '<div class="lyrics-empty">Instrumental</div>';
        return;
      }
      if (data.syncedLyrics) {
        lyricsLines = parseLrc(data.syncedLyrics);
        box.innerHTML = lyricsLines
          .map((l, i) => `<div class="lyric-line" data-idx="${i}" data-time="${l.time}">${esc(l.text)}</div>`)
          .join('');
        box.querySelectorAll('.lyric-line').forEach((el) => {
          el.addEventListener('click', () => {
            seekIgnoreUntil = Date.now() + 650;
            audio.currentTime = Number(el.dataset.time);
          });
        });
        return;
      }
      if (data.plainLyrics) {
        box.innerHTML = data.plainLyrics
          .split('\n')
          .filter((s) => s.trim())
          .map((s) => `<div class="lyric-line active" style="opacity:0.86;transform:none">${esc(s)}</div>`)
          .join('');
        return;
      }
      box.innerHTML = '<div class="lyrics-empty">No lyrics found for this song.</div>';
    } catch {
      box.innerHTML = '<div class="lyrics-empty">Lyrics unavailable right now.</div>';
    }
  }

  function syncLyricsHighlight(pos) {
    if (!lyricsLines.length || npView !== 'lyrics') return;
    let idx = -1;
    for (let i = 0; i < lyricsLines.length; i++) {
      if (pos >= lyricsLines[i].time) idx = i;
      else break;
    }
    if (idx === lastActiveLyric) return;
    lastActiveLyric = idx;
    const nodes = $('npLyricsView').querySelectorAll('.lyric-line');
    nodes.forEach((n, i) => n.classList.toggle('active', i === idx));
    if (idx >= 0 && nodes[idx]) {
      nodes[idx].scrollIntoView({
        behavior: prefersReducedMotion() ? 'auto' : 'smooth',
        block: 'center',
      });
    }
  }

  // ---------------------------------------------------------------------------
  // Render Helpers & Carousel Scroll Arrows
  // ---------------------------------------------------------------------------

  function updateCarouselArrows(carouselId) {
    const el = $(carouselId);
    if (!el) return;
    const prev = document.querySelector(`.carousel-arrow.prev[data-target="${carouselId}"]`);
    const next = document.querySelector(`.carousel-arrow.next[data-target="${carouselId}"]`);
    if (prev) prev.classList.toggle('at-edge', el.scrollLeft <= 6);
    if (next) next.classList.toggle('at-edge', el.scrollLeft + el.clientWidth >= el.scrollWidth - 6);
  }

  document.querySelectorAll('.carousel-arrow').forEach((btn) => {
    btn.addEventListener('click', () => {
      const target = $(btn.dataset.target);
      if (!target) return;
      const step = Math.max(320, Math.round(target.clientWidth * 0.72));
      target.scrollBy({ left: btn.classList.contains('next') ? step : -step, behavior: 'smooth' });
    });
  });

  document.querySelectorAll('.carousel').forEach((el) => {
    el.addEventListener('scroll', () => updateCarouselArrows(el.id), { passive: true });
  });
  window.addEventListener('resize', () => {
    ['jumpBackList', 'homeBollywood', 'homePunjabi', 'homeGlobal', 'homeIndie'].forEach(updateCarouselArrows);
  }, { passive: true });

  // Smooth cross-platform long-press helper (~450ms, cancels on scroll, blocks Safari popup & accidental play)
  function bindLongPress(container, selector, resolvePayload) {
    if (container.dataset.lpBound) return;
    container.dataset.lpBound = '1';
    let timer = 0;
    let startX = 0;
    let startY = 0;
    let targetEl = null;

    const clear = () => {
      if (timer) { clearTimeout(timer); timer = 0; }
      if (targetEl) { targetEl.classList.remove('pressing'); targetEl = null; }
    };

    container.addEventListener('contextmenu', (e) => {
      if (isQueueDragging) return;
      const hit = e.target.closest(selector);
      if (!hit || e.target.closest('button')) return;
      e.preventDefault();
      const payload = resolvePayload(hit);
      if (payload?.track) {
        suppressNextClickUntil = Date.now() + 450;
        openTrackMenu(payload.track, hit, payload.ctx);
      }
    });

    container.addEventListener('touchstart', (e) => {
      if (isQueueDragging || e.touches.length !== 1 || e.target.closest('button, .drag-handle')) return;
      const hit = e.target.closest(selector);
      if (!hit) return;
      startX = e.touches[0].clientX;
      startY = e.touches[0].clientY;
      targetEl = hit;
      hit.classList.add('pressing');
      timer = setTimeout(() => {
        timer = 0;
        const el = targetEl;
        clear();
        if (!el || isQueueDragging) return;
        const payload = resolvePayload(el);
        if (payload?.track) {
          suppressNextClickUntil = Date.now() + 650;
          if (navigator.vibrate) try { navigator.vibrate(14); } catch {}
          openTrackMenu(payload.track, el, payload.ctx);
        }
      }, 450);
    }, { passive: true });

    container.addEventListener('touchmove', (e) => {
      if (!timer || e.touches.length !== 1) return;
      if (Math.abs(e.touches[0].clientX - startX) > 10 || Math.abs(e.touches[0].clientY - startY) > 10) {
        clear();
      }
    }, { passive: true });
    container.addEventListener('touchend', clear, { passive: true });
    container.addEventListener('touchcancel', clear, { passive: true });
  }

  // rAF-throttled horizontal artwork parallax inside carousels (GPU translate3d only)
  function updateCarouselParallax(carouselEl) {
    if (!carouselEl || prefersReducedMotion()) return;
    const vw = carouselEl.clientWidth || 1;
    const center = carouselEl.scrollLeft + vw / 2;
    carouselEl.querySelectorAll('.card').forEach((card) => {
      const cardCenter = card.offsetLeft + card.offsetWidth / 2;
      const dist = (cardCenter - center) / vw;
      const shift = Math.max(-10, Math.min(10, dist * -14));
      card.style.setProperty('--px', `${shift.toFixed(1)}px`);
    });
  }

  document.querySelectorAll('.carousel').forEach((el) => {
    let pRaf = 0;
    el.addEventListener('scroll', () => {
      if (pRaf) return;
      pRaf = requestAnimationFrame(() => {
        pRaf = 0;
        updateCarouselParallax(el);
      });
    }, { passive: true });
  });

  function renderCarousel(elId, tracks) {
    const el = $(elId);
    if (!tracks?.length) {
      el.innerHTML = '<p class="subtitle">No songs loaded yet.</p>';
      updateCarouselArrows(elId);
      return;
    }
    el.innerHTML = tracks.map((t, i) => `
      <div class="card" data-idx="${i}">
        <div class="card-art-frame">
          <img src="${esc(artSrc(t))}" loading="lazy" decoding="async" referrerpolicy="no-referrer" draggable="false" alt="${esc(t.title)}" />
        </div>
        <div class="card-title">${esc(t.title)}</div>
        <div class="card-artist">${esc(t.artist)}</div>
      </div>
    `).join('');
    el.querySelectorAll('.card').forEach((card) => {
      card.addEventListener('click', () => {
        if (Date.now() < suppressNextClickUntil) return;
        playQueue(tracks, Number(card.dataset.idx));
      });
    });
    el._tracks = tracks;
    bindLongPress(el, '.card', (card) => {
      const t = el._tracks?.[Number(card.dataset.idx)];
      return t ? { track: t, ctx: null } : null;
    });
    requestAnimationFrame(() => {
      updateCarouselArrows(elId);
      updateCarouselParallax(el);
    });
  }

  const listHandlers = new WeakMap();

  function renderTrackList(container, tracks, { showPreload = false, onRemove, removeLabel = 'Remove', stagger = false, indexOffset = 0, totalCount = 0 } = {}) {
    if (!tracks.length) {
      container.innerHTML = '<p class="subtitle" style="padding:12px 0">No songs here yet.</p>';
      return;
    }
    const isQueue = container.id === 'npQueueList';
    const isSearch = container.id === 'searchResults';
    const curId = queue[currentIndex]?.id;
    const isPlaying = !audio.paused && !audio.ended;

    let html = tracks.map((t, localIdx) => {
      const realIdx = localIdx + indexOffset;
      const isCur = !isSearch && (isQueue ? realIdx === currentIndex : curId === t.id);
      const isReady = showPreload && preloadCache.has(t.id);
      const isLoading = showPreload && preloadInFlight.has(t.id);
      const durText = t.duration && t.duration > 0 ? fmtTime(t.duration) : '';
      const eqHtml = isCur ? `<span class="eq-bars${isPlaying ? '' : ' paused'}" aria-hidden="true"><i></i><i></i><i></i></span>` : '';
      const staggerCls = stagger && localIdx < 12 && !prefersReducedMotion() ? ' stagger-in' : '';
      const staggerStyle = staggerCls ? ` style="--delay:${localIdx * 30}ms"` : '';
      const handleHtml = isQueue
        ? (isCur
          ? `<span class="queue-pin-icon" title="Now playing (pinned)" aria-label="Pinned">${ICONS.pin}</span>`
          : `<button type="button" class="drag-handle" data-drag="${realIdx}" aria-label="Drag to reorder ${esc(t.title)}">${ICONS.grip}</button>`)
        : '';
      const rowTabAttr = isQueue && !isCur ? ' tabindex="0"' : '';
      const pinnedCls = isQueue && isCur ? ' queue-pinned' : '';
      return `
        <div class="track-row ${isCur ? 'active' : ''}${pinnedCls}${staggerCls}" data-idx="${realIdx}" data-tid="${esc(t.id)}"${staggerStyle}${rowTabAttr}>
          ${handleHtml}
          <img src="${esc(artSrc(t))}" loading="lazy" decoding="async" referrerpolicy="no-referrer" draggable="false" alt="" />
          <div class="track-meta">
            <div class="track-title">${esc(t.title)}</div>
            <div class="track-sub">${esc(t.artist)}</div>
          </div>
          <div class="track-actions">
            ${eqHtml}
            ${isReady ? `<span class="bolt" title="Preloaded">${ICONS.bolt}</span>` : isLoading ? '<span class="np-spinner"></span>' : ''}
            ${!isQueue && durText ? `<span class="track-dur">${durText}</span>` : ''}
            ${onRemove
              ? `<button class="track-action-btn" data-remove="${realIdx}" aria-label="${esc(removeLabel)}">${ICONS.close}</button>`
              : `<button class="track-action-btn" data-menu="${realIdx}" aria-label="More options">${ICONS.more}</button>`}
          </div>
        </div>`;
    }).join('');

    if (totalCount > tracks.length) {
      const remaining = totalCount - (indexOffset + tracks.length);
      if (remaining > 0) {
        html += `<p class="subtitle" style="text-align:center;padding:12px 0">+ ${fmtSongs(remaining)} more in queue</p>`;
      }
    }
    container.innerHTML = html;

    listHandlers.set(container, { tracks, onRemove, removeLabel, indexOffset, isQueue });
    bindLongPress(container, '.track-row', (row) => {
      const meta = listHandlers.get(container);
      if (!meta) return null;
      const realIdx = Number(row.dataset.idx);
      const track = meta.tracks[realIdx - meta.indexOffset];
      if (!track) return null;
      return {
        track,
        ctx: meta.onRemove ? { removeLabel: meta.removeLabel || 'Remove', onRemove: () => meta.onRemove(realIdx) } : null,
      };
    });

    if (isQueue) bindQueueDragAndDrop(container);

    if (!container.dataset.delegated) {
      container.dataset.delegated = '1';
      container.addEventListener('click', (e) => {
        if (isQueueDragging || Date.now() < suppressNextClickUntil) return;
        const meta = listHandlers.get(container);
        if (!meta) return;
        if (e.target.closest('.drag-handle')) return;
        const removeBtn = e.target.closest('[data-remove]');
        if (removeBtn && meta.onRemove) {
          e.stopPropagation();
          const rowEl = removeBtn.closest('.track-row');
          const idx = Number(removeBtn.dataset.remove);
          if (rowEl && meta.isQueue && !prefersReducedMotion()) {
            rowEl.classList.add('removing');
            setTimeout(() => meta.onRemove(idx), 190);
          } else {
            meta.onRemove(idx);
          }
          return;
        }
        const menuBtn = e.target.closest('[data-menu]');
        if (menuBtn) {
          e.stopPropagation();
          const realIdx = Number(menuBtn.dataset.menu);
          const t = meta.tracks[realIdx - meta.indexOffset];
          const rowEl = menuBtn.closest('.track-row') || menuBtn;
          openTrackMenu(t, rowEl, meta.onRemove ? { removeLabel: meta.removeLabel || 'Remove', onRemove: () => meta.onRemove(realIdx) } : null);
          return;
        }
        const row = e.target.closest('.track-row');
        if (!row) return;
        const realIdx = Number(row.dataset.idx);
        if (meta.isQueue) {
          currentIndex = realIdx;
          loadCurrentTrack({ autoplay: true });
        } else if (container.id === 'searchResults') {
          const picked = meta.tracks[realIdx - meta.indexOffset];
          playFromSearch(picked);
        } else {
          playQueue(meta.tracks, realIdx - meta.indexOffset);
        }
      });
    }
  }

  function flipReorderQueue(fromIdx, toIdx, { announce = false } = {}) {
    if (fromIdx === currentIndex || fromIdx === toIdx || toIdx < 0 || toIdx >= queue.length) return;
    const listEl = $('npQueueList');
    const prevRects = new Map();
    if (!prefersReducedMotion()) {
      listEl.querySelectorAll('.track-row[data-idx]').forEach((el) => {
        prevRects.set(el.dataset.tid + ':' + el.dataset.idx, el.getBoundingClientRect().top);
      });
    }

    const pinnedTrack = queue[currentIndex];
    const [moved] = queue.splice(fromIdx, 1);
    queue.splice(toIdx, 0, moved);
    // Always keep currentIndex glued to the pinned currently playing song
    if (pinnedTrack) {
      const nextCurIdx = queue.indexOf(pinnedTrack);
      if (nextCurIdx >= 0) currentIndex = nextCurIdx;
    }

    saveQueueState();
    renderQueue();
    schedulePreloadNext2();

    if (!prefersReducedMotion()) {
      listEl.querySelectorAll('.track-row[data-idx]').forEach((el) => {
        const idx = Number(el.dataset.idx);
        let oldIdx = idx;
        if (idx === toIdx) oldIdx = fromIdx;
        else if (fromIdx < toIdx && idx >= fromIdx && idx < toIdx) oldIdx = idx + 1;
        else if (fromIdx > toIdx && idx > toIdx && idx <= fromIdx) oldIdx = idx - 1;
        const prevTop = prevRects.get(el.dataset.tid + ':' + oldIdx);
        if (prevTop === undefined) return;
        const dy = prevTop - el.getBoundingClientRect().top;
        if (Math.abs(dy) < 1) return;
        el.style.transform = `translate3d(0, ${dy}px, 0)`;
        el.classList.remove('flip-anim');
        void el.offsetWidth;
        el.classList.add('flip-anim');
        el.style.transform = 'translate3d(0, 0, 0)';
        setTimeout(() => { el.classList.remove('flip-anim'); el.style.transform = ''; }, 260);
      });
    }
    if (announce) {
      const newFocus = listEl.querySelector(`.track-row[data-idx="${toIdx}"]`);
      if (newFocus) newFocus.focus({ preventScroll: false });
      toast(`Moved "${moved.title}"`);
    }
  }

  // Pointer Events Drag & Drop for Queue (works cleanly on iOS Safari + Desktop, keeps current song pinned)
  function bindQueueDragAndDrop(listEl) {
    if (listEl.dataset.dndBound) return;
    listEl.dataset.dndBound = '1';

    let dragState = null;
    let autoScrollRaf = 0;

    const stopAutoScroll = () => {
      if (autoScrollRaf) {
        cancelAnimationFrame(autoScrollRaf);
        autoScrollRaf = 0;
      }
    };

    const getScrollContainer = () => $('npQueueView');

    const updateSiblingShifts = () => {
      if (!dragState) return;
      const { rows, startSlot, targetSlot, rowStep } = dragState;
      for (let i = 0; i < rows.length; i++) {
        if (i === startSlot) continue;
        const r = rows[i];
        let shift = 0;
        if (startSlot < targetSlot && i > startSlot && i <= targetSlot) {
          shift = -rowStep;
        } else if (startSlot > targetSlot && i >= targetSlot && i < startSlot) {
          shift = rowStep;
        }
        r.el.style.transform = shift ? `translate3d(0, ${shift}px, 0)` : '';
      }
    };

    const updateTargetFromPointer = () => {
      if (!dragState) return;
      const scroller = getScrollContainer();
      const scrollDelta = scroller ? scroller.scrollTop - dragState.startScrollTop : 0;
      const dy = (dragState.lastClientY - dragState.startY) + scrollDelta;
      dragState.dragEl.style.transform = `translate3d(0, ${dy}px, 0) scale(1.03)`;

      // Compute nearest non-pinned slot based on dragged midpoint
      const midY = dragState.startMidY + dy;
      let bestSlot = dragState.startSlot;
      let bestDist = Infinity;
      for (let i = 0; i < dragState.rows.length; i++) {
        if (dragState.rows[i].isPinned) continue;
        const slotMid = dragState.rows[i].origMidY;
        const dist = Math.abs(midY - slotMid);
        if (dist < bestDist) {
          bestDist = dist;
          bestSlot = i;
        }
      }
      if (bestSlot !== dragState.targetSlot) {
        dragState.targetSlot = bestSlot;
        if (navigator.vibrate) try { navigator.vibrate(6); } catch {}
        updateSiblingShifts();
      }
    };

    const runAutoScroll = () => {
      if (!dragState) { autoScrollRaf = 0; return; }
      const scroller = getScrollContainer();
      if (scroller) {
        const rect = scroller.getBoundingClientRect();
        const edge = 56;
        let speed = 0;
        if (dragState.lastClientY < rect.top + edge) {
          speed = -Math.min(10, Math.max(2, (rect.top + edge - dragState.lastClientY) / 5));
        } else if (dragState.lastClientY > rect.bottom - edge) {
          speed = Math.min(10, Math.max(2, (dragState.lastClientY - (rect.bottom - edge)) / 5));
        }
        if (speed !== 0) {
          const before = scroller.scrollTop;
          scroller.scrollTop += speed;
          if (scroller.scrollTop !== before) updateTargetFromPointer();
        }
      }
      autoScrollRaf = requestAnimationFrame(runAutoScroll);
    };

    const finishDrag = (commit) => {
      if (!dragState) return;
      stopAutoScroll();
      const st = dragState;
      dragState = null;
      isQueueDragging = false;
      document.body.classList.remove('queue-dragging');
      suppressNextClickUntil = Date.now() + 260;

      const fromIdx = st.rows[st.startSlot].realIdx;
      const toIdx = st.rows[st.targetSlot].realIdx;
      const shouldMove = commit && fromIdx !== toIdx && fromIdx !== currentIndex;

      if (!shouldMove || prefersReducedMotion()) {
        st.rows.forEach((r) => {
          r.el.classList.remove('is-dragging', 'drag-shift', 'drag-settle');
          r.el.style.transform = '';
        });
        if (shouldMove) flipReorderQueue(fromIdx, toIdx);
        return;
      }

      // Spring settle dragged row into its exact target slot before committing DOM order
      const settleDy = st.rows[st.targetSlot].origTop - st.rows[st.startSlot].origTop;
      st.dragEl.classList.remove('is-dragging');
      st.dragEl.classList.add('drag-settle');
      st.dragEl.style.transform = `translate3d(0, ${settleDy}px, 0) scale(1)`;

      setTimeout(() => {
        st.rows.forEach((r) => {
          r.el.classList.remove('is-dragging', 'drag-shift', 'drag-settle');
          r.el.style.transform = '';
        });
        const pinnedTrack = queue[currentIndex];
        const [moved] = queue.splice(fromIdx, 1);
        queue.splice(toIdx, 0, moved);
        if (pinnedTrack) {
          const nextCurIdx = queue.indexOf(pinnedTrack);
          if (nextCurIdx >= 0) currentIndex = nextCurIdx;
        }
        saveQueueState();
        renderQueue();
        schedulePreloadNext2();
      }, 220);
    };

    listEl.addEventListener('touchstart', (e) => {
      if (e.target.closest('.drag-handle')) {
        e.stopPropagation();
      }
    }, { passive: true });

    listEl.addEventListener('touchmove', (e) => {
      if (isQueueDragging || e.target.closest('.drag-handle')) {
        e.stopPropagation();
        if (e.cancelable) e.preventDefault();
      }
    }, { passive: false });

    listEl.addEventListener('pointerdown', (e) => {
      const handle = e.target.closest('.drag-handle');
      if (!handle || e.button > 0) return;
      const dragEl = handle.closest('.track-row');
      if (!dragEl) return;
      const realIdx = Number(dragEl.dataset.idx);
      if (realIdx === currentIndex) return;

      e.preventDefault();
      e.stopPropagation();
      try { handle.setPointerCapture(e.pointerId); } catch {}

      const scroller = getScrollContainer();
      const allRowEls = Array.from(listEl.querySelectorAll('.track-row[data-idx]'));
      const rects = allRowEls.map((el) => el.getBoundingClientRect());
      const rows = allRowEls.map((el, i) => ({
        el,
        realIdx: Number(el.dataset.idx),
        isPinned: Number(el.dataset.idx) === currentIndex,
        origTop: rects[i].top,
        origMidY: rects[i].top + rects[i].height / 2,
      }));
      const startSlot = rows.findIndex((r) => r.el === dragEl);
      if (startSlot < 0) return;
      const rowStep = rows.length > 1 ? Math.max(48, rows[1].origTop - rows[0].origTop) : (rects[startSlot].height || 60);

      isQueueDragging = true;
      document.body.classList.add('queue-dragging');
      dragEl.classList.add('is-dragging');
      rows.forEach((r, i) => { if (i !== startSlot) r.el.classList.add('drag-shift'); });

      dragState = {
        pointerId: e.pointerId,
        handle,
        dragEl,
        rows,
        startSlot,
        targetSlot: startSlot,
        startY: e.clientY,
        lastClientY: e.clientY,
        startMidY: rows[startSlot].origMidY,
        startScrollTop: scroller ? scroller.scrollTop : 0,
        rowStep,
      };
      if (navigator.vibrate) try { navigator.vibrate(10); } catch {}
      updateTargetFromPointer();
      autoScrollRaf = requestAnimationFrame(runAutoScroll);
    });

    listEl.addEventListener('pointermove', (e) => {
      if (!dragState || e.pointerId !== dragState.pointerId) return;
      e.preventDefault();
      dragState.lastClientY = e.clientY;
      updateTargetFromPointer();
    });

    const onEnd = (e) => {
      if (!dragState || e.pointerId !== dragState.pointerId) return;
      finishDrag(e.type !== 'pointercancel');
    };
    listEl.addEventListener('pointerup', onEnd);
    listEl.addEventListener('pointercancel', onEnd);

    // Keyboard alternative: Alt + ArrowUp / ArrowDown (keeps current playing song pinned)
    listEl.addEventListener('keydown', (e) => {
      if (!e.altKey || (e.key !== 'ArrowUp' && e.key !== 'ArrowDown')) return;
      const row = e.target.closest('.track-row[data-idx]');
      if (!row) return;
      const idx = Number(row.dataset.idx);
      if (idx === currentIndex) return;
      e.preventDefault();
      const dir = e.key === 'ArrowUp' ? -1 : 1;
      let target = idx + dir;
      // Step smoothly past pinned currently playing song
      if (target === currentIndex) target += dir;
      if (target < 0 || target >= queue.length) return;
      flipReorderQueue(idx, target, { announce: true });
    });
  }

  function renderQueue() {
    queueDirty = false;
    const start = Math.max(0, currentIndex - 6);
    const end = Math.min(queue.length, start + 50);
    renderTrackList($('npQueueList'), queue.slice(start, end), {
      showPreload: true,
      indexOffset: start,
      totalCount: queue.length,
      removeLabel: 'Remove from Queue',
      onRemove: (idx) => {
        if (idx === currentIndex) {
          queue.splice(idx, 1);
          if (!queue.length) {
            currentIndex = -1;
            audio.pause();
            $('miniPlayer').classList.add('hidden');
            closeNowPlaying();
          } else {
            currentIndex = Math.min(idx, queue.length - 1);
            loadCurrentTrack({ autoplay: !audio.paused });
          }
        } else {
          queue.splice(idx, 1);
          if (idx < currentIndex) currentIndex -= 1;
        }
        saveQueueState();
        renderQueue();
        schedulePreloadNext2();
      },
    });
  }

  function renderJumpBack() {
    if (!state.recent.length) {
      $('jumpBackSection').classList.add('hidden');
      return;
    }
    $('jumpBackSection').classList.remove('hidden');
    renderCarousel('jumpBackList', state.recent.slice(0, 12));
  }

  function renderLibraryCounts() {
    $('likedCount').textContent = fmtSongs(state.liked.length);
    $('recentCount').textContent = fmtSongs(state.recent.length);
    const list = $('playlistsList');
    if (!state.playlists.length) {
      list.innerHTML = '<p class="subtitle">Tap <strong>+ Playlist</strong> or <strong>Import CSV</strong> (tap <strong>?</strong> for format help) to add your songs.</p>';
      return;
    }
    list.innerHTML = state.playlists.map((p, i) => `
      <div class="playlist-row" data-pidx="${i}">
        <div><strong>${esc(p.name)}</strong><small>${fmtSongs(p.tracks.length)}</small></div>
        <span class="playlist-chevron">${ICONS.chevronRight}</span>
      </div>
    `).join('');
    list.querySelectorAll('.playlist-row').forEach((row) => {
      row.addEventListener('click', () => openPlaylistDetail(state.playlists[Number(row.dataset.pidx)]));
    });
  }

  function openPlaylistDetail(pl) {
    currentDetailPlaylist = pl;
    $('libraryHome').classList.add('hidden');
    $('playlistDetail').classList.remove('hidden');
    $('detailTitle').textContent = pl.name;
    $('detailSub').textContent = fmtSongs(pl.tracks.length);
    const isCustom = state.playlists.some((p) => p.id === pl.id);
    const isLikedList = pl.id === '_liked';
    const isRecentList = pl.id === '_recent';
    $('deletePlaylistBtn').classList.toggle('hidden', !isCustom);

    const opts = isCustom
      ? {
          removeLabel: 'Remove from Playlist',
          onRemove: (idx) => {
            pl.tracks.splice(idx, 1);
            saveState();
            openPlaylistDetail(pl);
            renderLibraryCounts();
          },
        }
      : isLikedList
        ? {
            removeLabel: 'Unlike',
            onRemove: (idx) => {
              state.liked.splice(idx, 1);
              saveState();
              syncLikeButton();
              openPlaylistDetail({ ...pl, tracks: state.liked });
              renderLibraryCounts();
            },
          }
        : isRecentList
          ? {
              removeLabel: 'Remove',
              onRemove: (idx) => {
                state.recent.splice(idx, 1);
                saveState();
                openPlaylistDetail({ ...pl, tracks: state.recent });
                renderJumpBack();
                renderLibraryCounts();
              },
            }
          : {};

    renderTrackList($('detailTracks'), pl.tracks, opts);
    // Lazily backfill missing cover artwork for imported playlists (max 24 at a time)
    hydrateMissingArtwork(pl.tracks, 24);
  }

  // ---------------------------------------------------------------------------
  // Floating Long-Press Icon Popup (scale+fade from tapped song/center, 7 actions)
  // ---------------------------------------------------------------------------

  function clearPopupAnchor() {
    if (activePopupAnchorEl) {
      activePopupAnchorEl.classList.remove('popup-anchor');
      activePopupAnchorEl = null;
    }
  }

  function openTrackMenu(track, anchorEl = null, ctx = null) {
    if (!track) return;
    pendingMenuTrack = track;
    pendingMenuContext = ctx;
    clearPopupAnchor();

    const overlay = $('trackMenuSheet');
    const card = $('trackPopupCard');
    const caret = $('trackPopupCaret');

    $('trackMenuPreview').innerHTML = `
      <img src="${esc(artSrc(track))}" referrerpolicy="no-referrer" alt="" draggable="false" />
      <div class="popup-track-meta"><strong>${esc(track.title)}</strong><small>${esc(track.artist)}</small></div>
    `;
    const liked = isLiked(track);
    $('tmLikeIcon').innerHTML = liked ? ICONS.heartFill : ICONS.heartOutline;
    $('tmLikeIcon').classList.toggle('liked', liked);
    $('tmLikeLabel').textContent = liked ? 'Liked' : 'Like';

    const rmBtn = $('tmRemoveBtn');
    const hasRemove = Boolean(ctx && typeof ctx.onRemove === 'function');
    rmBtn.classList.toggle('hidden', !hasRemove);
    if (hasRemove) {
      rmBtn.setAttribute('aria-label', ctx.removeLabel || 'Remove');
    }

    // Show off-transition to measure exact card dimensions cleanly
    overlay.classList.remove('open', 'hidden');
    card.classList.remove('is-below', 'is-center');
    card.style.left = '16px';
    card.style.top = '50%';

    const vw = window.innerWidth;
    const vh = window.innerHeight;
    const safeTop = 44;
    const safeBottom = 34;
    const padX = 12;
    const cardW = card.offsetWidth || Math.min(352, vw - 24);
    const cardH = card.offsetHeight || 200;

    let rect = null;
    if (anchorEl && typeof anchorEl.getBoundingClientRect === 'function') {
      const r = anchorEl.getBoundingClientRect();
      if (r.width > 0 && r.height > 0 && r.bottom > 0 && r.top < vh) {
        rect = r;
        activePopupAnchorEl = anchorEl;
        anchorEl.classList.add('popup-anchor');
      }
    }

    if (rect) {
      const anchorCenterX = rect.left + rect.width / 2;
      let left = anchorCenterX - cardW / 2;
      left = Math.max(padX, Math.min(left, vw - cardW - padX));

      const spaceAbove = rect.top - safeTop;
      const spaceBelow = vh - safeBottom - rect.bottom;
      let top;
      let placeBelow = false;

      if (spaceAbove >= cardH + 14) {
        top = rect.top - cardH - 12;
      } else if (spaceBelow >= cardH + 14) {
        top = rect.bottom + 12;
        placeBelow = true;
      } else {
        card.classList.add('is-center');
        top = Math.max(safeTop + 8, Math.min((vh - cardH) / 2, vh - cardH - safeBottom));
      }

      if (!card.classList.contains('is-center')) {
        if (placeBelow) card.classList.add('is-below');
        const caretLeft = Math.max(24, Math.min(cardW - 24, anchorCenterX - left));
        caret.style.left = `${caretLeft}px`;
        card.style.transformOrigin = `${caretLeft}px ${placeBelow ? 'top' : 'bottom'}`;
      } else {
        card.style.transformOrigin = 'center center';
      }

      card.style.left = `${Math.round(left)}px`;
      card.style.top = `${Math.round(top)}px`;
    } else {
      card.classList.add('is-center');
      const left = Math.max(padX, (vw - cardW) / 2);
      const top = Math.max(safeTop + 8, (vh - cardH) / 2);
      card.style.left = `${Math.round(left)}px`;
      card.style.top = `${Math.round(top)}px`;
      card.style.transformOrigin = 'center center';
    }

    // Trigger GPU scale+fade spring entrance
    void overlay.offsetWidth;
    overlay.classList.add('open');
  }

  function closeTrackMenu() {
    const overlay = $('trackMenuSheet');
    clearPopupAnchor();
    if (overlay.classList.contains('hidden')) return;
    overlay.classList.remove('open');
    pendingMenuTrack = null;
    pendingMenuContext = null;
    const delay = prefersReducedMotion() ? 0 : 175;
    setTimeout(() => {
      if (!overlay.classList.contains('open')) overlay.classList.add('hidden');
    }, delay);
  }

  function shareTrack(track) {
    if (!track) return;
    const q = encodeURIComponent(`${track.title} ${track.artist}`.trim());
    const url = `${window.location.origin}/?q=${q}`;
    const text = `Listen to "${track.title}" by ${track.artist} on Zylo`;
    if (navigator.share) {
      navigator.share({ title: track.title, text, url }).catch(() => {});
    } else if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(`${text}\n${url}`)
        .then(() => toast('Share link copied'))
        .catch(() => toast(`Share: ${track.title}`));
    } else {
      toast(`Share: ${track.title}`);
    }
  }

  function playNextInQueue(track) {
    if (!track) return;
    if (!queue.length || currentIndex < 0) {
      playQueue([track], 0);
      return;
    }
    const insertAt = currentIndex + 1;
    queue.splice(insertAt, 0, track);
    saveQueueState();
    if (npView === 'queue') renderQueue();
    else queueDirty = true;
    schedulePreloadNext2();
    toast(`Playing next: ${track.title}`);
  }

  function addToQueue(track) {
    if (!track) return;
    if (!queue.length || currentIndex < 0) {
      playQueue([track], 0);
      return;
    }
    queue.push(track);
    saveQueueState();
    if (npView === 'queue') renderQueue();
    else queueDirty = true;
    schedulePreloadNext2();
    toast(`Added to Queue`);
  }

  $('trackMenuSheet').addEventListener('click', (e) => {
    if (e.target.id === 'trackMenuSheet') closeTrackMenu();
  });
  $('tmPlayNowBtn').addEventListener('click', () => {
    const t = pendingMenuTrack;
    closeTrackMenu();
    if (t) playQueue([t], 0);
  });
  $('tmPlayNextBtn').addEventListener('click', () => {
    const t = pendingMenuTrack;
    closeTrackMenu();
    playNextInQueue(t);
  });
  $('tmAddQueueBtn').addEventListener('click', () => {
    const t = pendingMenuTrack;
    closeTrackMenu();
    addToQueue(t);
  });
  $('tmAddPlaylistBtn').addEventListener('click', () => {
    const t = pendingMenuTrack;
    closeTrackMenu();
    if (t) openPlaylistSheet(t);
  });
  $('tmToggleLikeBtn').addEventListener('click', () => {
    const t = pendingMenuTrack;
    closeTrackMenu();
    if (t) toggleLike(t);
  });
  $('tmShareBtn').addEventListener('click', () => {
    const t = pendingMenuTrack;
    closeTrackMenu();
    shareTrack(t);
  });
  $('tmRemoveBtn').addEventListener('click', () => {
    const ctx = pendingMenuContext;
    const t = pendingMenuTrack;
    closeTrackMenu();
    if (ctx && typeof ctx.onRemove === 'function') {
      ctx.onRemove();
      if (t) toast(`Removed "${t.title}"`);
    }
  });

  function openPlaylistSheet(track = null) {
    pendingPlaylistTrack = track;
    $('plSheetTitle').textContent = track ? 'Add to Playlist' : 'New Playlist';
    const prev = $('plSheetPreview');
    if (track) {
      prev.innerHTML = `<img src="${esc(artSrc(track))}" referrerpolicy="no-referrer" alt="" draggable="false" /><div><strong>${esc(track.title)}</strong><small>${esc(track.artist)}</small></div>`;
      prev.classList.remove('hidden');
    } else {
      prev.classList.add('hidden');
      prev.innerHTML = '';
    }
    $('plSheetNewInput').value = '';
    $('plSheetCreateBtn').textContent = track ? 'Create & Add' : 'Create';
    renderPlaylistSheetList();
    openSheet('playlistSheet');
    if (!track) setTimeout(() => $('plSheetNewInput').focus(), 200);
  }

  function closePlaylistSheet() {
    closeSheet('playlistSheet');
    pendingPlaylistTrack = null;
  }

  function renderPlaylistSheetList() {
    const list = $('plSheetList');
    if (!pendingPlaylistTrack || !state.playlists.length) {
      list.innerHTML = pendingPlaylistTrack
        ? '<p class="subtitle" style="padding:8px 2px">No playlists yet — create one above!</p>'
        : '';
      return;
    }
    list.innerHTML = state.playlists.map((p, i) => {
      const exists = p.tracks.some((t) => t.id === pendingPlaylistTrack.id);
      return `
        <button class="sheet-pl-item" data-plidx="${i}">
          <div><strong>${esc(p.name)}</strong><small>${fmtSongs(p.tracks.length)}</small></div>
          <span class="sheet-pl-badge">${exists ? 'Added' : '+ Add'}</span>
        </button>`;
    }).join('');
    list.querySelectorAll('[data-plidx]').forEach((btn) => {
      btn.addEventListener('click', () => {
        const pl = state.playlists[Number(btn.dataset.plidx)];
        if (!pl || !pendingPlaylistTrack) return;
        if (!pl.tracks.some((t) => t.id === pendingPlaylistTrack.id)) {
          pl.tracks.push(pendingPlaylistTrack);
          saveState();
          renderLibraryCounts();
          toast(`Added to "${pl.name}"`);
        } else {
          toast(`Already in "${pl.name}"`);
        }
        closePlaylistSheet();
      });
    });
  }

  function submitNewPlaylist() {
    const name = $('plSheetNewInput').value.trim();
    if (!name) {
      $('plSheetNewInput').focus();
      return;
    }
    const tracks = pendingPlaylistTrack ? [pendingPlaylistTrack] : [];
    const pl = { id: `pl_${Date.now()}`, name, tracks };
    state.playlists.unshift(pl);
    saveState();
    renderLibraryCounts();
    toast(pendingPlaylistTrack ? `Saved to "${pl.name}"` : `Created "${pl.name}"`);
    closePlaylistSheet();
  }

  $('closePlaylistSheet').addEventListener('click', closePlaylistSheet);
  $('playlistSheet').addEventListener('click', (e) => {
    if (e.target.id === 'playlistSheet') closePlaylistSheet();
  });
  $('plSheetCreateBtn').addEventListener('click', submitNewPlaylist);
  $('plSheetNewInput').addEventListener('keydown', (e) => {
    if (e.key === 'Enter') { e.preventDefault(); submitNewPlaylist(); }
  });

  function openConfirmSheet({ title, message, confirmLabel = 'Confirm', onConfirm }) {
    $('confirmTitle').textContent = title;
    $('confirmMessage').textContent = message;
    $('confirmYesBtn').textContent = confirmLabel;
    confirmCallback = onConfirm;
    openSheet('confirmSheet');
  }
  function closeConfirmSheet() {
    closeSheet('confirmSheet');
    confirmCallback = null;
  }
  $('confirmNoBtn').addEventListener('click', closeConfirmSheet);
  $('confirmSheet').addEventListener('click', (e) => {
    if (e.target.id === 'confirmSheet') closeConfirmSheet();
  });
  $('confirmYesBtn').addEventListener('click', () => {
    const fn = confirmCallback;
    closeConfirmSheet();
    if (fn) fn();
  });

  // ---------------------------------------------------------------------------
  // Playlist Import (CSV including Favorite-mcwitz.csv, M3U8, JSON)
  // ---------------------------------------------------------------------------

  function parseCsvLine(line) {
    const out = [];
    let cur = '';
    let inQuotes = false;
    for (let i = 0; i < line.length; i++) {
      const ch = line[i];
      if (inQuotes) {
        if (ch === '"' && line[i + 1] === '"') { cur += '"'; i += 1; }
        else if (ch === '"') inQuotes = false;
        else cur += ch;
      } else if (ch === '"') inQuotes = true;
      else if (ch === ',') { out.push(cur); cur = ''; }
      else cur += ch;
    }
    out.push(cur);
    return out;
  }

  function handleImportFile(file) {
    const reader = new FileReader();
    reader.onload = () => {
      const text = String(reader.result || '').replace(/^\uFEFF/, '');
      const baseName = file.name.replace(/\.[^.]+$/, '').replace(/[_-]+/g, ' ').trim() || 'Imported Playlist';
      let tracks = [];

      if (file.name.toLowerCase().endsWith('.json')) {
        try {
          const j = JSON.parse(text);
          const list = Array.isArray(j) ? j : (j.playlists?.[0]?.tracks || j.tracks || []);
          tracks = list.map((t) => ({
            id: t.id || `imp_${Date.now()}_${Math.random()}`,
            title: t.title || '',
            artist: t.artist || 'Unknown Artist',
            album: t.album || baseName,
            artworkUrl: t.artworkUrl || '',
            duration: Number(t.durationSeconds || t.duration || 0),
          })).filter((t) => t.title);
        } catch {}
      } else {
        const lines = text.split(/\r?\n/).filter((l) => l.trim());
        if (lines.length < 2) return toast('No songs found in file');
        const headers = parseCsvLine(lines[0]).map((h) => h.trim().toLowerCase());
        const findCol = (names) => headers.findIndex((h) => names.some((n) => h === n || h.includes(n)));
        const tCol = findCol(['title', 'track name', 'song name', 'song', 'track']);
        const aCol = findCol(['artist', 'singer']);
        const imgCol = findCol(['image url', 'album image', 'artwork', 'thumbnail', 'cover', 'image', 'pic', 'poster', 'photo']);
        const ytCol = findCol(['youtube id', 'video id']);
        const durCol = findCol(['duration', 'length']);
        if (tCol < 0) return toast('Could not detect Title column');

        for (let i = 1; i < lines.length; i++) {
          const row = parseCsvLine(lines[i]);
          const title = (row[tCol] || '').trim();
          if (!title) continue;
          const artist = aCol >= 0 ? (row[aCol] || '').trim() || 'Unknown Artist' : 'Unknown Artist';
          const artworkUrl = imgCol >= 0 ? (row[imgCol] || '').trim() : '';
          const ytId = ytCol >= 0 ? (row[ytCol] || '').trim() : '';
          let duration = 0;
          if (durCol >= 0 && row[durCol]) {
            const d = row[durCol].trim();
            if (d.includes(':')) {
              const p = d.split(':').map(Number);
              if (p.length === 2 && !isNaN(p[0]) && !isNaN(p[1])) duration = p[0] * 60 + p[1];
            } else if (!isNaN(Number(d))) {
              duration = Number(d) > 1200 ? Math.round(Number(d) / 1000) : Math.round(Number(d));
            }
          }
          tracks.push({
            id: ytId ? `yt_${ytId}` : `csv_${i}_${title.toLowerCase().slice(0, 12)}`,
            title,
            artist,
            album: baseName,
            artworkUrl,
            duration,
          });
        }
      }

      if (!tracks.length) return toast('No songs parsed from file');
      const pl = { id: `pl_${Date.now()}`, name: baseName, tracks };
      state.playlists.unshift(pl);
      saveState();
      renderLibraryCounts();
      openPlaylistDetail(pl);
      toast(`Imported ${fmtSongs(tracks.length)} into "${baseName}"`);
    };
    reader.readAsText(file);
  }

  // ---------------------------------------------------------------------------
  // Now Playing Open / Close + 120fps rAF Swipe-Down + Safari Back History
  // ---------------------------------------------------------------------------

  function syncRootAmbient(open) {
    document.documentElement.classList.toggle('np-open', open);
    document.body.classList.toggle('np-open', open);
    if (open) {
      if (currentAmbientUrl) {
        document.documentElement.style.backgroundImage = `url("${currentAmbientUrl}")`;
        document.body.style.backgroundImage = `url("${currentAmbientUrl}")`;
      } else {
        document.documentElement.style.backgroundImage = `linear-gradient(180deg, ${currentTopColor} 0%, ${currentBottomColor} 100%)`;
        document.body.style.backgroundImage = `linear-gradient(180deg, ${currentTopColor} 0%, ${currentBottomColor} 100%)`;
      }
      updateThemeColor(currentTopColor);
    } else {
      document.documentElement.style.backgroundImage = '';
      document.body.style.backgroundImage = '';
      updateThemeColor('#0b0b10');
    }
  }

  function openNowPlaying() {
    if (!npSheet.classList.contains('hidden')) return;
    const miniRect = $('miniPlayer').classList.contains('hidden') ? null : $('miniArt').getBoundingClientRect();

    npSheet.style.transform = '';
    npSheet.classList.remove('closing', 'dragging');
    npBgLayer.style.opacity = '1';
    npBgLayer.classList.remove('hidden', 'dragging');
    npSheet.classList.remove('hidden');
    npSheet.classList.add('opening');
    npSheet.setAttribute('aria-hidden', 'false');
    syncRootAmbient(true);

    // Shared-element FLIP expand from mini-player artwork to full Now Playing art
    if (miniRect && miniRect.width > 0 && npView === 'art' && !prefersReducedMotion()) {
      const artEl = $('npArt');
      const targetRect = artEl.getBoundingClientRect();
      if (targetRect.width > 0) {
        const dx = miniRect.left + miniRect.width / 2 - (targetRect.left + targetRect.width / 2);
        const dy = miniRect.top + miniRect.height / 2 - (targetRect.top + targetRect.height / 2);
        const sc = Math.max(0.12, miniRect.width / targetRect.width);
        artEl.classList.remove('morphing');
        artEl.style.transform = `translate3d(${dx}px, ${dy}px, 0) scale(${sc})`;
        void artEl.offsetWidth;
        artEl.classList.add('morphing');
        artEl.style.transform = '';
        setTimeout(() => artEl.classList.remove('morphing'), 340);
      }
    }

    setTimeout(() => npSheet.classList.remove('opening'), 320);
    if (!npHistoryPushed) {
      try {
        history.pushState({ zyloNp: true }, '');
        npHistoryPushed = true;
      } catch {}
    }
  }

  function hideNowPlayingImmediate() {
    npSheet.classList.add('hidden');
    npSheet.classList.remove('dragging', 'opening', 'closing');
    npSheet.style.transform = '';
    npSheet.setAttribute('aria-hidden', 'true');
    npBgLayer.classList.add('hidden');
    npBgLayer.classList.remove('dragging');
    npBgLayer.style.opacity = '';
    syncRootAmbient(false);
  }

  function closeNowPlaying() {
    if (npSheet.classList.contains('hidden')) return;
    npSheet.classList.remove('dragging', 'opening');
    npBgLayer.classList.remove('dragging');
    npSheet.classList.add('closing');
    npBgLayer.style.opacity = '0';
    document.documentElement.style.backgroundImage = '';
    document.body.style.backgroundImage = '';
    setTimeout(() => hideNowPlayingImmediate(), prefersReducedMotion() ? 0 : 250);
    if (npHistoryPushed) {
      npHistoryPushed = false;
      try { history.back(); } catch {}
    }
  }

  window.addEventListener('popstate', () => {
    if (!npSheet.classList.contains('hidden')) {
      npHistoryPushed = false;
      npBgLayer.classList.remove('dragging');
      npSheet.style.transform = 'translate3d(0, 100%, 0)';
      npBgLayer.style.opacity = '0';
      document.documentElement.style.backgroundImage = '';
      document.body.style.backgroundImage = '';
      setTimeout(() => hideNowPlayingImmediate(), 220);
    }
  });

  // Desktop Keyboard Shortcuts
  window.addEventListener('keydown', (e) => {
    const tag = e.target?.tagName?.toLowerCase();
    const typing = tag === 'input' || tag === 'textarea' || tag === 'select';

    if (e.key === 'Escape') {
      if (!$('confirmSheet').classList.contains('hidden')) closeConfirmSheet();
      else if (!$('trackMenuSheet').classList.contains('hidden')) closeTrackMenu();
      else if (!$('csvHelpSheet').classList.contains('hidden')) closeSheet('csvHelpSheet');
      else if (!$('playlistSheet').classList.contains('hidden')) closePlaylistSheet();
      else if (!$('settingsModal').classList.contains('hidden')) closeSheet('settingsModal');
      else if (!npSheet.classList.contains('hidden')) closeNowPlaying();
      return;
    }
    if (typing) return;

    if (e.code === 'Space') {
      e.preventDefault();
      togglePlayPause();
    } else if (e.key === 'ArrowRight') {
      e.preventDefault();
      if (e.shiftKey) nextTrack({ forcePlay: !audio.paused });
      else seekBy(10);
    } else if (e.key === 'ArrowLeft') {
      e.preventDefault();
      if (e.shiftKey) prevTrack();
      else seekBy(-10);
    } else if (e.key === 'ArrowUp' && !isIos) {
      e.preventDefault();
      setVolume(audio.volume + 0.1);
    } else if (e.key === 'ArrowDown' && !isIos) {
      e.preventDefault();
      setVolume(audio.volume - 0.1);
    } else if (e.key.toLowerCase() === 'm' && !isIos) {
      if (audio.volume > 0) setVolume(0);
      else setVolume(lastNonZeroVolume || 0.8);
    } else if (e.key.toLowerCase() === 'l' && !npSheet.classList.contains('hidden')) {
      setNpView(npView === 'lyrics' ? 'art' : 'lyrics');
    } else if (e.key.toLowerCase() === 'q' && !npSheet.classList.contains('hidden')) {
      setNpView(npView === 'queue' ? 'art' : 'queue');
    } else if (e.key.toLowerCase() === 's') {
      toggleShuffle();
    } else if (e.key.toLowerCase() === 'r') {
      repeat = repeat === 'off' ? 'all' : repeat === 'all' ? 'one' : 'off';
      syncRepeatButton();
      toast(repeat === 'off' ? 'Repeat Off' : repeat === 'all' ? 'Repeat All' : 'Repeat One');
    }
  });

  // rAF-batched silky swipe-down gesture
  let dragStartY = 0;
  let dragStartX = 0;
  let dragStartTime = 0;
  let isDraggingSheet = false;
  let dragDy = 0;
  let dragRaf = 0;

  function canStartSheetDrag(target) {
    if (isQueueDragging) return false;
    if (target.closest('#scrubberWrap, #volumeWrap, .drag-handle, .is-dragging')) return false;
    const lyricsEl = target.closest('#npLyricsView');
    if (lyricsEl && lyricsEl.scrollTop > 4) return false;
    const queueEl = target.closest('#npQueueView');
    if (queueEl && queueEl.scrollTop > 4) return false;
    return true;
  }

  npSheet.addEventListener('touchstart', (e) => {
    if (e.touches.length !== 1 || npSheet.classList.contains('hidden')) return;
    if (!canStartSheetDrag(e.target)) return;
    dragStartY = e.touches[0].clientY;
    dragStartX = e.touches[0].clientX;
    dragStartTime = Date.now();
    isDraggingSheet = false;
    dragDy = 0;
  }, { passive: true });

  npSheet.addEventListener('touchmove', (e) => {
    if (isQueueDragging) {
      if (isDraggingSheet) {
        if (dragRaf) { cancelAnimationFrame(dragRaf); dragRaf = 0; }
        npSheet.classList.remove('dragging');
        npBgLayer.classList.remove('dragging');
        npSheet.style.transform = 'translate3d(0, 0, 0)';
        npBgLayer.style.opacity = '1';
      }
      isDraggingSheet = false;
      dragStartTime = 0;
      dragDy = 0;
      return;
    }
    if (!dragStartTime || e.touches.length !== 1) return;
    const dy = e.touches[0].clientY - dragStartY;
    const dx = Math.abs(e.touches[0].clientX - dragStartX);
    if (!isDraggingSheet) {
      if (dy > 10 && dy > dx * 1.15) {
        isDraggingSheet = true;
        npSheet.classList.add('dragging');
        npBgLayer.classList.add('dragging');
      } else if (dy < -8 || dx > 14) {
        dragStartTime = 0;
        return;
      }
    }
    if (isDraggingSheet) {
      dragDy = Math.max(0, dy);
      if (!dragRaf) {
        dragRaf = requestAnimationFrame(() => {
          npSheet.style.transform = `translate3d(0, ${dragDy}px, 0)`;
          npBgLayer.style.opacity = String(Math.max(0, 1 - dragDy / 420));
          dragRaf = 0;
        });
      }
    }
  }, { passive: true });

  npSheet.addEventListener('touchend', () => {
    if (dragRaf) { cancelAnimationFrame(dragRaf); dragRaf = 0; }
    if (!isDraggingSheet) { dragStartTime = 0; return; }
    const elapsed = Math.max(1, Date.now() - dragStartTime);
    const velocity = dragDy / elapsed;
    npSheet.classList.remove('dragging');
    npBgLayer.classList.remove('dragging');
    dragStartTime = 0;
    isDraggingSheet = false;
    if (dragDy > 95 || (dragDy > 44 && velocity > 0.5)) {
      closeNowPlaying();
    } else {
      npSheet.style.transform = 'translate3d(0, 0, 0)';
      npBgLayer.style.opacity = '1';
    }
  }, { passive: true });

  npSheet.addEventListener('touchcancel', () => {
    if (dragRaf) { cancelAnimationFrame(dragRaf); dragRaf = 0; }
    if (isDraggingSheet) {
      npSheet.classList.remove('dragging');
      npBgLayer.classList.remove('dragging');
      npSheet.style.transform = 'translate3d(0, 0, 0)';
      npBgLayer.style.opacity = '1';
    }
    dragStartTime = 0;
    isDraggingSheet = false;
  }, { passive: true });

  // ---------------------------------------------------------------------------
  // UI Events
  // ---------------------------------------------------------------------------

  const tabBarEl = $('tabBar');
  const tabPillEl = $('tabPill');
  const tabButtons = [...document.querySelectorAll('.tab-item')];
  let tabPillAnim = null;
  let tabPillCurrentIdx = Math.max(0, tabButtons.findIndex((b) => b.classList.contains('active')));

  function getTabPillMetrics(idx) {
    if (!tabBarEl || !tabButtons[idx]) return { x: 6, w: 64 };
    const barRect = tabBarEl.getBoundingClientRect();
    const btnRect = tabButtons[idx].getBoundingClientRect();
    const inset = 3;
    return {
      x: Math.max(4, btnRect.left - barRect.left + inset),
      w: Math.max(36, btnRect.width - inset * 2),
    };
  }

  function placeTabPillInstant(idx) {
    if (!tabPillEl) return;
    const { x, w } = getTabPillMetrics(idx);
    tabPillEl.style.width = `${w}px`;
    tabPillEl.style.transform = `translate3d(${x}px, 0, 0) scaleX(1)`;
  }

  function animateTabPill(fromIdx, toIdx) {
    if (!tabPillEl) return;
    if (tabPillAnim) {
      try { tabPillAnim.cancel(); } catch {}
      tabPillAnim = null;
    }
    const from = getTabPillMetrics(fromIdx);
    const to = getTabPillMetrics(toIdx);
    tabPillEl.style.width = `${to.w}px`;

    if (prefersReducedMotion() || fromIdx === toIdx) {
      placeTabPillInstant(toIdx);
      return;
    }

    // Stretch smoothly across the gap first (big pill), then snap crisply onto the target tab!
    const goingRight = to.x > from.x;
    const spanLeft = goingRight ? from.x : to.x;
    const spanRight = goingRight ? (to.x + to.w) : (from.x + from.w);
    const spanW = spanRight - spanLeft;
    const stretchScale = Math.min(2.6, Math.max(1.28, (spanW * 0.82) / to.w));
    const stretchX = goingRight
      ? from.x + (to.x - from.x) * 0.24
      : Math.max(4, to.x - (from.x - to.x) * 0.06);

    tabPillAnim = tabPillEl.animate(
      [
        { transform: `translate3d(${from.x}px, 0, 0) scaleX(1)` },
        { transform: `translate3d(${stretchX}px, 0, 0) scaleX(${stretchScale})`, offset: 0.44 },
        { transform: `translate3d(${to.x}px, 0, 0) scaleX(0.94)`, offset: 0.82 },
        { transform: `translate3d(${to.x}px, 0, 0) scaleX(1)` },
      ],
      { duration: 420, easing: 'cubic-bezier(0.22, 1, 0.36, 1)', fill: 'none' },
    );
    tabPillAnim.onfinish = () => {
      tabPillAnim = null;
      placeTabPillInstant(toIdx);
    };
  }

  function triggerSearchPop(btn) {
    if (!btn || prefersReducedMotion()) return;
    btn.classList.remove('is-popping');
    void btn.offsetWidth;
    btn.classList.add('is-popping');
    setTimeout(() => btn.classList.remove('is-popping'), 520);
  }

  // Initial pill alignment + keep locked on resize / rotate
  requestAnimationFrame(() => placeTabPillInstant(tabPillCurrentIdx));
  window.addEventListener('resize', () => placeTabPillInstant(tabPillCurrentIdx));

  tabButtons.forEach((btn, idx) => {
    btn.addEventListener('click', () => {
      const isSearch = btn.dataset.tab === 'search';
      if (isSearch) triggerSearchPop(btn);
      if (idx === lastTabIndex) return;
      const prevIdx = lastTabIndex;
      const dirCls = idx > prevIdx ? 'slide-right' : 'slide-left';
      lastTabIndex = idx;
      tabPillCurrentIdx = idx;
      tabButtons.forEach((b) => b.classList.remove('active'));
      document.querySelectorAll('.tab-panel').forEach((p) => p.classList.remove('active', 'slide-right', 'slide-left'));
      btn.classList.add('active');
      animateTabPill(prevIdx, idx);
      const panel = $(`tab-${btn.dataset.tab}`);
      panel.classList.add('active');
      if (!prefersReducedMotion()) panel.classList.add(dirCls);
    });
  });

  let npPanelHideTimer = 0;
  function setNpView(view) {
    const inner = document.querySelector('#nowPlayingSheet .np-inner');
    clearTimeout(npPanelHideTimer);
    npView = view;
    const isPanel = view === 'lyrics' || view === 'queue';
    $('npArtView').classList.toggle('hidden', view !== 'art');
    $('npLyricsToggle').classList.toggle('active', view === 'lyrics');
    $('npQueueToggle').classList.toggle('active', view === 'queue');

    if (isPanel) {
      if (view === 'queue' && queueDirty) renderQueue();
      $('npLyricsView').classList.toggle('hidden', view !== 'lyrics');
      $('npQueueView').classList.toggle('hidden', view !== 'queue');
      void inner?.offsetWidth;
      inner?.classList.add('has-panel');
      inner?.classList.toggle('is-queue-open', view === 'queue');
      inner?.classList.toggle('is-lyrics-open', view === 'lyrics');
    } else {
      inner?.classList.remove('has-panel', 'is-queue-open', 'is-lyrics-open');
      npPanelHideTimer = setTimeout(() => {
        if (npView === 'art') {
          $('npLyricsView').classList.add('hidden');
          $('npQueueView').classList.add('hidden');
        }
      }, prefersReducedMotion() ? 0 : 290);
    }
  }

  $('miniPlayer').addEventListener('click', (e) => {
    if (e.target.closest('button')) return;
    openNowPlaying();
  });
  miniPlayBtn.addEventListener('click', (e) => {
    e.stopPropagation();
    togglePlayPause();
  });
  $('miniNextBtn').addEventListener('click', (e) => {
    e.stopPropagation();
    nextTrack();
  });
  $('npCloseBtn').addEventListener('click', closeNowPlaying);
  $('npBackBtn').addEventListener('click', closeNowPlaying);
  $('npSaveTopBtn').addEventListener('click', () => openPlaylistSheet(queue[currentIndex]));
  npPlayBtn.addEventListener('click', togglePlayPause);
  $('npNextBtn').addEventListener('click', () => nextTrack());
  $('npPrevBtn').addEventListener('click', prevTrack);
  $('npLikeBtn').addEventListener('click', () => toggleLike(queue[currentIndex]));
  $('npAddToPlaylistBtn').addEventListener('click', () => openPlaylistSheet(queue[currentIndex]));

  // Direct 120fps Apple Music scrubber (commit-on-release)
  let scrubRect = null;
  let scrubRaf = 0;

  function calcScrubPct(clientX) {
    if (!scrubRect || scrubRect.width <= 0) scrubRect = scrubberTrack.getBoundingClientRect();
    const raw = (clientX - scrubRect.left) / Math.max(1, scrubRect.width);
    return Math.min(100, Math.max(0, raw * 100));
  }

  function previewScrub(pct) {
    pendingSeekPct = pct;
    if (scrubRaf) return;
    scrubRaf = requestAnimationFrame(() => {
      scrubRaf = 0;
      setScrubberPercent(pendingSeekPct);
      const dur = audio.duration || queue[currentIndex]?.duration || 0;
      if (dur > 0) {
        const target = (pendingSeekPct / 100) * dur;
        $('npCurrentTime').textContent = fmtTime(target);
        $('npRemainingTime').textContent = `-${fmtTime(Math.max(0, dur - target))}`;
      }
    });
  }

  function commitScrub() {
    if (!isScrubbing) return;
    if (scrubRaf) { cancelAnimationFrame(scrubRaf); scrubRaf = 0; }
    isScrubbing = false;
    scrubberWrap.classList.remove('dragging');
    scrubRect = null;

    setScrubberPercent(pendingSeekPct);
    miniProgress.style.transform = `scaleX(${pendingSeekPct / 100})`;
    const dur = audio.duration || queue[currentIndex]?.duration || 0;
    if (dur > 0) {
      const target = (pendingSeekPct / 100) * dur;
      seekIgnoreUntil = Date.now() + 750;
      try { audio.currentTime = target; } catch {}
      $('npCurrentTime').textContent = fmtTime(target);
      $('npRemainingTime').textContent = `-${fmtTime(Math.max(0, dur - target))}`;
      syncLyricsHighlight(target);
      syncMediaPosition();
    }
  }

  scrubberWrap.addEventListener('pointerdown', (e) => {
    if (e.pointerType === 'touch') return;
    isScrubbing = true;
    scrubRect = scrubberTrack.getBoundingClientRect();
    scrubberWrap.classList.add('dragging');
    try { scrubberWrap.setPointerCapture(e.pointerId); } catch {}
    previewScrub(calcScrubPct(e.clientX));
  });
  scrubberWrap.addEventListener('pointermove', (e) => {
    if (!isScrubbing || e.pointerType === 'touch') return;
    previewScrub(calcScrubPct(e.clientX));
  });
  scrubberWrap.addEventListener('pointerup', (e) => { if (e.pointerType !== 'touch') commitScrub(); });
  scrubberWrap.addEventListener('pointercancel', (e) => { if (e.pointerType !== 'touch') commitScrub(); });

  scrubberWrap.addEventListener('touchstart', (e) => {
    if (e.touches.length !== 1) return;
    e.stopPropagation();
    isScrubbing = true;
    scrubRect = scrubberTrack.getBoundingClientRect();
    scrubberWrap.classList.add('dragging');
    previewScrub(calcScrubPct(e.touches[0].clientX));
  }, { passive: true });
  scrubberWrap.addEventListener('touchmove', (e) => {
    if (!isScrubbing || e.touches.length !== 1) return;
    e.preventDefault();
    e.stopPropagation();
    previewScrub(calcScrubPct(e.touches[0].clientX));
  }, { passive: false });
  scrubberWrap.addEventListener('touchend', (e) => { e.stopPropagation(); commitScrub(); }, { passive: true });
  scrubberWrap.addEventListener('touchcancel', commitScrub, { passive: true });

  $('npShuffleBtn').addEventListener('click', toggleShuffle);
  $('npQueueShuffleBtn').addEventListener('click', toggleShuffle);
  $('npRepeatBtn').addEventListener('click', () => {
    repeat = repeat === 'off' ? 'all' : repeat === 'all' ? 'one' : 'off';
    syncRepeatButton();
    toast(repeat === 'off' ? 'Repeat Off' : repeat === 'all' ? 'Repeat All' : 'Repeat One');
  });
  $('npLyricsToggle').addEventListener('click', () => setNpView(npView === 'lyrics' ? 'art' : 'lyrics'));
  $('npQueueToggle').addEventListener('click', () => setNpView(npView === 'queue' ? 'art' : 'queue'));
  $('npAutoplayToggle').addEventListener('click', () => {
    state.settings.autoplay = !state.settings.autoplay;
    $('autoplayToggle').checked = state.settings.autoplay;
    $('npAutoplayToggle').classList.toggle('active', state.settings.autoplay);
    saveState();
    toast(state.settings.autoplay ? 'Autoplay On' : 'Autoplay Off');
  });

  // Search (debounced + rich empty-state suggestions)
  function updateSearchEmptyState(hasQuery) {
    const emptyEl = $('searchEmptyState');
    if (emptyEl) emptyEl.classList.toggle('hidden', Boolean(hasQuery));
  }

  async function runSearchQuery(q) {
    if (!q) {
      updateSearchEmptyState(false);
      $('searchStatus').textContent = '';
      $('searchResults').innerHTML = '';
      return;
    }
    updateSearchEmptyState(true);
    $('searchStatus').textContent = 'Searching…';
    $('searchResults').innerHTML = '<div class="skeleton-row skel-track-row"></div>'.repeat(5);
    try {
      const res = await fetch(`/api/search?q=${encodeURIComponent(q)}&limit=20`);
      const data = await res.json();
      const tracks = data.tracks || [];
      $('searchStatus').textContent = tracks.length ? `${fmtSongs(tracks.length)} found` : 'No songs found';
      renderTrackList($('searchResults'), tracks, { stagger: true });
    } catch {
      $('searchResults').innerHTML = '';
      $('searchStatus').textContent = 'Search failed right now';
    }
  }

  $('searchChips').innerHTML = SUGGESTED_SEARCHES.map((term) => `<button class="search-chip" data-q="${esc(term)}">${esc(term)}</button>`).join('');
  $('searchChips').querySelectorAll('.search-chip').forEach((chip) => {
    chip.addEventListener('click', () => {
      const q = chip.dataset.q;
      $('searchInput').value = q;
      $('clearSearchBtn').classList.remove('hidden');
      clearTimeout(searchTimer);
      runSearchQuery(q);
    });
  });

  $('searchInput').addEventListener('input', (e) => {
    const q = e.target.value.trim();
    $('clearSearchBtn').classList.toggle('hidden', !q);
    clearTimeout(searchTimer);
    if (!q) {
      updateSearchEmptyState(false);
      $('searchStatus').textContent = '';
      $('searchResults').innerHTML = '';
      return;
    }
    updateSearchEmptyState(true);
    searchTimer = setTimeout(() => runSearchQuery(q), 300);
  });
  $('clearSearchBtn').addEventListener('click', () => {
    $('searchInput').value = '';
    $('clearSearchBtn').classList.add('hidden');
    updateSearchEmptyState(false);
    $('searchStatus').textContent = '';
    $('searchResults').innerHTML = '';
  });

  // CSV Help Sheet
  $('csvHelpBtn').addEventListener('click', () => openSheet('csvHelpSheet'));
  $('closeCsvHelpBtn').addEventListener('click', () => closeSheet('csvHelpSheet'));
  $('csvHelpSheet').addEventListener('click', (e) => {
    if (e.target.id === 'csvHelpSheet') closeSheet('csvHelpSheet');
  });
  $('csvHelpChooseBtn').addEventListener('click', () => {
    closeSheet('csvHelpSheet');
    $('importFileInput').click();
  });

  // Library actions (all using iOS bottom sheets — zero native dialogs!)
  $('openLikedBtn').addEventListener('click', () => openPlaylistDetail({ id: '_liked', name: 'Liked Songs', tracks: state.liked }));
  $('openRecentBtn').addEventListener('click', () => openPlaylistDetail({ id: '_recent', name: 'Recently Played', tracks: state.recent }));
  $('backToLibraryBtn').addEventListener('click', () => {
    $('playlistDetail').classList.add('hidden');
    $('libraryHome').classList.remove('hidden');
    currentDetailPlaylist = null;
  });
  $('playPlaylistAllBtn').addEventListener('click', () => {
    if (!currentDetailPlaylist?.tracks?.length) return;
    shuffle = false;
    state.settings.shuffle = false;
    unshuffledQueue = [];
    playQueue(currentDetailPlaylist.tracks, 0);
  });
  $('shufflePlaylistAllBtn').addEventListener('click', () => {
    if (currentDetailPlaylist?.tracks?.length) shufflePlayQueue(currentDetailPlaylist.tracks);
  });
  $('deletePlaylistBtn').addEventListener('click', () => {
    if (!currentDetailPlaylist) return;
    const pl = currentDetailPlaylist;
    openConfirmSheet({
      title: `Delete "${pl.name}"?`,
      message: 'This removes the playlist from this device.',
      confirmLabel: 'Delete Playlist',
      onConfirm: () => {
        state.playlists = state.playlists.filter((p) => p.id !== pl.id);
        saveState();
        $('playlistDetail').classList.add('hidden');
        $('libraryHome').classList.remove('hidden');
        currentDetailPlaylist = null;
        renderLibraryCounts();
        toast('Playlist deleted');
      },
    });
  });
  $('newPlaylistBtn').addEventListener('click', () => openPlaylistSheet(null));
  $('importFileInput').addEventListener('change', (e) => {
    const f = e.target.files?.[0];
    if (f) handleImportFile(f);
    e.target.value = '';
  });

  // Settings
  $('openSettingsBtn').addEventListener('click', () => openSheet('settingsModal'));
  $('closeSettingsBtn').addEventListener('click', () => closeSheet('settingsModal'));
  $('settingsModal').addEventListener('click', (e) => {
    if (e.target.id === 'settingsModal') closeSheet('settingsModal');
  });
  $('qualitySelect').value = state.settings.quality;
  $('preloadToggle').checked = state.settings.preload;
  $('autoplayToggle').checked = state.settings.autoplay;
  $('npAutoplayToggle').classList.toggle('active', state.settings.autoplay);
  $('qualitySelect').addEventListener('change', (e) => {
    state.settings.quality = e.target.value;
    preloadCache.clear();
    saveState();
    toast(`Quality: ${state.settings.quality === 'high' ? 'High Quality' : 'Data Saver'}`);
  });
  $('preloadToggle').addEventListener('change', (e) => {
    state.settings.preload = e.target.checked;
    if (!state.settings.preload) preloadCache.clear();
    else schedulePreloadNext2();
    saveState();
  });
  $('autoplayToggle').addEventListener('change', (e) => {
    state.settings.autoplay = e.target.checked;
    $('npAutoplayToggle').classList.toggle('active', state.settings.autoplay);
    saveState();
  });
  $('clearCacheBtn').addEventListener('click', () => {
    openConfirmSheet({
      title: 'Clear Library & History?',
      message: 'This clears liked songs, custom playlists, and recently played stored in this browser.',
      confirmLabel: 'Clear All Data',
      onConfirm: () => {
        preloadCache.clear();
        state = structuredClone(defaultState);
        flushSaveState();
        renderJumpBack();
        renderLibraryCounts();
        closeSheet('settingsModal');
        toast('Browser library cleared');
      },
    });
  });

  // Moods
  $('moodChips').innerHTML = MOODS.map((m, i) => `
    <button class="mood-chip" data-midx="${i}" style="background:${m.bg}">
      <strong>${esc(m.label)}</strong>
      <span>${esc(m.sub)}</span>
    </button>
  `).join('');
  $('moodChips').querySelectorAll('.mood-chip').forEach((btn) => {
    btn.addEventListener('click', async () => {
      const m = MOODS[Number(btn.dataset.midx)];
      $('discoverResults').classList.remove('hidden');
      $('discoverTitle').textContent = m.label;
      $('discoverTracks').innerHTML = '<div class="skeleton-row"></div>';
      const res = await fetch(`/api/search?q=${encodeURIComponent(m.q)}&limit=18`);
      const data = await res.json();
      discoverTracks = data.tracks || [];
      renderTrackList($('discoverTracks'), discoverTracks);
    });
  });
  $('playDiscoverAll').addEventListener('click', () => {
    if (!discoverTracks.length) return;
    shuffle = false;
    state.settings.shuffle = false;
    unshuffledQueue = [];
    playQueue(discoverTracks, 0);
  });
  $('shuffleDiscoverAll').addEventListener('click', () => {
    if (discoverTracks.length) shufflePlayQueue(discoverTracks);
  });

  // iPhone Safari Install Hint
  const isStandalone = window.matchMedia('(display-mode: standalone)').matches || window.navigator.standalone === true;
  if (isIos && !isStandalone && !localStorage.getItem('zylo_ios_hint_dismissed')) {
    $('iosHint').classList.remove('hidden');
  }
  $('dismissIosHint').addEventListener('click', () => {
    $('iosHint').classList.add('hidden');
    localStorage.setItem('zylo_ios_hint_dismissed', '1');
  });

  // Initial Load
  if (state.queueState?.tracks?.length) {
    queue = state.queueState.tracks.slice();
    currentIndex = Math.max(0, Math.min(state.queueState.index ?? 0, queue.length - 1));
    syncTrackChrome(queue[currentIndex], { deferHeavy: false });
    updateMediaSession(queue[currentIndex]);
  }
  syncShuffleButtons();
  syncPlayButtons();
  syncLikeButton();
  syncRepeatButton();
  renderJumpBack();
  renderLibraryCounts();
  fetch('/api/trending')
    .then((r) => r.json())
    .then((d) => {
      renderCarousel('homeBollywood', d.bollywood || []);
      renderCarousel('homePunjabi', d.punjabi || []);
      renderCarousel('homeGlobal', d.global || []);
      renderCarousel('homeIndie', d.indie || []);
    })
    .catch(() => {});

  const urlQuery = new URLSearchParams(window.location.search).get('q');
  if (urlQuery && urlQuery.trim()) {
    const searchTabBtn = document.querySelector('.tab-item[data-tab="search"]');
    if (searchTabBtn) searchTabBtn.click();
    $('searchInput').value = urlQuery.trim();
    $('searchInput').dispatchEvent(new Event('input', { bubbles: true }));
  }

  if ('serviceWorker' in navigator) {
    navigator.serviceWorker.register('/sw.js').then((reg) => reg.update().catch(() => {})).catch(() => {});
  }
})();
