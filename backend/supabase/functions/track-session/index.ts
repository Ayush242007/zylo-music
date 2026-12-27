// Supabase Edge Function: track-session
// Validates user JWT, records device + playback/download events, runs
// configurable commercial-use anomaly detection rules, inserts abuse_flags,
// and returns { status, max_quality_override, message }.

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

async function sha256Hex(input: string): Promise<string> {
  const data = new TextEncoder().encode(input);
  const digest = await crypto.subtle.digest("SHA-256", data);
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY")!;

    const authHeader = req.headers.get("Authorization") ?? "";
    const userClient = createClient(supabaseUrl, anonKey, {
      global: { headers: { Authorization: authHeader } },
    });
    const {
      data: { user },
      error: authErr,
    } = await userClient.auth.getUser();

    if (authErr || !user) {
      return new Response(JSON.stringify({ error: "Unauthorized" }), {
        status: 401,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    const admin = createClient(supabaseUrl, serviceRoleKey);
    const body = await req.json();
    const {
      installation_id,
      device_model = "Unknown",
      os_version = "",
      app_version = "1.0.0",
      event_type = "heartbeat",
      track_id = "",
      track_title = "",
      artist = "",
      quality_tier = "high_quality",
      source = "auto",
      is_offline = false,
      country = req.headers.get("cf-ipcountry") ?? null,
    } = body;

    const rawIp =
      req.headers.get("x-forwarded-for")?.split(",")[0]?.trim() ??
      req.headers.get("cf-connecting-ip") ??
      "unknown";
    const ipHash = await sha256Hex(`${rawIp}:${user.id.slice(0, 8)}`);

    // Upsert device heartbeat
    if (installation_id) {
      await admin.from("devices").upsert({
        installation_id,
        user_id: user.id,
        device_model,
        os_version,
        app_version,
        last_seen_at: new Date().toISOString(),
      });
    }

    // Insert event
    await admin.from("playback_events").insert({
      user_id: user.id,
      installation_id: installation_id ?? "unknown",
      track_id,
      track_title,
      artist,
      quality_tier,
      source,
      is_offline,
      event_type,
      ip_hash: ipHash,
      country,
    });

    // Fetch current profile & configurable thresholds
    const [{ data: profile }, { data: rulesRows }] = await Promise.all([
      admin
        .from("users_profile")
        .select("status, max_quality_override")
        .eq("id", user.id)
        .single(),
      admin.from("abuse_rules").select("*").eq("enabled", true),
    ]);

    const rules = new Map<string, number>();
    for (const r of rulesRows ?? []) {
      rules.set(r.rule_key, Number(r.threshold_value));
    }

    const now = Date.now();
    const oneHourAgo = new Date(now - 60 * 60 * 1000).toISOString();
    const oneDayAgo = new Date(now - 24 * 60 * 60 * 1000).toISOString();
    const threeDaysAgo = new Date(now - 72 * 60 * 60 * 1000).toISOString();
    const twoMinutesAgo = new Date(now - 2 * 60 * 1000).toISOString();

    const newFlags: Array<{
      reason: string;
      severity: string;
      evidence_json: Record<string, unknown>;
    }> = [];

    // Rule 1: Concurrent streams (> 1 active installation in last 2 min)
    const maxConcurrent = rules.get("concurrent_streams") ?? 1;
    const { data: recentActive } = await admin
      .from("playback_events")
      .select("installation_id, ip_hash")
      .eq("user_id", user.id)
      .in("event_type", ["stream_start", "heartbeat"])
      .gte("created_at", twoMinutesAgo);
    const activeDevices = new Set((recentActive ?? []).map((e) => e.installation_id));
    if (activeDevices.size > maxConcurrent) {
      newFlags.push({
        reason: `${activeDevices.size} concurrent active streams detected on one account`,
        severity: "high",
        evidence_json: {
          active_devices: activeDevices.size,
          ips: new Set((recentActive ?? []).map((e) => e.ip_hash)).size,
        },
      });
    }

    // Rule 2: Distinct IPs in 24h
    const maxIps = rules.get("distinct_ips_24h") ?? 3;
    const { data: dayEvents } = await admin
      .from("playback_events")
      .select("ip_hash, event_type, created_at")
      .eq("user_id", user.id)
      .gte("created_at", oneDayAgo);
    const distinctIps = new Set(
      (dayEvents ?? []).map((e) => e.ip_hash).filter(Boolean),
    );
    if (distinctIps.size > maxIps) {
      newFlags.push({
        reason: `${distinctIps.size} distinct IP addresses used in the past 24 hours`,
        severity: "medium",
        evidence_json: { distinct_ips_24h: distinctIps.size },
      });
    }

    // Rule 3: Downloads in 24h
    const maxDownloads = rules.get("downloads_24h") ?? 200;
    const dlCount = (dayEvents ?? []).filter((e) => e.event_type === "download").length;
    if (dlCount > maxDownloads) {
      newFlags.push({
        reason: `${dlCount} encrypted downloads in 24h (threshold ${maxDownloads})`,
        severity: "high",
        evidence_json: { downloads_24h: dlCount },
      });
    }

    // Rule 4: Continuous hours/day for 3 consecutive days (heartbeats = 1 min each)
    const maxHours = rules.get("continuous_hours_per_day") ?? 10;
    const { data: threeDayHb } = await admin
      .from("playback_events")
      .select("created_at")
      .eq("user_id", user.id)
      .eq("event_type", "heartbeat")
      .gte("created_at", threeDaysAgo);
    const dayBuckets = new Map<string, number>();
    for (const row of threeDayHb ?? []) {
      const dayKey = String(row.created_at).slice(0, 10);
      dayBuckets.set(dayKey, (dayBuckets.get(dayKey) ?? 0) + 1);
    }
    const heavyDays = Array.from(dayBuckets.entries()).filter(
      ([, mins]) => mins >= maxHours * 60,
    );
    if (heavyDays.length >= 3) {
      newFlags.push({
        reason: `Over ${maxHours} hrs/day continuous playback for ${heavyDays.length} days`,
        severity: "high",
        evidence_json: {
          days: heavyDays.map(([day, mins]) => ({
            day,
            hours: Number((mins / 60).toFixed(1)),
          })),
        },
      });
    }

    // Rule 5: Kiosk loop pattern (same track started rapidly in 1h)
    if (event_type === "stream_start" && track_id) {
      const maxRepeats = rules.get("kiosk_loop_repeats") ?? 15;
      const { count } = await admin
        .from("playback_events")
        .select("id", { count: "exact", head: true })
        .eq("user_id", user.id)
        .eq("event_type", "stream_start")
        .eq("track_id", track_id)
        .gte("created_at", oneHourAgo);
      if ((count ?? 0) >= maxRepeats) {
        newFlags.push({
          reason: `Rapid kiosk-loop pattern (${count} plays of "${track_title}" in 1h)`,
          severity: "medium",
          evidence_json: { track_id, track_title, plays_1h: count },
        });
      }
    }

    if (newFlags.length > 0) {
      for (const flag of newFlags) {
        await admin.from("abuse_flags").insert({
          user_id: user.id,
          reason: flag.reason,
          severity: flag.severity,
          evidence_json: flag.evidence_json,
        });
      }
      if (profile?.status === "active") {
        await admin
          .from("users_profile")
          .update({ status: "flagged", updated_at: new Date().toISOString() })
          .eq("id", user.id);
      }
    }

    const effectiveStatus =
      newFlags.length > 0 && profile?.status === "active"
        ? "flagged"
        : (profile?.status ?? "active");

    return new Response(
      JSON.stringify({
        status: effectiveStatus,
        max_quality_override: profile?.max_quality_override ?? null,
        message:
          effectiveStatus === "suspended" || effectiveStatus === "revoked"
            ? "Access Paused — Contact Admin"
            : null,
      }),
      {
        status: 200,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      },
    );
  } catch (err) {
    return new Response(JSON.stringify({ error: String(err) }), {
      status: 500,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }
});
