'use strict';

const express = require('express');
const cors = require('cors');
const path = require('path');
const Soundcloud = require('soundcloud.ts').default;

const PORT = Number(process.env.PORT || 8080);
const HOST = process.env.K_SERVICE ? '0.0.0.0' : '127.0.0.1';

const app = express();
app.use(cors());
app.use(express.json({ limit: '2mb' }));
app.use(express.static(path.join(__dirname, 'public'), {
  maxAge: '1h',
  setHeaders(res, filePath) {
    if (filePath.endsWith('sw.js') || filePath.endsWith('index.html')) {
      res.setHeader('Cache-Control', 'no-cache');
    }
  },
}));

const sc = new Soundcloud();

const SAAVN_MIRRORS = [
  'https://jiosavan-api-with-playlist.vercel.app/api/search/songs',
];
const SAAVN_SONG_BASES = [
  'https://jiosavan-api-with-playlist.vercel.app/api/songs',
];
const SAAVN_DIRECT_API = 'https://www.jiosaavn.com/api.php';

const UNWANTED_MODIFIERS = [
  'cover', 'slowed', 'reverb', '8d', 'live', 'karaoke', 'instrumental',
  'ringtone', 'lofi', 'lo-fi', 'lo fi', 'remix', 'sped up', 'speed up',
  'nightcore', 'tribute', 'mashup', 'bgm', 'female version', 'male version',
  'reprise', 'unplugged', 'acoustic', 'sad version', 'down pitched',
  'downpitched', 'flip', 'vocals only', 'acapella', 'percussion',
  're-upload', 'reupload', 'slowed version',
];

const ALLOWED_PROXY_SUFFIXES = [
  '.saavncdn.com',
  '.sndcdn.com',
  '.soundcloud.cloud',
  '.soundcloud.com',
  '.archive.org',
];

// Lightweight in-memory TTL cache to keep responses fast and polite to upstream APIs.
const cache = new Map();
function cacheGet(key) {
  const entry = cache.get(key);
  if (!entry) return null;
  if (Date.now() > entry.exp) {
    cache.delete(key);
    return null;
  }
  return entry.val;
}
function cacheSet(key, val, ttlMs) {
  if (cache.size > 400) {
    const firstKey = cache.keys().next().value;
    if (firstKey) cache.delete(firstKey);
  }
  cache.set(key, { val, exp: Date.now() + ttlMs });
}

function unescapeHtml(str) {
  return String(str || '')
    .replace(/&amp;/g, '&')
    .replace(/&quot;/g, '"')
    .replace(/&#039;/g, "'")
    .replace(/&apos;/g, "'")
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>');
}

function stripSubtitle(raw) {
  return String(raw || '')
    .replace(/\s*\([^)]*(feat|ft|from|ost|original motion picture|version|remaster|single|edit)[^)]*\)/gi, '')
    .replace(/\s*\[[^\]]*(feat|ft|from|ost|original motion picture|version|remaster|single|edit)[^\]]*\]/gi, '')
    .replace(/\s*[-–|]\s*(from|ost|remaster|single|bonus|original motion picture).*$/gi, '')
    .trim();
}

function normalizeText(raw) {
  return String(raw || '')
    .toLowerCase()
    .replace(/&amp;/g, 'and')
    .replace(/&/g, 'and')
    .replace(/[^\p{L}\p{N}\s]/gu, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

function splitArtistTokens(raw) {
  const trimmed = String(raw || '').trim().toLowerCase();
  if (!trimmed || trimmed === 'unknown artist') return [];
  return [...new Set(
    String(raw)
      .split(/[,&/;]|\bfeat\.?\b|\bft\.?\b|\band\b|\bx\b/i)
      .map(normalizeText)
      .filter((t) => t.length >= 2),
  )];
}

function primaryArtist(raw) {
  const tokens = splitArtistTokens(raw);
  return tokens[0] || String(raw || '').trim();
}

function containsWholePhrase(haystack, needle) {
  if (!haystack || !needle) return false;
  return ` ${haystack} `.includes(` ${needle} `);
}

function hasKnownArtist(raw) {
  const s = String(raw || '').trim().toLowerCase();
  return s.length > 0 && s !== 'unknown artist';
}

function scoreTrackMatch({ candTitle, candArtists, candAlbum = '', durSec = 0, has320 = false, targetTitle, targetArtist, targetAlbum = '', targetDur = 0, relaxed = false, allowArtistInTitle = false }) {
  const tTitle = normalizeText(stripSubtitle(targetTitle));
  const cTitle = normalizeText(stripSubtitle(candTitle));
  const cArt = normalizeText(candArtists);
  const tAlbum = normalizeText(stripSubtitle(targetAlbum));
  const cAlbum = normalizeText(stripSubtitle(candAlbum));
  const userText = `${normalizeText(targetArtist)} ${normalizeText(targetTitle)} ${normalizeText(targetAlbum)}`;
  const artistTokens = splitArtistTokens(targetArtist);

  let score = 0;
  if (cTitle === tTitle && tTitle) {
    score += 75;
  } else if (tTitle && cTitle && (containsWholePhrase(cTitle, tTitle) || containsWholePhrase(tTitle, cTitle))) {
    score += relaxed ? 50 : 34;
  } else {
    const qToks = new Set(tTitle.split(' ').filter((w) => w.length >= 2));
    const cToks = new Set(cTitle.split(' ').filter((w) => w.length >= 2));
    if (qToks.size && cToks.size) {
      let overlap = 0;
      for (const w of qToks) if (cToks.has(w)) overlap += 1;
      if ((overlap / qToks.size) >= 0.75) {
        score += relaxed ? 38 : 16;
      } else {
        // Never allow a completely different song title to win via duration/artist coincidence
        return { score: -999, artistMatched: false };
      }
    } else {
      return { score: -999, artistMatched: false };
    }
  }

  let artistMatched = false;
  let matchedCount = 0;
  for (const tok of artistTokens) {
    if (containsWholePhrase(cArt, tok) || (allowArtistInTitle && containsWholePhrase(cTitle, tok))) {
      artistMatched = true;
      matchedCount += 1;
    }
  }
  if (artistMatched) {
    score += 60 + (matchedCount > 1 ? 15 : 0);
  } else if (artistTokens.length) {
    score -= relaxed ? 80 : 120;
  }

  if (tAlbum.length >= 3 && cAlbum.length >= 3 && (containsWholePhrase(cAlbum, tAlbum) || containsWholePhrase(tAlbum, cAlbum))) {
    score += 25;
  }

  const rawLower = `${String(candTitle).toLowerCase()} ${String(candAlbum).toLowerCase()}`;
  for (const term of UNWANTED_MODIFIERS) {
    if (rawLower.includes(term) && !userText.includes(term)) {
      return { score: -999, artistMatched: false };
    }
  }

  if (durSec > 0 && targetDur > 0) {
    const diff = Math.abs(durSec - targetDur);
    if (diff > 25) return { score: -999, artistMatched: false };
    if (diff <= 2) score += 65;
    else if (diff <= 5) score += 50;
    else if (diff <= 12) score += relaxed ? 25 : 18;
    else score += relaxed ? 0 : -25;
  }

  if (has320) score += 6;
  return { score, artistMatched };
}

async function fetchJson(url, options = {}, timeoutMs = 6000) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    const res = await fetch(url, {
      ...options,
      signal: controller.signal,
      headers: {
        'User-Agent': 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15',
        ...(options.headers || {}),
      },
    });
    if (!res.ok) throw new Error(`HTTP ${res.status}`);
    return await res.json();
  } finally {
    clearTimeout(timer);
  }
}

function extractSaavnArtists(item) {
  const primary = item?.artists?.primary;
  if (Array.isArray(primary) && primary.length) {
    return primary.map((a) => unescapeHtml(a?.name || '')).filter(Boolean).join(', ');
  }
  return unescapeHtml(item?.primaryArtists || item?.primary_artists || '');
}

function extractSaavnArt(item) {
  const images = item?.image;
  if (Array.isArray(images) && images.length) {
    const last = images[images.length - 1];
    return String(last?.url || last?.link || '').replace('150x150', '500x500');
  }
  return String(item?.image || '').replace('150x150', '500x500');
}

function mapSaavnTrack(item) {
  return {
    id: `sv_${item.id}`,
    title: unescapeHtml(item.name || item.song || '').trim(),
    artist: extractSaavnArtists(item) || 'Unknown Artist',
    album: unescapeHtml(typeof item.album === 'object' ? item.album?.name : item.album || ''),
    artworkUrl: extractSaavnArt(item),
    duration: Number(item.duration) || 0,
    year: Number(item.year) || 0,
    language: String(item.language || '').trim().toLowerCase(),
    playCount: Number(item.playCount || item.play_count) || 0,
    source: 'saavn',
  };
}

function pickSaavnDownloadUrl(downloads, quality = 'high', rejectLow96 = false) {
  if (!Array.isArray(downloads) || !downloads.length) return null;
  const parsed = [];
  for (const d of downloads) {
    const url = String(d?.url || d?.link || '').trim();
    if (!url) continue;
    const kbps = Number(String(d?.quality || '').replace(/[^0-9]/g, '')) || 160;
    if (rejectLow96 && (kbps <= 96 || url.toLowerCase().includes('_96.mp4'))) continue;
    parsed.push({ url, kbps });
  }
  if (!parsed.length) return null;
  if (quality === 'saver') {
    const reliable = parsed.filter((x) => x.kbps >= 48);
    const pool = reliable.length ? reliable : parsed;
    pool.sort((a, b) => a.kbps - b.kbps);
    return pool[0];
  }
  parsed.sort((a, b) => b.kbps - a.kbps);
  return parsed[0];
}

async function searchSaavnRaw(query, limit = 15) {
  for (const base of SAAVN_MIRRORS) {
    try {
      const url = `${base}?query=${encodeURIComponent(query)}&limit=${limit}`;
      const json = await fetchJson(url, {}, 5500);
      const results = json?.data?.results;
      if (Array.isArray(results) && results.length) return results;
    } catch {}
  }
  try {
    const url = `${SAAVN_DIRECT_API}?__call=search.getResults&q=${encodeURIComponent(query)}&_format=json&_marker=0&n=${limit}`;
    const json = await fetchJson(url, {}, 5500);
    if (Array.isArray(json?.results) && json.results.length) {
      return json.results.map((r) => ({ ...r, name: r.song, _isDirect: true }));
    }
  } catch {}
  return [];
}

async function searchItunes(query, limit = 15) {
  try {
    const url = `https://itunes.apple.com/search?term=${encodeURIComponent(query)}&media=music&entity=song&country=IN&limit=${limit}`;
    const json = await fetchJson(url, {}, 6000);
    return (json?.results || []).map((r) => ({
      id: `it_${r.trackId}`,
      title: String(r.trackName || '').trim(),
      artist: String(r.artistName || 'Unknown Artist').trim(),
      album: String(r.collectionName || '').trim(),
      artworkUrl: String(r.artworkUrl100 || '').replace('100x100bb', '600x600bb'),
      duration: Math.round((Number(r.trackTimeMillis) || 0) / 1000),
      source: 'itunes',
    })).filter((t) => t.title);
  } catch {
    return [];
  }
}

async function searchDeezer(query, limit = 12) {
  try {
    const url = `https://api.deezer.com/search/track?q=${encodeURIComponent(query)}&limit=${limit}`;
    const json = await fetchJson(url, {}, 6000);
    return (json?.data || []).map((r) => ({
      id: `dz_${r.id}`,
      title: String(r.title || '').trim(),
      artist: String(r.artist?.name || 'Unknown Artist').trim(),
      album: String(r.album?.title || '').trim(),
      artworkUrl: String(r.album?.cover_xl || r.album?.cover_big || r.album?.cover_medium || ''),
      duration: Number(r.duration) || 0,
      source: 'deezer',
    })).filter((t) => t.title);
  } catch {
    return [];
  }
}

function mergeAndRankTracks(query, lists, limit = 20) {
  const qNorm = normalizeText(query);
  const qTokens = new Set(qNorm.split(' ').filter((w) => w.length >= 2));
  const seen = new Set();
  const scored = [];

  for (const list of lists) {
    for (const track of list) {
      const key = `${normalizeText(stripSubtitle(track.title))}::${normalizeText(primaryArtist(track.artist))}::${Math.floor((track.duration || 0) / 6)}`;
      if (seen.has(key)) continue;
      seen.add(key);

      const tNorm = normalizeText(stripSubtitle(track.title));
      const aNorm = normalizeText(track.artist);
      const full = `${tNorm} ${aNorm}`;
      let score = 0;
      if (tNorm === qNorm && qNorm) score += 120;
      else if (qNorm && tNorm.startsWith(qNorm)) score += 80;
      else if (qNorm && containsWholePhrase(tNorm, qNorm)) score += 65;
      else if (qNorm && aNorm === qNorm) score += 55;

      if (qTokens.size) {
        let hit = 0;
        for (const tok of qTokens) if (containsWholePhrase(full, tok)) hit += 1;
        score += (hit / qTokens.size) * 60;
      }

      if (track.source === 'saavn') score += 10;
      if (track.source === 'itunes') score += 8;

      const lower = track.title.toLowerCase();
      for (const term of ['lofi', 'lo-fi', 'slowed', 'reverb', '8d', 'karaoke', 'cover']) {
        if (lower.includes(term) && !qNorm.includes(term)) score -= 22;
      }
      scored.push({ track, score });
    }
  }
  scored.sort((a, b) => b.score - a.score);
  return scored.slice(0, limit).map((x) => x.track);
}

async function resolveSaavnById(songId, quality) {
  for (const base of SAAVN_SONG_BASES) {
    try {
      const json = await fetchJson(`${base}/${encodeURIComponent(songId)}`, {}, 5000);
      const data = json?.data;
      const item = Array.isArray(data) ? data[0] : data;
      if (!item) continue;
      const picked =
        pickSaavnDownloadUrl(item.downloadUrl, quality, quality === 'high') ||
        pickSaavnDownloadUrl(item.downloadUrl, quality, false);
      if (picked) {
        return {
          url: `/api/audio-proxy?url=${encodeURIComponent(picked.url)}`,
          directUrl: picked.url,
          format: 'm4a',
          bitrateKbps: picked.kbps,
          duration: Number(item.duration) || 0,
          artworkUrl: extractSaavnArt(item) || '',
          album: unescapeHtml(typeof item.album === 'object' ? item.album?.name : item.album || ''),
          isHls: false,
          source: 'saavn',
        };
      }
    } catch {}
  }
  return null;
}

async function resolveSaavnByQuery({ title, artist, album, duration, quality }) {
  const cleanTitle = stripSubtitle(title);
  const pArtist = primaryArtist(artist);
  const knownArtist = hasKnownArtist(artist);
  const queries = [...new Set([
    pArtist ? `${cleanTitle} ${pArtist}`.trim() : '',
    artist ? `${artist} ${title}`.trim() : '',
    !knownArtist ? cleanTitle : '',
  ].filter(Boolean))];

  const seenIds = new Set();
  const all = [];
  for (const q of queries) {
    const raw = await searchSaavnRaw(q, 15);
    for (const item of raw) {
      if (item.id && !seenIds.has(item.id)) {
        seenIds.add(item.id);
        all.push(item);
      }
    }
    if (all.length && q === queries[0]) {
      const strict = pickFromSaavnList(all, { title, artist, album, duration, quality, relaxed: false });
      if (strict) return strict;
    }
  }
  if (!all.length) return null;
  return (
    pickFromSaavnList(all, { title, artist, album, duration, quality, relaxed: false }) ||
    pickFromSaavnList(all, { title, artist, album, duration, quality, relaxed: true })
  );
}

function pickFromSaavnList(items, { title, artist, album, duration, quality, relaxed }) {
  const knownArtist = hasKnownArtist(artist);
  const scored = items.map((item) => {
    const candTitle = unescapeHtml(item.name || item.song || '');
    const candArtists = extractSaavnArtists(item);
    const candAlbum = unescapeHtml(typeof item.album === 'object' ? item.album?.name : item.album || '');
    const durSec = Number(item.duration) || 0;
    const downloads = Array.isArray(item.downloadUrl) ? item.downloadUrl : [];
    const has320 = downloads.some((d) => String(d?.quality || '').includes('320')) || item['320kbps'] === 'true';
    const res = scoreTrackMatch({
      candTitle,
      candArtists,
      candAlbum,
      durSec,
      has320,
      targetTitle: title,
      targetArtist: artist,
      targetAlbum: album,
      targetDur: duration,
      relaxed,
    });
    return { item, ...res };
  }).sort((a, b) => b.score - a.score);

  for (const cand of scored.slice(0, 4)) {
    if (knownArtist) {
      if (!cand.artistMatched) continue;
      if (relaxed ? cand.score < 55 : cand.score < 85) continue;
    } else if (relaxed ? cand.score < 45 : cand.score < 65) {
      continue;
    }
    if (cand.item._isDirect) {
      // Direct fallback requires generateAuthToken
      continue;
    }
    const picked = pickSaavnDownloadUrl(cand.item.downloadUrl, quality, !relaxed && quality === 'high');
    if (!picked) continue;
    return {
      url: `/api/audio-proxy?url=${encodeURIComponent(picked.url)}`,
      directUrl: picked.url,
      format: 'm4a',
      bitrateKbps: picked.kbps,
      duration: Number(cand.item.duration) || 0,
      artworkUrl: extractSaavnArt(cand.item) || '',
      album: unescapeHtml(typeof cand.item.album === 'object' ? cand.item.album?.name : cand.item.album || ''),
      isHls: false,
      source: 'saavn',
    };
  }
  return null;
}

function extractSoundCloudArt(track) {
  const raw = String(track?.artwork_url || track?.user?.avatar_url || '').trim();
  if (!raw || raw.includes('default_avatar')) return '';
  return raw.replace('-large', '-t500x500');
}

async function resolveSoundCloud({ title, artist, album, duration }) {
  try {
    const cleanTitle = stripSubtitle(title);
    const pArtist = primaryArtist(artist);
    const knownArtist = hasKnownArtist(artist);
    const q = pArtist ? `${cleanTitle} ${pArtist}`.trim() : cleanTitle;
    if (!q) return null;

    const res = await sc.tracks.search({ q, limit: 8 });
    const list = res?.collection || [];
    if (!list.length) return null;

    const ranked = list.map((t) => {
      const durSec = Math.round((Number(t.duration) || 0) / 1000);
      const s = scoreTrackMatch({
        candTitle: t.title || '',
        candArtists: `${t.user?.username || ''} ${t.title || ''}`,
        candAlbum: '',
        durSec,
        has320: false,
        targetTitle: title,
        targetArtist: artist,
        targetAlbum: album,
        targetDur: duration,
        relaxed: true,
      });
      // Strongly prefer full tracks (> 60s) over 30-second Go+ previews.
      const fullBonus = durSec >= 60 ? 35 : -120;
      return { track: t, score: s.score + fullBonus, artistMatched: s.artistMatched, durSec };
    }).sort((a, b) => b.score - a.score);

    for (const cand of ranked.slice(0, 8)) {
      if (cand.durSec < 50) continue;
      if (knownArtist && !cand.artistMatched) continue;
      if (cand.score < 60) continue;
      // If we don't know target duration yet, reject wildly suspicious fan uploads (> 50s off)
      if (!duration && cand.durSec > 260) {
        const up = String(cand.track.user?.username || '').toLowerCase();
        const pArt = primaryArtist(artist).toLowerCase();
        if (!pArt || !up.includes(pArt)) continue;
      }

      const artUrl = extractSoundCloudArt(cand.track);
      const hls = await sc.util.streamLink(cand.track.permalink_url, 'hls').catch(() => null);
      if (hls && typeof hls === 'string' && !hls.includes('/preview/')) {
        return {
          url: hls,
          directUrl: hls,
          format: 'm3u8',
          bitrateKbps: 96,
          duration: cand.durSec,
          artworkUrl: artUrl,
          isHls: true,
          source: 'soundcloud',
        };
      }
      const prog = await sc.util.streamLink(cand.track.permalink_url, 'progressive').catch(() => null);
      if (prog && typeof prog === 'string' && !prog.includes('/preview/')) {
        return {
          url: `/api/audio-proxy?url=${encodeURIComponent(prog)}`,
          directUrl: prog,
          format: 'mp3',
          bitrateKbps: 128,
          duration: cand.durSec,
          artworkUrl: artUrl,
          isHls: false,
          source: 'soundcloud',
        };
      }
    }
  } catch (e) {
    console.warn('[ZyloWeb] SoundCloud fallback error:', e.message);
  }
  return null;
}

function parseArchiveDuration(raw) {
  const s = String(raw || '').trim();
  if (!s) return 0;
  if (s.includes(':')) {
    const parts = s.split(':').map((p) => Number(p));
    if (parts.some((n) => !Number.isFinite(n) || n < 0)) return 0;
    if (parts.length === 2) return Math.round(parts[0] * 60 + parts[1]);
    if (parts.length === 3) return Math.round(parts[0] * 3600 + parts[1] * 60 + parts[2]);
  }
  const n = Number(s);
  return Number.isFinite(n) && n > 0 ? Math.round(n) : 0;
}

async function resolveArchiveOrg({ title, artist, album, duration, quality = 'high' }) {
  try {
    const cleanTitle = stripSubtitle(title);
    const pArtist = primaryArtist(artist);
    const knownArtist = hasKnownArtist(artist);
    if (!cleanTitle) return null;

    // Build focused Lucene query matching exact title words + primary artist when known
    const tWords = normalizeText(cleanTitle).split(' ').filter((w) => w.length >= 2).slice(0, 5);
    if (!tWords.length) return null;
    const titleClause = tWords.map((w) => `title:(${encodeURIComponent(w)})`).join('+AND+');
    const aWord = pArtist ? normalizeText(pArtist).split(' ').filter((w) => w.length >= 2)[0] : '';
    const q = aWord ? `(${titleClause})+AND+(${encodeURIComponent(aWord)})+AND+mediatype:audio` : `(${titleClause})+AND+mediatype:audio`;

    const searchUrl = `https://archive.org/advancedsearch.php?q=${q}&fl[]=identifier,title,creator,downloads&sort[]=downloads+desc&rows=8&output=json`;
    const searchJson = await fetchJson(searchUrl, {}, 5000);
    const docs = Array.isArray(searchJson?.response?.docs) ? searchJson.response.docs : [];
    if (!docs.length) return null;

    const ranked = docs.map((d) => {
      const candTitle = String(d.title || '');
      const candArtists = `${String(d.creator || '')} ${candTitle}`;
      const s = scoreTrackMatch({
        candTitle,
        candArtists,
        candAlbum: '',
        durSec: 0,
        has320: false,
        targetTitle: title,
        targetArtist: artist,
        targetAlbum: album,
        targetDur: 0,
        relaxed: true,
      });
      return { id: String(d.identifier || ''), title: candTitle, creator: String(d.creator || ''), score: s.score, artistMatched: s.artistMatched };
    }).sort((a, b) => b.score - a.score);

    for (const cand of ranked.slice(0, 4)) {
      if (!cand.id) continue;
      if (knownArtist && !cand.artistMatched) continue;
      if (cand.score < 50) continue;

      let meta;
      try {
        meta = await fetchJson(`https://archive.org/metadata/${encodeURIComponent(cand.id)}`, {}, 5000);
      } catch {
        continue;
      }
      const files = Array.isArray(meta?.files) ? meta.files : [];
      const audioFiles = files.filter((f) => /\.(mp3|m4a|ogg)$/i.test(String(f?.name || '')));
      if (!audioFiles.length) continue;

      // Score individual audio files inside the item (strict duration match + format preference)
      const candidates = audioFiles.map((f) => {
        const name = String(f.name || '');
        const lower = name.toLowerCase();
        const durSec = parseArchiveDuration(f.length);
        const bitrateKbps = Number(String(f.bitrate || '').replace(/[^0-9]/g, '')) || 128;
        const fScore = scoreTrackMatch({
          candTitle: name.replace(/\.(mp3|m4a|ogg)$/i, '').replace(/[_-]+/g, ' '),
          candArtists: `${cand.creator} ${cand.title} ${name}`,
          candAlbum: '',
          durSec,
          has320: bitrateKbps >= 192,
          targetTitle: title,
          targetArtist: artist,
          targetAlbum: album,
          targetDur: duration,
          relaxed: true,
        });
        const ext = lower.endsWith('.m4a') ? 'm4a' : lower.endsWith('.ogg') ? 'ogg' : 'mp3';
        // Prefer MP3/M4A for universal iOS Safari Audio/Range/Dynamic Island support
        const fmtBonus = ext === 'mp3' ? 20 : ext === 'm4a' ? 18 : -10;
        const sizeBytes = Number(f.size) || 0;
        const sizePenalty = sizeBytes > 25 * 1024 * 1024 ? -40 : 0;
        return { name, ext, durSec, bitrateKbps, score: fScore.score + fmtBonus + sizePenalty };
      }).filter((x) => {
        if (x.score < 20) return false;
        if (x.durSec > 0 && x.durSec < 50) return false;
        if (duration > 0 && x.durSec > 0 && Math.abs(x.durSec - duration) > 20) return false;
        return true;
      });

      if (!candidates.length) continue;
      candidates.sort((a, b) => {
        if (quality === 'saver') return a.bitrateKbps - b.bitrateKbps;
        return b.score - a.score;
      });

      const best = candidates[0];
      const encodedName = best.name.split('/').map((seg) => encodeURIComponent(seg)).join('/');
      const directUrl = `https://archive.org/download/${encodeURIComponent(cand.id)}/${encodedName}`;
      return {
        url: `/api/audio-proxy?url=${encodeURIComponent(directUrl)}`,
        directUrl,
        format: best.ext,
        bitrateKbps: best.bitrateKbps || 160,
        duration: best.durSec || duration || 0,
        artworkUrl: '',
        isHls: false,
        source: 'archive',
      };
    }
  } catch (e) {
    console.warn('[ZyloWeb] Archive.org fallback error:', e.message);
  }
  return null;
}

function parseYtDuration(raw) {
  const parts = String(raw || '').trim().split(':').map((p) => Number(p));
  if (!parts.length || parts.some((n) => !Number.isFinite(n) || n < 0)) return 0;
  if (parts.length === 2) return parts[0] * 60 + parts[1];
  if (parts.length === 3) return parts[0] * 3600 + parts[1] * 60 + parts[2];
  return parts[0] || 0;
}

function collectVideoRenderers(node, out = []) {
  if (!node || typeof node !== 'object') return out;
  if (node.videoRenderer && node.videoRenderer.videoId) {
    out.push(node.videoRenderer);
    return out;
  }
  if (Array.isArray(node)) {
    for (const item of node) collectVideoRenderers(item, out);
  } else {
    for (const k of Object.keys(node)) collectVideoRenderers(node[k], out);
  }
  return out;
}

async function resolveYouTubeEmbed({ title, artist, album, duration }) {
  try {
    const cleanTitle = stripSubtitle(title);
    const pArtist = primaryArtist(artist);
    const knownArtist = hasKnownArtist(artist);
    const q = pArtist ? `${cleanTitle} ${pArtist}`.trim() : cleanTitle;
    if (!q) return null;

    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 5500);
    let data;
    try {
      const resp = await fetch('https://www.youtube.com/youtubei/v1/search?prettyPrint=false', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', 'User-Agent': 'Mozilla/5.0' },
        body: JSON.stringify({
          context: { client: { clientName: 'WEB', clientVersion: '2.20250101.00.00', hl: 'en', gl: 'IN' } },
          query: q,
        }),
        signal: controller.signal,
      });
      if (!resp.ok) return null;
      data = await resp.json();
    } finally {
      clearTimeout(timer);
    }

    const renderers = collectVideoRenderers(data).slice(0, 14);
    if (!renderers.length) return null;

    const ranked = renderers.map((v) => {
      const vTitle = v.title?.runs?.map((r) => r.text).join('') || '';
      const vChannel = v.ownerText?.runs?.[0]?.text || '';
      const durSec = parseYtDuration(v.lengthText?.simpleText || '');
      const s = scoreTrackMatch({
        candTitle: vTitle,
        candArtists: `${vChannel} ${vTitle}`,
        candAlbum: '',
        durSec,
        has320: false,
        targetTitle: title,
        targetArtist: artist,
        targetAlbum: album,
        targetDur: duration,
        relaxed: true,
      });
      let bonus = 0;
      const chLow = vChannel.toLowerCase();
      const tLow = vTitle.toLowerCase();
      if (chLow.includes('topic')) bonus += 45;
      if (pArtist && chLow.includes(pArtist.toLowerCase())) bonus += 40;
      if (tLow.includes('official audio') || tLow.includes('official song')) bonus += 28;
      if (tLow.includes('lyrics')) bonus += 16;
      if (durSec > 0 && duration > 0 && Math.abs(durSec - duration) <= 5) bonus += 35;
      if (durSec < 60 || durSec > 600) bonus -= 200;
      return { videoId: v.videoId, title: vTitle, channel: vChannel, durSec, score: s.score + bonus, artistMatched: s.artistMatched };
    }).sort((a, b) => b.score - a.score);

    const best = ranked.find((r) => r.videoId && r.durSec >= 60 && r.score >= 30 && (!knownArtist || r.artistMatched));
    if (!best) return null;

    return {
      url: `yt:${best.videoId}`,
      videoId: best.videoId,
      duration: best.durSec,
      artworkUrl: `https://i.ytimg.com/vi/${best.videoId}/hqdefault.jpg`,
      isHls: false,
      isEmbed: true,
      bitrateKbps: 160,
      source: 'youtube_embed',
    };
  } catch (e) {
    console.warn('[ZyloWeb] YouTube embed fallback error:', e.message);
    return null;
  }
}

// ---------------------------------------------------------------------------
// API Routes
// ---------------------------------------------------------------------------

app.get('/api/health', (req, res) => {
  res.json({ ok: true, app: 'Zylo Web', version: '2.0.1', author: 'ayushtarani' });
});

const JUNK_HOME_TERMS = [
  'trending', 'top hits', 'love songs', 'jukebox', 'non stop', 'non-stop',
  'mashup', 'lofi', 'lo-fi', 'slowed', 'reverb', '8d', 'karaoke',
  'instrumental', 'ringtone', 'bgm', 'compilation', 'best of', 'mega mix',
  'megamix', 'dj mix', 'dj remix', 'party mix', 'remix', 'sped up', 'nightcore', 'cover',
  'tribute', 'workout mix', 'sad songs', 'sad version', 'female version', 'male version',
  'romantic hits', 'playlist', 'vol.', 'vol ', 'status', 'whatsapp', 'dialogue',
  'podcast', 'bhajan', 'aarti', 'chalisa', 'kirtan',
  'christmas', 'jingle', 'holiday', 'santa', 'noel', 'carol', 'navidad',
  'feliz', 'sleigh', 'mistletoe', 'underneath the tree', 'my only wish',
  'arabic version', 'telugu', 'tamil', 'malayalam', 'kannada', 'unplugged',
  'reprise', 'acoustic version',
];

function cleanDisplayTitle(raw) {
  return unescapeHtml(raw || '')
    .replace(/\s*\([^)]*(?:from|ost|original motion picture|soundtrack|motion picture)[^)]*\)/gi, '')
    .replace(/\s*\[[^\]]*(?:from|ost|original motion picture|soundtrack|motion picture)[^\]]*\]/gi, '')
    .replace(/\s*-\s*(?:from|ost|original motion picture).*$/gi, '')
    .replace(/\s*\|\s*coke studio.*$/gi, '')
    .replace(/\s+/g, ' ')
    .trim();
}

function isJunkHomeTrack(track) {
  if (!track || !track.title || !track.artworkUrl) return true;
  if (track.duration && (track.duration < 95 || track.duration > 540)) return true;
  const hay = `${track.title} ${track.album || ''}`.toLowerCase();
  if (JUNK_HOME_TERMS.some((term) => hay.includes(term))) return true;
  // Reject very messy placeholder titles
  if (/^\W+$/.test(track.title) || track.title.length > 72) return true;
  return false;
}

function interleaveLists(lists) {
  const out = [];
  const maxLen = Math.max(0, ...lists.map((l) => l.length));
  for (let i = 0; i < maxLen; i++) {
    for (const list of lists) {
      if (i < list.length) out.push(list[i]);
    }
  }
  return out;
}

function curateHomeShelf(candidates, limit = 12, maxPerArtist = 2) {
  const seenTitles = new Set();
  const seenArt = new Set();
  const artistCounts = new Map();
  const out = [];

  for (const raw of candidates) {
    if (isJunkHomeTrack(raw)) continue;
    const cleanTitle = cleanDisplayTitle(raw.title);
    if (!cleanTitle) continue;
    const baseTitle = cleanTitle.replace(/\([^)]*\)/g, '').replace(/\[[^\]]*\]/g, '').trim();
    const titleKey = normalizeText(baseTitle || cleanTitle);
    const artKey = String(raw.artworkUrl).split('?')[0].toLowerCase();
    const pArtist = normalizeText(primaryArtist(raw.artist));

    if (!titleKey || seenTitles.has(titleKey)) continue;
    if (seenArt.has(artKey)) continue;
    if (pArtist && (artistCounts.get(pArtist) || 0) >= maxPerArtist) continue;

    seenTitles.add(titleKey);
    seenArt.add(artKey);
    if (pArtist) artistCounts.set(pArtist, (artistCounts.get(pArtist) || 0) + 1);
    out.push({ ...raw, title: cleanTitle });
    if (out.length >= limit) break;
  }
  return out;
}

async function fetchDeezerChart(limit = 28) {
  try {
    const json = await fetchJson(`https://api.deezer.com/chart/0/tracks?limit=${limit}`, {}, 6000);
    return (json?.data || []).map((r) => ({
      id: `dz_${r.id}`,
      title: String(r.title || '').trim(),
      artist: String(r.artist?.name || 'Unknown Artist').trim(),
      album: String(r.album?.title || '').trim(),
      artworkUrl: String(r.album?.cover_xl || r.album?.cover_big || r.album?.cover_medium || ''),
      duration: Number(r.duration) || 0,
      source: 'deezer',
    })).filter((t) => t.title && t.artworkUrl);
  } catch {
    return [];
  }
}

async function fetchItunesUsRss(limit = 25) {
  try {
    const json = await fetchJson(`https://itunes.apple.com/us/rss/topsongs/limit=${limit}/json`, {}, 6000);
    return (json?.feed?.entry || []).map((e) => {
      const images = e['im:image'] || [];
      const bestImg = images.length ? String(images[images.length - 1]?.label || '').replace(/\d+x\d+bb/, '600x600bb') : '';
      return {
        id: `it_${e.id?.attributes?.['im:id'] || Math.random()}`,
        title: String(e['im:name']?.label || '').trim(),
        artist: String(e['im:artist']?.label || 'Unknown Artist').trim(),
        album: String(e['im:collection']?.['im:name']?.label || '').trim(),
        artworkUrl: bestImg,
        duration: 0,
        source: 'itunes',
      };
    }).filter((t) => t.title && t.artworkUrl);
  } catch {
    return [];
  }
}

async function fetchItunesInRss(limit = 25) {
  try {
    const json = await fetchJson(`https://itunes.apple.com/in/rss/topsongs/limit=${limit}/json`, {}, 6000);
    return (json?.feed?.entry || []).map((e) => {
      const images = e['im:image'] || [];
      const bestImg = images.length ? String(images[images.length - 1]?.label || '').replace(/\d+x\d+bb/, '600x600bb') : '';
      return {
        id: `it_${e.id?.attributes?.['im:id'] || Math.random()}`,
        title: String(e['im:name']?.label || '').trim(),
        artist: String(e['im:artist']?.label || 'Unknown Artist').trim(),
        album: String(e['im:collection']?.['im:name']?.label || '').trim(),
        artworkUrl: bestImg,
        duration: 0,
        source: 'itunes',
      };
    }).filter((t) => t.title && t.artworkUrl);
  } catch {
    return [];
  }
}

async function fetchSaavnChart(listId, limit = 25) {
  try {
    const url = `${SAAVN_DIRECT_API}?__call=playlist.getDetails&listid=${encodeURIComponent(listId)}&_format=json&_marker=0&api_version=4`;
    const json = await fetchJson(url, {}, 6000);
    const list = Array.isArray(json?.list) ? json.list : [];
    return list.slice(0, limit).map((item) => {
      const primary = item?.more_info?.artistMap?.primary_artists;
      const artistStr = Array.isArray(primary) && primary.length
        ? primary.map((a) => unescapeHtml(a?.name || '')).filter(Boolean).join(', ')
        : unescapeHtml(item?.subtitle || '');
      const img = String(item?.image || '').replace('150x150', '500x500').replace('50x50', '500x500');
      return {
        id: `sv_${item.id}`,
        title: unescapeHtml(item.title || item.song || '').trim(),
        artist: artistStr || 'Unknown Artist',
        album: unescapeHtml(item?.more_info?.album || ''),
        artworkUrl: img,
        duration: Number(item?.more_info?.duration || item?.duration) || 0,
        source: 'saavn',
      };
    }).filter((t) => t.id !== 'sv_undefined' && t.title && t.artworkUrl);
  } catch {
    return [];
  }
}

async function fetchArtistShelf(artistQueries, perArtist = 6, shelfLimit = 12) {
  const results = await Promise.all(
    artistQueries.map(async (q) => {
      const raw = await searchSaavnRaw(q, perArtist);
      return raw
        .map(mapSaavnTrack)
        .filter((t) => !isJunkHomeTrack(t))
        .filter((t) => normalizeText(t.artist).includes(normalizeText(q.split(' ')[0])));
    }),
  );
  return curateHomeShelf(interleaveLists(results), shelfLimit, 2);
}

app.get('/api/search', async (req, res) => {
  const q = String(req.query.q || '').trim();
  const limit = Math.min(Math.max(Number(req.query.limit) || 20, 1), 30);
  if (!q) return res.json({ tracks: [] });

  const key = `search:${q.toLowerCase()}:${limit}`;
  const cached = cacheGet(key);
  if (cached) return res.json(cached);

  const [saavnRaw, itunes, deezer] = await Promise.all([
    searchSaavnRaw(q, limit),
    searchItunes(q, limit),
    searchDeezer(q, limit),
  ]);
  const saavn = saavnRaw.map(mapSaavnTrack).filter((t) => t.title);
  const tracks = mergeAndRankTracks(q, [saavn, itunes, deezer], limit);
  const payload = { tracks };
  if (tracks.length) cacheSet(key, payload, 15 * 60 * 1000);
  res.json(payload);
});

app.get('/api/trending', async (req, res) => {
  const key = 'trending:in:v3';
  const cached = cacheGet(key);
  if (cached) return res.json(cached);

  // Live real-time charts FIRST + existing curated artist shelves as seamless backup/mix
  const [
    saavnTrending,
    saavnSuperhits,
    inRss,
    bollywoodArtists,
    punjabi,
    dzGlobal,
    usRss,
    indie,
  ] = await Promise.all([
    fetchSaavnChart('110858205', 25),   // Trending Today
    fetchSaavnChart('1134543272', 25),  // Hindi: India Superhits Top 50
    fetchItunesInRss(25),               // Apple Music India Top Songs
    fetchArtistShelf(['Arijit Singh', 'Pritam', 'Sachin-Jigar', 'Shreya Ghoshal', 'Vishal-Shekhar', 'Anirudh Ravichander'], 6, 12),
    fetchArtistShelf(['Diljit Dosanjh', 'Karan Aujla', 'AP Dhillon', 'Shubh', 'Talwiinder', 'Harrdy Sandhu'], 6, 12),
    fetchDeezerChart(45),
    fetchItunesUsRss(25),
    fetchArtistShelf(['Anuv Jain', 'Prateek Kuhad', 'Bayaan', 'The Local Train', 'Aditya Rikhari', 'Ritviz'], 6, 12),
  ]);

  const bollywood = curateHomeShelf(
    [...saavnSuperhits, ...saavnTrending, ...bollywoodArtists],
    16,
    2,
  );
  const globalShelf = curateHomeShelf([...inRss, ...dzGlobal, ...usRss], 14, 1);

  const payload = {
    bollywood,
    punjabi,
    global: globalShelf,
    indie,
  };
  if (bollywood.length || globalShelf.length) {
    cacheSet(key, payload, 20 * 60 * 1000);
  }
  res.json(payload);
});

function baseTitleKey(raw) {
  let s = cleanDisplayTitle(raw || '')
    .toLowerCase()
    .replace(/\s*\([^)]*\)/g, ' ')
    .replace(/\s*\[[^\]]*\]/g, ' ')
    .replace(/\s*-\s*(?:slowed|reverb|lofi|lo-fi|remix|acoustic|reprise|unplugged|live|version|instrumental|karaoke|cover|8d|sped up|nightcore|radio edit|edit|extended|original|male|female|sad|duet).*$/i, '')
    .replace(/\s+(?:feat|ft)\.?\s+.*$/i, '')
    .replace(/[^a-z0-9\u0900-\u097F]+/gi, ' ')
    .trim();
  return s;
}

function isSameOrExcludedTitle(candTitle, excludedKeys) {
  const key = baseTitleKey(candTitle);
  if (!key) return true;
  if (excludedKeys.has(key)) return true;
  for (const ex of excludedKeys) {
    if (!ex || ex.length < 4) continue;
    if (key === ex || key.startsWith(`${ex} `) || ex.startsWith(`${key} `)) return true;
  }
  return false;
}

async function fetchDeezerRelatedArtists(artistName, limit = 5) {
  const target = primaryArtist(artistName);
  if (!target) return [];
  const cacheKey = `dzrel:${target.toLowerCase()}`;
  const cached = cacheGet(cacheKey);
  if (cached) return cached;

  try {
    const search = await fetchJson(
      `https://api.deezer.com/search/artist?q=${encodeURIComponent(target)}&limit=3`,
      {},
      4500,
    );
    const list = search?.data || [];
    const targetNorm = normalizeText(target);
    const match =
      list.find((a) => normalizeText(a.name) === targetNorm) ||
      list.find((a) => normalizeText(a.name).includes(targetNorm) || targetNorm.includes(normalizeText(a.name)));
    if (!match?.id) return [];

    const rel = await fetchJson(
      `https://api.deezer.com/artist/${encodeURIComponent(match.id)}/related?limit=${limit}`,
      {},
      4500,
    );
    const names = (rel?.data || [])
      .map((a) => String(a?.name || '').trim())
      .filter((n) => n && normalizeText(n) !== targetNorm);
    if (names.length) cacheSet(cacheKey, names, 12 * 60 * 60 * 1000);
    return names;
  } catch {
    return [];
  }
}

const ZYLO_SCENES = [
  {
    id: 'punjabi_wave',
    language: 'punjabi',
    artists: [
      'AP Dhillon', 'Karan Aujla', 'Shubh', 'Talwiinder', 'Diljit Dosanjh',
      'Gurinder Gill', 'Shinda Kahlon', 'Prem Dhillon', 'Arjan Dhillon',
      'Cheema Y', 'Navaan Sandhu', 'Tegi Pannu', 'Wazir Patar', 'Sidhu Moose Wala',
      'Jassa Dhillon', 'Chani Nattan', 'Inderpal Moga', 'Hustinder', 'Nirvair Pannu',
      'Harkirat Sangha', 'Gulab Sidhu', 'Jordan Sandhu', 'Dhanda Nyoliwala',
      'Raf Saperra', 'PropheC', 'Ikky', 'Gminxr', 'MXRCI', 'Intense', 'Mani Longia',
      'Garry Sandhu', 'Amrit Maan', 'R Nait', 'Harrdy Sandhu', 'Guru Randhawa',
      'Parmish Verma', 'Amrinder Gill', 'Mankirt Aulakh', 'Khan Bhaini',
      'Imran Khan', 'Bilal Saeed', 'Yo Yo Honey Singh',
    ],
    freshQueries: ['latest punjabi songs 2026', 'new punjabi hits 2025'],
  },
  {
    id: 'desi_hiphop',
    language: 'hindi',
    artists: [
      'KR$NA', 'Seedhe Maut', 'Divine', 'Raftaar', 'Talha Anjum', 'Talhah Yunus',
      'Young Stunners', 'Karma', 'King', 'Hanumankind', 'Yashraj', 'Ikka',
      'MC Stan', 'Emiway Bantai', 'Bella', 'Paradox', 'Kalam Ink', 'Dino James',
      'Raga', 'Chaar Diwaari', 'Prabh Deep', 'Naezy',
    ],
    freshQueries: ['desi hip hop hits 2025', 'latest indian rap 2026'],
  },
  {
    id: 'indie_urdu',
    language: 'hindi',
    artists: [
      'Bayaan', 'Sherazam', 'Hasan Raheem', 'Abdul Hannan', 'Kaifi Khalil',
      'Anuv Jain', 'Prateek Kuhad', 'Mitraz', 'Aditya Rikhari', 'AUR',
      'Zaeden', 'Ritviz', 'When Chai Met Toast', 'The Local Train', 'Osho Jain',
      'Dikshant', 'Taba Chake', 'Rovalio', 'Maanu', 'Ali Sethi', 'Umair',
      'Samar Jafri', 'Shamoon Ismail', 'Darshan Raval',
    ],
    freshQueries: ['indian indie songs 2025', 'latest indie pop hindi 2026'],
  },
  {
    id: 'bollywood_modern',
    language: 'hindi',
    artists: [
      'Arijit Singh', 'Pritam', 'Vishal Mishra', 'Jubin Nautiyal', 'B Praak',
      'Shreya Ghoshal', 'Atif Aslam', 'Sachin-Jigar', 'Sachet-Parampara',
      'Armaan Malik', 'Mohit Chauhan', 'KK', 'Mithoon', 'A.R. Rahman',
      'Sonu Nigam', 'Stebin Ben', 'Varun Jain', 'Shilpa Rao', 'Jasleen Royal',
      'Raghav Chaitanya', 'Amit Trivedi', 'Vishal-Shekhar',
    ],
    freshQueries: ['latest bollywood songs 2026', 'new hindi hits 2025'],
  },
  {
    id: 'global_pop_rnb',
    language: 'english',
    artists: [
      'The Weeknd', 'Drake', 'Travis Scott', 'SZA', 'Billie Eilish', 'Dua Lipa',
      'Sabrina Carpenter', 'Post Malone', 'Kendrick Lamar', 'Bruno Mars',
      'Justin Bieber', 'Ariana Grande', 'Taylor Swift', 'Central Cee', 'Future',
      'Metro Boomin', 'Don Toliver', 'Kanye West', 'Frank Ocean', 'Daniel Caesar',
      'Charlie Puth', 'Ed Sheeran', 'Coldplay',
    ],
    freshQueries: ['top pop hits 2026', 'new english hip hop r&b 2025'],
  },
];

function detectMusicScene(artistRaw = '', titleRaw = '') {
  const hay = normalizeText(`${artistRaw} ${titleRaw}`);
  for (const scene of ZYLO_SCENES) {
    if (scene.artists.some((a) => hay.includes(normalizeText(a)))) return scene;
  }
  if (/\b(punjabi|jatt|yaar|dil|gaddi|kudi|munda|velly|sher|pind)\b/.test(hay)) {
    return ZYLO_SCENES[0];
  }
  return null;
}

function rankFreshTrack(t, preferredLang = '') {
  let score = 0;
  const yr = Number(t.year) || 0;
  if (yr >= 2025) score += 45;
  else if (yr === 2024) score += 32;
  else if (yr === 2023) score += 18;
  else if (yr >= 2021) score += 8;
  else if (yr > 0 && yr < 2016) score -= 18;
  if (preferredLang && t.language) {
    if (t.language === preferredLang) score += 28;
    else if (preferredLang === 'punjabi' && t.language !== 'punjabi') score -= 32;
  }
  const plays = Number(t.playCount) || 0;
  if (plays > 0) score += Math.min(20, Math.log10(plays + 1) * 3);
  return score;
}

async function fetchArtistCleanTracks(artistName, limit = 6, preferredLang = '') {
  const a = String(artistName || '').trim();
  if (!a) return [];
  const cacheKey = `atclean2:${a.toLowerCase()}:${preferredLang || 'any'}`;
  const cached = cacheGet(cacheKey);
  if (cached) return cached;

  try {
    const raw = await searchSaavnRaw(a, 18);
    const aFirst = normalizeText(primaryArtist(a)).split(' ')[0];
    const mapped = raw
      .map(mapSaavnTrack)
      .filter((t) => {
        if (!t || !t.title || isJunkHomeTrack(t)) return false;
        if (!aFirst || aFirst.length < 2) return true;
        return normalizeText(t.artist).includes(aFirst);
      });
    // Sort newest + same-language popular tracks FIRST (keeps slight variety in top slice)
    mapped.sort((x, y) => rankFreshTrack(y, preferredLang) - rankFreshTrack(x, preferredLang));
    const out = mapped.slice(0, Math.max(limit, 8));
    if (out.length) cacheSet(cacheKey, out, 30 * 60 * 1000);
    return out;
  } catch {
    return [];
  }
}

async function fetchFreshSceneTracks(scene, limit = 12) {
  if (!scene) return [];
  const cacheKey = `freshscene:${scene.id}`;
  const cached = cacheGet(cacheKey);
  if (cached) return cached;
  try {
    const q = scene.freshQueries[Math.floor(Math.random() * scene.freshQueries.length)];
    const raw = await searchSaavnRaw(q, 24);
    const out = raw
      .map(mapSaavnTrack)
      .filter((t) => t && t.title && !isJunkHomeTrack(t))
      .sort((x, y) => rankFreshTrack(y, scene.language) - rankFreshTrack(x, scene.language))
      .slice(0, limit);
    if (out.length) cacheSet(cacheKey, out, 30 * 60 * 1000);
    return out;
  } catch {
    return [];
  }
}

app.get('/api/related', async (req, res) => {
  const artist = String(req.query.artist || '').trim();
  const title = String(req.query.title || '').trim();
  const topArtistsRaw = String(req.query.topArtists || '').trim();
  const excludeTitlesRaw = String(req.query.excludeTitles || '').trim();
  const excludeIdsRaw = String(req.query.excludeIds || '').trim();
  const excludeArtistsRaw = String(req.query.excludeArtists || '').trim();
  const limit = Math.min(24, Math.max(8, Number(req.query.limit) || 14));
  if (!artist && !title) return res.json({ tracks: [] });

  const seedArtist = primaryArtist(artist) || '';
  const scene = detectMusicScene(artist, title);
  const preferredLang = scene?.language || '';
  const seedTitleKey = baseTitleKey(title);
  const excludedKeys = new Set([seedTitleKey].filter(Boolean));
  for (const raw of excludeTitlesRaw.split('|')) {
    const k = baseTitleKey(raw);
    if (k) excludedKeys.add(k);
  }
  const excludedIds = new Set(excludeIdsRaw.split(',').map((s) => s.trim()).filter(Boolean));
  const excludedArtists = new Set(
    excludeArtistsRaw
      .split('|')
      .map((s) => normalizeText(primaryArtist(s.trim())))
      .filter(Boolean),
  );
  const isArtistExcluded = (candArtist) => {
    if (!excludedArtists.size) return false;
    const norm = normalizeText(candArtist);
    for (const ex of excludedArtists) {
      if (ex.length >= 2 && norm.includes(ex)) return true;
    }
    return false;
  };

  const inScene = (name) => {
    if (!scene) return true;
    const n = normalizeText(name);
    return scene.artists.some((a) => n.includes(normalizeText(a)));
  };

  // Only mix user taste artists from the SAME music scene so AP Dhillon stays Punjabi!
  const tasteArtists = topArtistsRaw
    .split('|')
    .map((s) => primaryArtist(s.trim()))
    .filter((n) => n && normalizeText(n) !== normalizeText(seedArtist) && !isArtistExcluded(n) && inScene(n))
    .slice(0, 3);

  const shuffleLocal = (arr) => arr.slice().sort(() => Math.random() - 0.5);

  const scenePeers = scene
    ? shuffleLocal(
        scene.artists.filter(
          (a) =>
            normalizeText(a) !== normalizeText(seedArtist) &&
            !isArtistExcluded(a) &&
            !tasteArtists.some((t) => normalizeText(t) === normalizeText(a)),
        ),
      ).slice(0, 6)
    : [];

  const relCacheKey = `relatedv4:${(seedArtist || title).toLowerCase()}`;
  let deezerPeers = cacheGet(relCacheKey);
  if (!deezerPeers) {
    deezerPeers = scenePeers.length >= 4
      ? []
      : await fetchDeezerRelatedArtists(seedArtist, 10);
    if (deezerPeers.length) cacheSet(relCacheKey, deezerPeers, 6 * 60 * 60 * 1000);
  }

  const peerNames = scenePeers.length
    ? scenePeers
    : shuffleLocal((deezerPeers || []).filter((p) => !isArtistExcluded(p))).slice(0, 6);

  const pickedTaste = tasteArtists
    .filter((ta) => !peerNames.some((p) => normalizeText(p) === normalizeText(ta)))
    .slice(0, 3);

  const [peerBuckets, freshScenePool, seedArtistTracks, tasteBuckets] = await Promise.all([
    Promise.all(peerNames.map((p) => fetchArtistCleanTracks(p, 8, preferredLang))),
    fetchFreshSceneTracks(scene, 14),
    seedArtist && !isArtistExcluded(seedArtist)
      ? fetchArtistCleanTracks(seedArtist, 6, preferredLang)
      : Promise.resolve([]),
    Promise.all(pickedTaste.map((p) => fetchArtistCleanTracks(p, 7, preferredLang))),
  ]);

  const seenKeys = new Set(excludedKeys);
  const seenIds = new Set(excludedIds);
  const artistCounts = new Map();
  const out = [];

  const tryPush = (t, maxPerArtist = 2, allowExcludedArtist = false, requireLang = false) => {
    if (!t || !t.id || !t.title) return false;
    if (seenIds.has(t.id)) return false;
    if (isJunkHomeTrack(t)) return false;
    if (isSameOrExcludedTitle(t.title, seenKeys)) return false;
    if (!allowExcludedArtist && isArtistExcluded(t.artist)) return false;
    if (requireLang && preferredLang === 'punjabi' && t.language && t.language !== 'punjabi') {
      return false;
    }
    const bk = baseTitleKey(t.title);
    if (!bk) return false;
    const pa = normalizeText(primaryArtist(t.artist)) || 'unknown';
    if ((artistCounts.get(pa) || 0) >= maxPerArtist) return false;
    seenIds.add(t.id);
    seenKeys.add(bk);
    artistCounts.set(pa, (artistCounts.get(pa) || 0) + 1);
    out.push({ ...t, smartPick: true });
    return true;
  };

  // Shuffle within top fresh tracks (keeps recent hits at the front while staying varied!)
  const keepFreshShuffle = (arr) => {
    const top = shuffleLocal(arr.slice(0, 6));
    const rest = shuffleLocal(arr.slice(6));
    return [...top, ...rest];
  };

  const peers = peerBuckets.map(keepFreshShuffle);
  const tastes = tasteBuckets.map(keepFreshShuffle);
  const fresh = keepFreshShuffle(freshScenePool);
  const seeds = keepFreshShuffle(seedArtistTracks);

  // Round-robin interleave: fresh scene peers -> same-scene taste -> fresh scene hits -> seed artist recent
  for (let round = 0; round < 6 && out.length < limit; round++) {
    for (const b of peers) {
      if (b[round] && out.length < limit) tryPush(b[round], 2, false, Boolean(preferredLang));
    }
    for (const b of tastes) {
      if (b[round] && out.length < limit) tryPush(b[round], 2, false, Boolean(preferredLang));
    }
    if (fresh[round] && out.length < limit) {
      tryPush(fresh[round], 2, false, Boolean(preferredLang));
    }
    if (round < 1 && seeds[round] && out.length < limit) {
      tryPush(seeds[round], 2, false, Boolean(preferredLang));
    }
  }
  for (const t of [...peers.flat(), ...fresh, ...tastes.flat(), ...seeds]) {
    if (out.length >= limit) break;
    tryPush(t, 2, false, false);
  }

  // 2nd-hop expansion if queue still needs fresh songs
  if (out.length < limit) {
    const hopSeeds = shuffleLocal([...peerNames, ...pickedTaste]).slice(0, 2);
    if (hopSeeds.length) {
      const hopLists = await Promise.all(hopSeeds.map((a) => fetchDeezerRelatedArtists(a, 5)));
      const hopNames = [...new Set(hopLists.flat())]
        .filter((n) => !isArtistExcluded(n) && !peerNames.some((p) => normalizeText(p) === normalizeText(n)))
        .slice(0, 4);
      const hopBuckets = await Promise.all(hopNames.map((n) => fetchArtistCleanTracks(n, 6, preferredLang)));
      for (const t of shuffleLocal(hopBuckets.flat())) {
        if (out.length >= limit) break;
        tryPush(t, 2, false, Boolean(preferredLang));
      }
    }
  }

  // Final endless safety net: draw from live v3 trending cache matching scene!
  if (out.length < limit) {
    try {
      const trend = cacheGet('trending:in:v3');
      let safetyPool = trend
        ? (preferredLang === 'punjabi'
            ? [...(trend.punjabi || [])]
            : [...(trend.indie || []), ...(trend.bollywood || []), ...(trend.punjabi || []), ...(trend.global || [])])
        : await fetchDeezerChart(35);
      for (const t of shuffleLocal(safetyPool)) {
        if (out.length >= limit) break;
        if (!isJunkHomeTrack(t)) tryPush(t, 2);
      }
    } catch {}
  }

  res.json({
    tracks: out,
    scene: scene?.id || 'auto',
    relatedArtists: peerNames,
    tasteUsed: pickedTaste,
  });
});

app.get('/api/stream', async (req, res) => {
  const id = String(req.query.id || '').trim();
  const title = String(req.query.title || '').trim();
  const artist = String(req.query.artist || '').trim();
  const album = String(req.query.album || '').trim();
  const duration = Number(req.query.duration) || 0;
  const quality = req.query.quality === 'saver' ? 'saver' : 'high';
  const fresh = req.query.fresh === '1';

  const key = `stream:${id}:${title.toLowerCase()}:${artist.toLowerCase()}:${quality}`;
  if (!fresh) {
    const cached = cacheGet(key);
    if (cached) return res.json(cached);
  }

  let stream = null;
  if (id.startsWith('sv_')) {
    stream = await resolveSaavnById(id.slice(3), quality);
  }
  if (!stream && title) {
    stream = await resolveSaavnByQuery({ title, artist, album, duration, quality });
  }
  if (!stream && title) {
    stream = await resolveArchiveOrg({ title, artist, album, duration, quality });
  }
  if (!stream && title) {
    stream = await resolveSoundCloud({ title, artist, album, duration });
  }

  if (!stream) {
    return res.status(404).json({ error: "Couldn't play this track on web right now." });
  }
  // Shorter TTL for signed SoundCloud HLS URLs so paused/background resume stays fresh
  const ttlMs = stream.source === 'soundcloud' ? 8 * 60 * 1000 : 15 * 60 * 1000;
  cacheSet(key, stream, ttlMs);
  return res.json(stream);
});

app.get('/api/artwork', async (req, res) => {
  const title = stripSubtitle(String(req.query.title || '').trim());
  const artist = primaryArtist(String(req.query.artist || '').trim());
  if (!title) return res.json({ artworkUrl: '', album: '' });

  const key = `art:${title.toLowerCase()}:${artist.toLowerCase()}`;
  const cached = cacheGet(key);
  if (cached) return res.json(cached);

  const q = artist ? `${title} ${artist}`.trim() : title;
  let artworkUrl = '';
  let album = '';

  try {
    const raw = await searchSaavnRaw(q, 5);
    if (raw.length) {
      const scored = raw.map((item) => {
        const s = scoreTrackMatch({
          candTitle: unescapeHtml(item.name || item.song || ''),
          candArtists: extractSaavnArtists(item),
          candAlbum: unescapeHtml(typeof item.album === 'object' ? item.album?.name : item.album || ''),
          durSec: Number(item.duration) || 0,
          has320: false,
          targetTitle: title,
          targetArtist: artist,
          targetAlbum: '',
          targetDur: 0,
          relaxed: true,
        });
        return { item, ...s };
      }).sort((a, b) => b.score - a.score);
      const best = scored[0];
      if (best && best.score >= 30) {
        artworkUrl = extractSaavnArt(best.item) || '';
        album = unescapeHtml(typeof best.item.album === 'object' ? best.item.album?.name : best.item.album || '');
      }
    }
  } catch {}

  if (!artworkUrl) {
    try {
      const itunes = await searchItunes(q, 4);
      const pick = itunes.find((t) => t.artworkUrl && (!artist || normalizeText(t.artist).includes(normalizeText(artist).split(' ')[0])));
      if (pick) {
        artworkUrl = pick.artworkUrl;
        album = album || pick.album || '';
      }
    } catch {}
  }

  if (!artworkUrl) {
    try {
      const dz = await searchDeezer(q, 4);
      const pick = dz.find((t) => t.artworkUrl && (!artist || normalizeText(t.artist).includes(normalizeText(artist).split(' ')[0])));
      if (pick) {
        artworkUrl = pick.artworkUrl;
        album = album || pick.album || '';
      }
    } catch {}
  }

  const payload = { artworkUrl, album };
  cacheSet(key, payload, artworkUrl ? 24 * 60 * 60 * 1000 : 10 * 60 * 1000);
  return res.json(payload);
});

app.get('/api/lyrics', async (req, res) => {
  const title = stripSubtitle(String(req.query.title || '').trim());
  const artist = primaryArtist(String(req.query.artist || '').trim());
  const album = String(req.query.album || '').trim();
  const duration = Number(req.query.duration) || 0;
  if (!title) return res.json({ syncedLyrics: null, plainLyrics: null, instrumental: false });

  const key = `lyrics:${title.toLowerCase()}:${artist.toLowerCase()}`;
  const cached = cacheGet(key);
  if (cached) return res.json(cached);

  const headers = { 'User-Agent': 'ZyloPersonalPlayer/1.0 (by ayushtarani)' };
  try {
    const params = new URLSearchParams({ track_name: title, artist_name: artist });
    if (album) params.set('album_name', album);
    if (duration > 0) params.set('duration', String(Math.round(duration)));
    const exact = await fetchJson(`https://lrclib.net/api/get?${params.toString()}`, { headers }, 5000);
    if (exact && (exact.syncedLyrics || exact.plainLyrics || exact.instrumental)) {
      const payload = {
        syncedLyrics: exact.syncedLyrics || null,
        plainLyrics: exact.plainLyrics || null,
        instrumental: Boolean(exact.instrumental),
      };
      cacheSet(key, payload, 24 * 60 * 60 * 1000);
      return res.json(payload);
    }
  } catch {}

  try {
    const search = await fetchJson(
      `https://lrclib.net/api/search?q=${encodeURIComponent(`${title} ${artist}`.trim())}`,
      { headers },
      5000,
    );
    if (Array.isArray(search) && search.length) {
      const pick = search.find((x) => x.syncedLyrics) || search[0];
      const payload = {
        syncedLyrics: pick.syncedLyrics || null,
        plainLyrics: pick.plainLyrics || null,
        instrumental: Boolean(pick.instrumental),
      };
      cacheSet(key, payload, 24 * 60 * 60 * 1000);
      return res.json(payload);
    }
  } catch {}

  res.json({ syncedLyrics: null, plainLyrics: null, instrumental: false });
});

app.get('/api/audio-proxy', async (req, res) => {
  const rawUrl = String(req.query.url || '').trim();
  let target;
  try {
    target = new URL(rawUrl);
  } catch {
    return res.status(400).send('Invalid URL');
  }
  if (target.protocol !== 'https:') return res.status(400).send('HTTPS required');
  const host = target.hostname.toLowerCase();
  const allowed = ALLOWED_PROXY_SUFFIXES.some((s) => host === s.slice(1) || host.endsWith(s));
  if (!allowed) return res.status(403).send('Host not permitted');

  const controller = new AbortController();
  let closed = false;
  req.on('close', () => {
    closed = true;
    try { controller.abort(); } catch {}
  });

  try {
    const reqHeaders = {
      'User-Agent': 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15',
      'Accept': '*/*',
    };
    if (req.headers.range) reqHeaders.Range = req.headers.range;

    const upstream = await fetch(target.toString(), {
      headers: reqHeaders,
      signal: controller.signal,
    });
    if (!upstream.ok && upstream.status !== 206) {
      return res.status(upstream.status).send('Upstream error');
    }

    res.status(upstream.status);
    for (const h of ['content-type', 'content-length', 'content-range', 'accept-ranges', 'etag']) {
      const v = upstream.headers.get(h);
      if (v) res.setHeader(h, v);
    }
    if (!res.getHeader('content-type')) {
      res.setHeader('Content-Type', target.pathname.endsWith('.mp3') ? 'audio/mpeg' : 'audio/mp4');
    }
    res.setHeader('Accept-Ranges', 'bytes');
    res.setHeader('Cache-Control', 'public, max-age=1800');
    res.setHeader('X-Content-Type-Options', 'nosniff');

    if (!upstream.body) return res.end();
    const reader = upstream.body.getReader();
    while (!closed && !res.writableEnded) {
      const { done, value } = await reader.read();
      if (done || closed || res.writableEnded) break;
      const ok = res.write(Buffer.from(value));
      if (!ok && !closed && !res.writableEnded) {
        await new Promise((resolve) => {
          const doneWait = () => {
            res.removeListener('drain', doneWait);
            res.removeListener('close', doneWait);
            resolve();
          };
          res.once('drain', doneWait);
          res.once('close', doneWait);
        });
      }
    }
    try { reader.cancel(); } catch {}
    if (!res.writableEnded) res.end();
  } catch (err) {
    if (err?.name === 'AbortError' || closed) return;
    if (!res.headersSent) res.status(502).send('Stream proxy error');
    else if (!res.writableEnded) res.end();
  }
});

// SPA fallback
app.get('*', (req, res) => {
  res.sendFile(path.join(__dirname, 'public', 'index.html'));
});

app.listen(PORT, HOST, () => {
  console.log(`Zylo Web listening on http://localhost:${PORT}`);
});
