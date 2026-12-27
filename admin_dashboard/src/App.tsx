import { FormEvent, useEffect, useMemo, useState } from "react";
import { Session } from "@supabase/supabase-js";
import { isSupabaseConfigured, supabase } from "./supabase";

type TabId = "live" | "users" | "alerts" | "controls";

interface UserProfile {
  id: string;
  email: string;
  display_name: string;
  role: string;
  status: string;
  max_quality_override: string | null;
  invite_code: string | null;
  created_at: string;
}

interface DeviceRow {
  installation_id: string;
  user_id: string;
  device_model: string;
  os_version: string;
  last_seen_at: string;
}

interface PlaybackEvent {
  id: string;
  user_id: string;
  installation_id: string;
  track_title: string;
  artist: string;
  quality_tier: string;
  source: string;
  event_type: string;
  ip_hash: string | null;
  country: string | null;
  created_at: string;
}

interface AbuseFlag {
  id: string;
  user_id: string;
  reason: string;
  severity: string;
  evidence_json: Record<string, unknown>;
  resolved: boolean;
  created_at: string;
}

interface InviteCode {
  code: string;
  note: string;
  max_uses: number;
  uses_count: number;
  enabled: boolean;
  created_at: string;
}

function riskBadge(score: number): { label: string; cls: string } {
  if (score >= 60) return { label: "Likely Business", cls: "danger" };
  if (score >= 25) return { label: "Watch", cls: "warn" };
  return { label: "Normal", cls: "ok" };
}

export default function App() {
  const [session, setSession] = useState<Session | null>(null);
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState("");
  const [authError, setAuthError] = useState<string | null>(null);

  const [tab, setTab] = useState<TabId>("live");
  const [search, setSearch] = useState("");
  const [inviteNote, setInviteNote] = useState("");
  const [inviteMaxUses, setInviteMaxUses] = useState(1);
  const [notice, setNotice] = useState<string | null>(null);

  const [profiles, setProfiles] = useState<UserProfile[]>([]);
  const [devices, setDevices] = useState<DeviceRow[]>([]);
  const [events, setEvents] = useState<PlaybackEvent[]>([]);
  const [flags, setFlags] = useState<AbuseFlag[]>([]);
  const [invites, setInvites] = useState<InviteCode[]>([]);

  useEffect(() => {
    supabase.auth.getSession().then(({ data }) => setSession(data.session));
    const { data: sub } = supabase.auth.onAuthStateChange((_e, next) =>
      setSession(next)
    );
    return () => sub.subscription.unsubscribe();
  }, []);

  const loadAll = async () => {
    const sevenDaysAgo = new Date(Date.now() - 7 * 86400_000).toISOString();
    const [p, d, ev, fl, inv] = await Promise.all([
      supabase.from("users_profile").select("*").order("created_at", { ascending: false }),
      supabase.from("devices").select("*").order("last_seen_at", { ascending: false }),
      supabase
        .from("playback_events")
        .select("*")
        .gte("created_at", sevenDaysAgo)
        .order("created_at", { ascending: false })
        .limit(1000),
      supabase.from("abuse_flags").select("*").order("created_at", { ascending: false }),
      supabase.from("invite_codes").select("*").order("created_at", { ascending: false }),
    ]);
    if (p.data) setProfiles(p.data as UserProfile[]);
    if (d.data) setDevices(d.data as DeviceRow[]);
    if (ev.data) setEvents(ev.data as PlaybackEvent[]);
    if (fl.data) setFlags(fl.data as AbuseFlag[]);
    if (inv.data) setInvites(inv.data as InviteCode[]);
  };

  useEffect(() => {
    if (!session) return;
    loadAll();
    const channel = supabase
      .channel("zylo-live-monitor")
      .on(
        "postgres_changes",
        { event: "INSERT", schema: "public", table: "playback_events" },
        (payload) =>
          setEvents((prev) => [payload.new as PlaybackEvent, ...prev].slice(0, 1000))
      )
      .on(
        "postgres_changes",
        { event: "*", schema: "public", table: "abuse_flags" },
        () => loadAll()
      )
      .subscribe();
    return () => {
      supabase.removeChannel(channel);
    };
  }, [session]);

  const handleLogin = async (e: FormEvent) => {
    e.preventDefault();
    setAuthError(null);
    const { error } = await supabase.auth.signInWithPassword({ email, password });
    if (error) setAuthError(error.message);
  };

  const runAdminAction = async (payload: Record<string, unknown>, label: string) => {
    setNotice(null);
    const { data, error } = await supabase.functions.invoke("admin-actions", {
      body: payload,
    });
    if (error) {
      setNotice(`Error: ${error.message}`);
    } else {
      setNotice(data?.code ? `Created invite code: ${data.code}` : `${label} done`);
      await loadAll();
    }
  };

  const liveSessions = useMemo(() => {
    const cutoff = Date.now() - 2 * 60_000;
    const byDevice = new Map<string, PlaybackEvent>();
    for (const ev of events) {
      if (new Date(ev.created_at).getTime() < cutoff) continue;
      if (ev.event_type === "stream_stop") continue;
      if (!byDevice.has(ev.installation_id)) {
        byDevice.set(ev.installation_id, ev);
      }
    }
    return Array.from(byDevice.values());
  }, [events]);

  const userStats = useMemo(() => {
    const dayAgo = Date.now() - 86400_000;
    return profiles
      .filter(
        (u) =>
          u.email.toLowerCase().includes(search.toLowerCase()) ||
          u.display_name.toLowerCase().includes(search.toLowerCase())
      )
      .map((u) => {
        const userEvents = events.filter((e) => e.user_id === u.id);
        const dayEvents = userEvents.filter(
          (e) => new Date(e.created_at).getTime() >= dayAgo
        );
        const hbDay = dayEvents.filter((e) => e.event_type === "heartbeat").length;
        const hbWeek = userEvents.filter((e) => e.event_type === "heartbeat").length;
        const dlDay = dayEvents.filter((e) => e.event_type === "download").length;
        const ips24 = new Set(dayEvents.map((e) => e.ip_hash).filter(Boolean)).size;
        const flacCount = userEvents.filter((e) =>
          e.quality_tier.includes("lossless")
        ).length;
        const opusCount = userEvents.filter((e) =>
          e.quality_tier.includes("high_quality")
        ).length;
        const openFlags = flags.filter((f) => f.user_id === u.id && !f.resolved).length;
        const riskScore =
          (hbDay / 60 >= 10 ? 45 : hbDay / 60 >= 6 ? 20 : 0) +
          (ips24 > 3 ? 25 : 0) +
          (dlDay > 200 ? 35 : dlDay > 80 ? 15 : 0) +
          openFlags * 20;
        const userDevices = devices.filter((d) => d.user_id === u.id);
        return {
          profile: u,
          hoursDay: (hbDay / 60).toFixed(1),
          hoursWeek: (hbWeek / 60).toFixed(1),
          downloads24h: dlDay,
          uniqueIps24h: ips24,
          qualitySummary: `${flacCount} FLAC / ${opusCount} HQ`,
          risk: riskBadge(riskScore),
          devicesCount: userDevices.length,
        };
      });
  }, [profiles, events, flags, devices, search]);

  const exportCsv = () => {
    const header = [
      "email",
      "status",
      "hours_24h",
      "hours_7d",
      "downloads_24h",
      "unique_ips_24h",
      "risk",
      "quality_override",
    ];
    const rows = userStats.map((s) =>
      [
        s.profile.email,
        s.profile.status,
        s.hoursDay,
        s.hoursWeek,
        s.downloads24h,
        s.uniqueIps24h,
        s.risk.label,
        s.profile.max_quality_override ?? "none",
      ].join(",")
    );
    const blob = new Blob([[header.join(","), ...rows].join("\n")], {
      type: "text/csv",
    });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = `zylo-audit-${new Date().toISOString().slice(0, 10)}.csv`;
    a.click();
    URL.revokeObjectURL(url);
  };

  if (!session) {
    return (
      <div className="app-shell">
        <div className="card login-card">
          <div className="brand">
            <div className="brand-icon">♫</div>
            <div>
              <h1>Zylo Admin</h1>
              <small>Personal-Use Monitoring • by ayushtarani</small>
            </div>
          </div>
          {!isSupabaseConfigured && (
            <p className="pill warn" style={{ marginTop: 14 }}>
              Set VITE_SUPABASE_URL &amp; VITE_SUPABASE_PUBLISHABLE_KEY first.
            </p>
          )}
          <form onSubmit={handleLogin}>
            <input
              type="email"
              placeholder="Admin email"
              value={email}
              onChange={(e) => setEmail(e.target.value)}
              required
            />
            <input
              type="password"
              placeholder="Password"
              value={password}
              onChange={(e) => setPassword(e.target.value)}
              required
            />
            <button className="btn primary" type="submit">
              Sign in
            </button>
          </form>
          {authError && (
            <p style={{ color: "#ff8a80", fontSize: 13 }}>{authError}</p>
          )}
        </div>
      </div>
    );
  }

  const openAlerts = flags.filter((f) => !f.resolved);

  return (
    <div className="app-shell">
      <header className="header">
        <div className="brand">
          <div className="brand-icon">♫</div>
          <div>
            <h1>Zylo Monitoring</h1>
            <small>Anti-Commercial-Use Console • watermark: ayushtarani</small>
          </div>
        </div>
        <div className="btn-row">
          <button className="btn" onClick={loadAll}>Refresh</button>
          <button className="btn" onClick={exportCsv}>Export Audit CSV</button>
          <button className="btn" onClick={() => supabase.auth.signOut()}>
            Sign out
          </button>
        </div>
      </header>

      {notice && (
        <div className="card" style={{ borderColor: "var(--accent)", padding: 12 }}>
          {notice}
        </div>
      )}

      <div className="kpi-grid">
        <div className="card">
          <div className="kpi-label">Live Listeners</div>
          <div className="kpi-value">{liveSessions.length}</div>
        </div>
        <div className="card">
          <div className="kpi-label">Registered Users</div>
          <div className="kpi-value">{profiles.length}</div>
        </div>
        <div className="card">
          <div className="kpi-label">Open Alerts</div>
          <div className="kpi-value" style={{ color: openAlerts.length ? "var(--danger)" : "var(--ok)" }}>
            {openAlerts.length}
          </div>
        </div>
        <div className="card">
          <div className="kpi-label">Active Invites</div>
          <div className="kpi-value">{invites.filter((i) => i.enabled).length}</div>
        </div>
      </div>

      <nav className="tabs">
        <button className={`tab ${tab === "live" ? "active" : ""}`} onClick={() => setTab("live")}>
          Live Now ({liveSessions.length})
        </button>
        <button className={`tab ${tab === "users" ? "active" : ""}`} onClick={() => setTab("users")}>
          Users &amp; Devices
        </button>
        <button className={`tab ${tab === "alerts" ? "active" : ""}`} onClick={() => setTab("alerts")}>
          Flagged Alerts ({openAlerts.length})
        </button>
        <button className={`tab ${tab === "controls" ? "active" : ""}`} onClick={() => setTab("controls")}>
          Controls &amp; Invite Codes
        </button>
      </nav>

      {tab === "live" && (
        <div className="card">
          <h3>Active Playback Sessions (last 2 minutes)</h3>
          {liveSessions.length === 0 ? (
            <p style={{ color: "var(--muted)" }}>No active listeners right now.</p>
          ) : (
            <table>
              <thead>
                <tr>
                  <th>Track</th>
                  <th>Artist</th>
                  <th>Quality</th>
                  <th>Source</th>
                  <th>Device</th>
                  <th>Country</th>
                  <th>Last Ping</th>
                </tr>
              </thead>
              <tbody>
                {liveSessions.map((ev) => {
                  const dev = devices.find((d) => d.installation_id === ev.installation_id);
                  return (
                    <tr key={ev.id}>
                      <td>{ev.track_title || "—"}</td>
                      <td>{ev.artist || "—"}</td>
                      <td><span className="pill ok">{ev.quality_tier}</span></td>
                      <td>{ev.source}</td>
                      <td>{dev?.device_model ?? ev.installation_id.slice(0, 8)}</td>
                      <td>{ev.country ?? "—"}</td>
                      <td>{new Date(ev.created_at).toLocaleTimeString()}</td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          )}
        </div>
      )}

      {tab === "users" && (
        <div className="card">
          <div style={{ display: "flex", justifyContent: "space-between", marginBottom: 14 }}>
            <h3 style={{ margin: 0 }}>Users &amp; Devices</h3>
            <input
              placeholder="Search email or name…"
              value={search}
              onChange={(e) => setSearch(e.target.value)}
            />
          </div>
          <table>
            <thead>
              <tr>
                <th>User</th>
                <th>Status</th>
                <th>24h / 7d hrs</th>
                <th>Downloads</th>
                <th>IPs/24h</th>
                <th>Quality Mix</th>
                <th>Risk Score</th>
                <th>Actions</th>
              </tr>
            </thead>
            <tbody>
              {userStats.map((s) => (
                <tr key={s.profile.id}>
                  <td>
                    <strong>{s.profile.display_name || s.profile.email}</strong>
                    <br />
                    <small style={{ color: "var(--muted)" }}>
                      {s.profile.email} • {s.devicesCount} device(s)
                    </small>
                  </td>
                  <td>
                    <span
                      className={`pill ${
                        s.profile.status === "active"
                          ? "ok"
                          : s.profile.status === "flagged"
                            ? "warn"
                            : "danger"
                      }`}
                    >
                      {s.profile.status}
                    </span>
                  </td>
                  <td>{s.hoursDay}h / {s.hoursWeek}h</td>
                  <td>{s.downloads24h}</td>
                  <td>{s.uniqueIps24h}</td>
                  <td>{s.qualitySummary}</td>
                  <td><span className={`pill ${s.risk.cls}`}>{s.risk.label}</span></td>
                  <td>
                    <div className="btn-row">
                      <button
                        className="btn"
                        onClick={() =>
                          runAdminAction(
                            { action: "cap_quality", user_id: s.profile.id, max_quality_override: "data_saver" },
                            "Cap to Data Saver"
                          )
                        }
                      >
                        Cap Data Saver
                      </button>
                      {s.profile.status === "active" || s.profile.status === "flagged" ? (
                        <button
                          className="btn danger"
                          onClick={() =>
                            runAdminAction(
                              { action: "suspend_user", user_id: s.profile.id },
                              "Suspend user"
                            )
                          }
                        >
                          Suspend
                        </button>
                      ) : (
                        <button
                          className="btn primary"
                          onClick={() =>
                            runAdminAction(
                              { action: "reactivate_user", user_id: s.profile.id },
                              "Reactivate user"
                            )
                          }
                        >
                          Restore
                        </button>
                      )}
                    </div>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      {tab === "alerts" && (
        <div className="card">
          <h3>Flagged Anomaly Alerts</h3>
          {flags.length === 0 ? (
            <p style={{ color: "var(--muted)" }}>No commercial-use alerts triggered.</p>
          ) : (
            <table>
              <thead>
                <tr>
                  <th>Severity</th>
                  <th>Reason</th>
                  <th>Evidence</th>
                  <th>Time</th>
                  <th>Action</th>
                </tr>
              </thead>
              <tbody>
                {flags.map((f) => (
                  <tr key={f.id}>
                    <td>
                      <span className={`pill ${f.severity === "high" ? "danger" : "warn"}`}>
                        {f.severity}
                      </span>
                    </td>
                    <td>{f.reason}</td>
                    <td><code style={{ fontSize: 11 }}>{JSON.stringify(f.evidence_json)}</code></td>
                    <td>{new Date(f.created_at).toLocaleString()}</td>
                    <td>
                      {f.resolved ? (
                        <span className="pill ok">Cleared</span>
                      ) : (
                        <button
                          className="btn"
                          onClick={() =>
                            runAdminAction(
                              { action: "clear_flag", flag_id: f.id, user_id: f.user_id },
                              "Clear flag"
                            )
                          }
                        >
                          Clear Flag
                        </button>
                      )}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}
        </div>
      )}

      {tab === "controls" && (
        <div className="card">
          <h3>Generate Invite Code</h3>
          <div className="btn-row" style={{ marginBottom: 18 }}>
            <input
              placeholder="Note (e.g. Friend name)"
              value={inviteNote}
              onChange={(e) => setInviteNote(e.target.value)}
            />
            <input
              type="number"
              min={1}
              max={20}
              value={inviteMaxUses}
              onChange={(e) => setInviteMaxUses(Number(e.target.value))}
              style={{ width: 90 }}
            />
            <button
              className="btn primary"
              onClick={() =>
                runAdminAction(
                  { action: "create_invite", note: inviteNote, max_uses: inviteMaxUses },
                  "Create invite"
                )
              }
            >
              Generate Code
            </button>
          </div>
          <table>
            <thead>
              <tr>
                <th>Code</th>
                <th>Note</th>
                <th>Uses</th>
                <th>Status</th>
                <th>Toggle</th>
              </tr>
            </thead>
            <tbody>
              {invites.map((inv) => (
                <tr key={inv.code}>
                  <td><strong>{inv.code}</strong></td>
                  <td>{inv.note || "—"}</td>
                  <td>{inv.uses_count} / {inv.max_uses}</td>
                  <td>
                    <span className={`pill ${inv.enabled ? "ok" : "danger"}`}>
                      {inv.enabled ? "Active" : "Disabled"}
                    </span>
                  </td>
                  <td>
                    <button
                      className="btn"
                      onClick={() =>
                        runAdminAction(
                          { action: "toggle_invite", code: inv.code, enabled: !inv.enabled },
                          "Toggle invite"
                        )
                      }
                    >
                      {inv.enabled ? "Disable" : "Enable"}
                    </button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      <footer className="footer">
        Zylo Personal Music Player • Built &amp; Signed by <strong>ayushtarani</strong>
      </footer>
    </div>
  );
}
