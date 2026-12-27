'use strict';

const crypto = require('crypto');
const path = require('path');
const express = require('express');
const cors = require('cors');
const { Firestore, FieldValue } = require('@google-cloud/firestore');

const PORT = Number(process.env.PORT || 8080);
const PROJECT_ID = process.env.GOOGLE_CLOUD_PROJECT || 'loyal-verve-k4flp';
const DATABASE_ID = process.env.FIRESTORE_DATABASE_ID || 'zylo-monitor-db';
const BOOTSTRAP_PASSWORD = (process.env.INITIAL_ADMIN_PASSWORD || '').trim();

const db = new Firestore({
  projectId: PROJECT_ID,
  databaseId: DATABASE_ID,
  ignoreUndefinedProperties: true,
});

const DEVICES_COL = 'devices';
const ALERTS_COL = 'abuse_alerts';
const CONFIG_DOC = db.collection('admin_config').doc('auth');

const VALID_QUALITY_CAPS = new Set([
  'hi_res_lossless',
  'lossless',
  'high_quality',
  'data_saver',
]);

// In-memory brute-force limiter per IP hash (Cloud Run Starter Tier has max=1 instance).
const loginAttempts = new Map();
const MAX_LOGIN_ATTEMPTS = 10;
const LOGIN_WINDOW_MS = 5 * 60 * 1000;

function sha256Hex(value) {
  return crypto.createHash('sha256').update(String(value || '')).digest('hex');
}

function getIpHash(req) {
  const raw =
    (req.headers['x-forwarded-for'] || '').toString().split(',')[0].trim() ||
    req.socket?.remoteAddress ||
    'unknown';
  return sha256Hex(`zylo-ip-salt:${raw}`).slice(0, 16);
}

function cleanStr(val, maxLen = 120) {
  if (val == null) return '';
  return String(val).replace(/[\u0000-\u001F\u007F]/g, '').trim().slice(0, maxLen);
}

function todayKey() {
  // IST date key (UTC+5:30) for clean daily listening totals.
  const istMs = Date.now() + 5.5 * 60 * 60 * 1000;
  return new Date(istMs).toISOString().slice(0, 10);
}

function hashPassword(password, saltHex) {
  const salt = saltHex || crypto.randomBytes(16).toString('hex');
  const derived = crypto.scryptSync(password, Buffer.from(salt, 'hex'), 64).toString('hex');
  return { salt, hash: derived };
}

function verifyPassword(password, saltHex, expectedHashHex) {
  if (!password || !saltHex || !expectedHashHex) return false;
  try {
    const derived = crypto.scryptSync(password, Buffer.from(saltHex, 'hex'), 64);
    const expected = Buffer.from(expectedHashHex, 'hex');
    if (derived.length !== expected.length) return false;
    return crypto.timingSafeEqual(derived, expected);
  } catch {
    return false;
  }
}

function signToken(secretHex, ttlSeconds = 24 * 60 * 60) {
  const exp = Math.floor(Date.now() / 1000) + ttlSeconds;
  const payload = Buffer.from(
    JSON.stringify({ role: 'admin', exp, jti: crypto.randomBytes(8).toString('hex') }),
  ).toString('base64url');
  const sig = crypto
    .createHmac('sha256', Buffer.from(secretHex, 'hex'))
    .update(payload)
    .digest('base64url');
  return `${payload}.${sig}`;
}

function verifyToken(token, secretHex) {
  if (!token || !secretHex) return false;
  const parts = token.split('.');
  if (parts.length !== 2) return false;
  const [payload, sig] = parts;
  const expected = crypto
    .createHmac('sha256', Buffer.from(secretHex, 'hex'))
    .update(payload)
    .digest('base64url');
  const a = Buffer.from(sig);
  const b = Buffer.from(expected);
  if (a.length !== b.length || !crypto.timingSafeEqual(a, b)) return false;
  try {
    const data = JSON.parse(Buffer.from(payload, 'base64url').toString('utf8'));
    if (data.role !== 'admin') return false;
    if (typeof data.exp !== 'number' || data.exp < Math.floor(Date.now() / 1000)) {
      return false;
    }
    return true;
  } catch {
    return false;
  }
}

async function getOrInitAuthConfig() {
  const snap = await CONFIG_DOC.get();
  if (snap.exists) {
    return snap.data();
  }
  const initialPassword = BOOTSTRAP_PASSWORD;
  if (!initialPassword) {
    throw new Error('Admin auth config missing in Firestore and INITIAL_ADMIN_PASSWORD not set.');
  }
  const { salt, hash } = hashPassword(initialPassword);
  const signingSecret = crypto.randomBytes(32).toString('hex');
  const config = {
    password_salt: salt,
    password_hash: hash,
    signing_secret: signingSecret,
    updated_at: Date.now(),
  };
  await CONFIG_DOC.set(config);
  return config;
}

async function requireAdmin(req, res, next) {
  try {
    const authHeader = (req.headers.authorization || '').toString();
    const token = authHeader.startsWith('Bearer ') ? authHeader.slice(7).trim() : '';
    const cfg = await getOrInitAuthConfig();
    if (!verifyToken(token, cfg.signing_secret)) {
      return res.status(401).json({ error: 'Invalid or expired admin session.' });
    }
    req.adminConfig = cfg;
    return next();
  } catch (err) {
    console.error('Auth middleware error:', err);
    return res.status(500).json({ error: 'Internal auth error.' });
  }
}

function checkRateLimit(ipHash) {
  const now = Date.now();
  const entry = loginAttempts.get(ipHash);
  if (!entry || now - entry.windowStart > LOGIN_WINDOW_MS) {
    loginAttempts.set(ipHash, { count: 1, windowStart: now });
    return { allowed: true };
  }
  if (entry.count >= MAX_LOGIN_ATTEMPTS) {
    const waitSec = Math.ceil((LOGIN_WINDOW_MS - (now - entry.windowStart)) / 1000);
    return { allowed: false, waitSec };
  }
  entry.count += 1;
  return { allowed: true };
}

function serializeDevice(id, d) {
  const now = Date.now();
  const lastSeenMs = Number(d.last_seen_ms || 0);
  const isLive = now - lastSeenMs <= 95 * 1000;
  const isPlaying = isLive && d.is_playing === true;
  const date = todayKey();
  const todaySeconds = d.stats_date === date ? Number(d.today_seconds || 0) : 0;
  const todayPlays = d.stats_date === date ? Number(d.today_plays || 0) : 0;
  const todayDownloads = d.stats_date === date ? Number(d.today_downloads || 0) : 0;

  let riskScore = 'Normal';
  if (d.blocked) {
    riskScore = 'Blocked';
  } else if (todaySeconds > 10 * 3600 || todayDownloads > 200) {
    riskScore = 'Likely Business';
  } else if (todaySeconds > 6 * 3600 || todayDownloads > 80) {
    riskScore = 'Watch';
  }

  return {
    installation_id: id,
    device_model: d.device_model || 'Android Device',
    os_version: d.os_version || '',
    app_version: d.app_version || '1.0.0',
    ip_hash: d.ip_hash || '',
    country: d.country || '',
    blocked: Boolean(d.blocked),
    block_reason: d.block_reason || '',
    max_quality_override: d.max_quality_override || null,
    is_live: isLive,
    is_playing: isPlaying,
    current_track: d.current_track || '',
    current_artist: d.current_artist || '',
    quality_tier: d.quality_tier || '',
    source: d.source || '',
    is_offline: Boolean(d.is_offline),
    today_minutes: Math.round(todaySeconds / 60),
    today_plays: todayPlays,
    today_downloads: todayDownloads,
    total_plays: Number(d.total_plays || 0),
    risk_score: riskScore,
    first_seen_ms: Number(d.first_seen_ms || lastSeenMs),
    last_seen_ms: lastSeenMs,
  };
}

const app = express();
app.set('trust proxy', true);
app.use(cors());
app.use(express.json({ limit: '64kb' }));

// Health check
app.get('/health', (_req, res) => {
  res.json({ ok: true, service: 'zylo-monitor', signedBy: 'ayushtarani' });
});

// Public device heartbeat (no user login required so anyone can listen normally)
app.post('/api/heartbeat', async (req, res) => {
  try {
    const body = req.body || {};
    const rawId = cleanStr(body.installation_id, 80);
    if (!rawId || !/^[a-zA-Z0-9_-]{8,80}$/.test(rawId)) {
      return res.status(400).json({ error: 'Valid installation_id is required.' });
    }

    const eventType = cleanStr(body.event_type || 'heartbeat', 32);
    const deviceModel = cleanStr(body.device_model || 'Unknown Device', 80);
    const osVersion = cleanStr(body.os_version || '', 40);
    const appVersion = cleanStr(body.app_version || '1.0.0', 24);
    const trackTitle = cleanStr(body.track_title || '', 120);
    const artist = cleanStr(body.artist || '', 100);
    const qualityTier = cleanStr(body.quality_tier || '', 32);
    const source = cleanStr(body.source || '', 40);
    const isOffline = Boolean(body.is_offline);
    const ipHash = getIpHash(req);
    const country = cleanStr(
      req.headers['x-appengine-country'] || req.headers['cf-ipcountry'] || '',
      8,
    );

    const now = Date.now();
    const date = todayKey();
    const ref = db.collection(DEVICES_COL).doc(rawId);

    const result = await db.runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      const existing = snap.exists ? snap.data() : {};

      const isSameDay = existing.stats_date === date;
      let todaySeconds = isSameDay ? Number(existing.today_seconds || 0) : 0;
      let todayPlays = isSameDay ? Number(existing.today_plays || 0) : 0;
      let todayDownloads = isSameDay ? Number(existing.today_downloads || 0) : 0;
      let totalPlays = Number(existing.total_plays || 0);

      if (eventType === 'heartbeat') {
        todaySeconds += 45;
      } else if (eventType === 'stream_start') {
        todayPlays += 1;
        totalPlays += 1;
      } else if (eventType === 'download') {
        todayDownloads += 1;
      }

      const isPlaying =
        eventType === 'stream_start' ||
        eventType === 'heartbeat';

      const update = {
        device_model: deviceModel || existing.device_model || 'Unknown Device',
        os_version: osVersion || existing.os_version || '',
        app_version: appVersion || existing.app_version || '1.0.0',
        ip_hash: ipHash,
        country: country || existing.country || '',
        is_playing:
          eventType === 'stream_stop' || eventType === 'app_open'
            ? false
            : (isPlaying ? true : Boolean(existing.is_playing)),
        current_track:
          eventType === 'stream_stop' ? existing.current_track || '' : (trackTitle || existing.current_track || ''),
        current_artist:
          eventType === 'stream_stop' ? existing.current_artist || '' : (artist || existing.current_artist || ''),
        quality_tier: qualityTier || existing.quality_tier || '',
        source: source || existing.source || '',
        is_offline: isOffline,
        stats_date: date,
        today_seconds: todaySeconds,
        today_plays: todayPlays,
        today_downloads: todayDownloads,
        total_plays: totalPlays,
        first_seen_ms: Number(existing.first_seen_ms || now),
        last_seen_ms: now,
        blocked: Boolean(existing.blocked),
        block_reason: existing.block_reason || '',
        max_quality_override: existing.max_quality_override || null,
      };

      tx.set(ref, update, { merge: true });

      // Trigger automatic commercial-use anomaly alert (>10h/day or >200 downloads/day).
      let alertReason = null;
      if (todaySeconds >= 10 * 3600 && existing.last_hours_alert_date !== date) {
        alertReason = `High daily playback (${(todaySeconds / 3600).toFixed(1)} hrs today)`;
        tx.set(ref, { last_hours_alert_date: date }, { merge: true });
      } else if (todayDownloads >= 200 && existing.last_dl_alert_date !== date) {
        alertReason = `Bulk download spike (${todayDownloads} downloads today)`;
        tx.set(ref, { last_dl_alert_date: date }, { merge: true });
      }

      if (alertReason) {
        const alertRef = db.collection(ALERTS_COL).doc();
        tx.set(alertRef, {
          installation_id: rawId,
          device_model: update.device_model,
          reason: alertReason,
          severity: 'high',
          resolved: false,
          created_at_ms: now,
        });
      }

      return update;
    });

    return res.json({
      status: result.blocked ? 'suspended' : 'active',
      blocked: Boolean(result.blocked),
      block_reason: result.blocked
        ? (result.block_reason || 'This device has been blocked by the admin.')
        : null,
      max_quality_override: result.max_quality_override || null,
    });
  } catch (err) {
    console.error('Heartbeat error:', err);
    return res.status(500).json({ error: 'Failed to log heartbeat.' });
  }
});

// Admin password login (rate-limited, salted scrypt check against Firestore)
app.post('/api/admin/login', async (req, res) => {
  try {
    const ipHash = getIpHash(req);
    const rate = checkRateLimit(ipHash);
    if (!rate.allowed) {
      return res.status(429).json({
        error: `Too many failed attempts. Try again in ${rate.waitSec}s.`,
      });
    }

    const password = String((req.body && req.body.password) || '');
    const cfg = await getOrInitAuthConfig();
    if (!verifyPassword(password, cfg.password_salt, cfg.password_hash)) {
      return res.status(401).json({ error: 'Incorrect admin password.' });
    }

    loginAttempts.delete(ipHash);
    const token = signToken(cfg.signing_secret);
    return res.json({
      ok: true,
      token,
      expires_in_seconds: 24 * 60 * 60,
    });
  } catch (err) {
    console.error('Admin login error:', err);
    return res.status(500).json({ error: 'Admin login failed.' });
  }
});

// List all devices + live summary
app.get('/api/admin/devices', requireAdmin, async (_req, res) => {
  try {
    const snap = await db
      .collection(DEVICES_COL)
      .orderBy('last_seen_ms', 'desc')
      .limit(200)
      .get();

    const devices = snap.docs.map((doc) => serializeDevice(doc.id, doc.data()));
    const alertsSnap = await db
      .collection(ALERTS_COL)
      .where('resolved', '==', false)
      .limit(100)
      .get();

    return res.json({
      summary: {
        total_devices: devices.length,
        live_now: devices.filter((d) => d.is_live).length,
        playing_now: devices.filter((d) => d.is_playing).length,
        blocked_count: devices.filter((d) => d.blocked).length,
        open_alerts: alertsSnap.size,
      },
      devices,
    });
  } catch (err) {
    console.error('List devices error:', err);
    return res.status(500).json({ error: 'Failed to load devices.' });
  }
});

// Block or unblock a specific device
app.post('/api/admin/devices/:id/block', requireAdmin, async (req, res) => {
  try {
    const id = cleanStr(req.params.id, 80);
    const blocked = Boolean(req.body && req.body.blocked);
    const reason = cleanStr(
      (req.body && req.body.reason) ||
        'This device has been blocked by Admin — Contact ayushtarani',
      200,
    );
    await db.collection(DEVICES_COL).doc(id).set(
      {
        blocked,
        block_reason: blocked ? reason : '',
        is_playing: blocked ? false : FieldValue.delete(),
        updated_at_ms: Date.now(),
      },
      { merge: true },
    );
    return res.json({ ok: true, installation_id: id, blocked });
  } catch (err) {
    console.error('Block error:', err);
    return res.status(500).json({ error: 'Failed to update device block status.' });
  }
});

// Set or clear max quality cap on a device
app.post('/api/admin/devices/:id/cap', requireAdmin, async (req, res) => {
  try {
    const id = cleanStr(req.params.id, 80);
    const capRaw = req.body && req.body.max_quality_override;
    const cap =
      capRaw && VALID_QUALITY_CAPS.has(String(capRaw)) ? String(capRaw) : null;
    await db.collection(DEVICES_COL).doc(id).set(
      {
        max_quality_override: cap,
        updated_at_ms: Date.now(),
      },
      { merge: true },
    );
    return res.json({ ok: true, installation_id: id, max_quality_override: cap });
  } catch (err) {
    console.error('Quality cap error:', err);
    return res.status(500).json({ error: 'Failed to update quality cap.' });
  }
});

// Delete a device entry
app.delete('/api/admin/devices/:id', requireAdmin, async (req, res) => {
  try {
    const id = cleanStr(req.params.id, 80);
    await db.collection(DEVICES_COL).doc(id).delete();
    return res.json({ ok: true, deleted: id });
  } catch (err) {
    console.error('Delete device error:', err);
    return res.status(500).json({ error: 'Failed to delete device.' });
  }
});

// List anomaly alerts
app.get('/api/admin/alerts', requireAdmin, async (_req, res) => {
  try {
    const snap = await db
      .collection(ALERTS_COL)
      .orderBy('created_at_ms', 'desc')
      .limit(100)
      .get();
    const alerts = snap.docs.map((doc) => ({ id: doc.id, ...doc.data() }));
    return res.json({ alerts });
  } catch (err) {
    console.error('List alerts error:', err);
    return res.status(500).json({ error: 'Failed to load alerts.' });
  }
});

// Resolve an alert
app.post('/api/admin/alerts/:id/resolve', requireAdmin, async (req, res) => {
  try {
    const id = cleanStr(req.params.id, 80);
    await db.collection(ALERTS_COL).doc(id).set(
      { resolved: true, resolved_at_ms: Date.now() },
      { merge: true },
    );
    return res.json({ ok: true, id });
  } catch (err) {
    console.error('Resolve alert error:', err);
    return res.status(500).json({ error: 'Failed to resolve alert.' });
  }
});

// Change admin password & rotate session signing secret
app.post('/api/admin/password', requireAdmin, async (req, res) => {
  try {
    const newPassword = String((req.body && req.body.new_password) || '').trim();
    if (newPassword.length < 6 || newPassword.length > 100) {
      return res.status(400).json({
        error: 'New password must be between 6 and 100 characters.',
      });
    }
    const { salt, hash } = hashPassword(newPassword);
    const signingSecret = crypto.randomBytes(32).toString('hex');
    await CONFIG_DOC.set({
      password_salt: salt,
      password_hash: hash,
      signing_secret: signingSecret,
      updated_at: Date.now(),
    });
    const newToken = signToken(signingSecret);
    return res.json({ ok: true, token: newToken });
  } catch (err) {
    console.error('Change password error:', err);
    return res.status(500).json({ error: 'Failed to update admin password.' });
  }
});

// Export audit CSV
app.get('/api/admin/export-csv', requireAdmin, async (_req, res) => {
  try {
    const snap = await db.collection(DEVICES_COL).orderBy('last_seen_ms', 'desc').get();
    const esc = (v) => `"${String(v ?? '').replace(/"/g, '""')}"`;
    const rows = [
      'installation_id,device_model,os_version,status,live,playing,current_track,quality,today_minutes,today_downloads,risk_score,last_seen_iso',
    ];
    for (const doc of snap.docs) {
      const d = serializeDevice(doc.id, doc.data());
      rows.push(
        [
          esc(d.installation_id),
          esc(d.device_model),
          esc(d.os_version),
          esc(d.blocked ? 'blocked' : 'active'),
          esc(d.is_live),
          esc(d.is_playing),
          esc(d.current_track),
          esc(d.quality_tier),
          esc(d.today_minutes),
          esc(d.today_downloads),
          esc(d.risk_score),
          esc(d.last_seen_ms ? new Date(d.last_seen_ms).toISOString() : ''),
        ].join(','),
      );
    }
    res.setHeader('Content-Type', 'text/csv; charset=utf-8');
    res.setHeader('Content-Disposition', 'attachment; filename="zylo-devices.csv"');
    return res.send(rows.join('\n'));
  } catch (err) {
    console.error('CSV export error:', err);
    return res.status(500).json({ error: 'Failed to export CSV.' });
  }
});

// Built-in dark mobile-friendly web Admin Dashboard (works from any phone/PC browser too!)
app.get('/', (_req, res) => {
  res.sendFile(path.join(__dirname, 'public', 'index.html'));
});

app.use(express.static(path.join(__dirname, 'public')));

app.listen(PORT, '0.0.0.0', async () => {
  console.log(`Zylo Monitor API listening on :${PORT} (db=${DATABASE_ID})`);
  try {
    await getOrInitAuthConfig();
    console.log('Admin auth config initialized in Firestore.');
  } catch (err) {
    console.error('Startup auth init warning:', err.message);
  }
});
