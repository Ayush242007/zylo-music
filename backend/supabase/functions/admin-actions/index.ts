// Supabase Edge Function: admin-actions
// Admin-only server-side action endpoint (verifies role === 'admin' from DB).
// Supports: clear_flag, suspend_user, revoke_user, reactivate_user,
// cap_quality, create_invite, toggle_invite.

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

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
    const { data: callerProfile } = await admin
      .from("users_profile")
      .select("role")
      .eq("id", user.id)
      .single();

    if (callerProfile?.role !== "admin") {
      return new Response(JSON.stringify({ error: "Forbidden: Admin only" }), {
        status: 403,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    const body = await req.json();
    const { action } = body;

    switch (action) {
      case "clear_flag": {
        await admin
          .from("abuse_flags")
          .update({
            resolved: true,
            resolved_at: new Date().toISOString(),
            resolved_by: user.id,
          })
          .eq("id", body.flag_id);
        if (body.user_id) {
          const { count } = await admin
            .from("abuse_flags")
            .select("id", { count: "exact", head: true })
            .eq("user_id", body.user_id)
            .eq("resolved", false);
          if ((count ?? 0) === 0) {
            await admin
              .from("users_profile")
              .update({ status: "active", updated_at: new Date().toISOString() })
              .eq("id", body.user_id)
              .eq("status", "flagged");
          }
        }
        break;
      }

      case "suspend_user":
      case "revoke_user":
      case "reactivate_user": {
        const nextStatus =
          action === "suspend_user"
            ? "suspended"
            : action === "revoke_user"
              ? "revoked"
              : "active";
        await admin
          .from("users_profile")
          .update({ status: nextStatus, updated_at: new Date().toISOString() })
          .eq("id", body.user_id);
        break;
      }

      case "cap_quality": {
        await admin
          .from("users_profile")
          .update({
            max_quality_override: body.max_quality_override ?? null,
            updated_at: new Date().toISOString(),
          })
          .eq("id", body.user_id);
        break;
      }

      case "create_invite": {
        const code =
          body.code?.trim()?.toUpperCase() ||
          `ZYLO-${crypto.randomUUID().slice(0, 6).toUpperCase()}`;
        await admin.from("invite_codes").insert({
          code,
          created_by: user.id,
          note: body.note ?? "",
          max_uses: Number(body.max_uses ?? 1),
          enabled: true,
        });
        return new Response(JSON.stringify({ ok: true, code }), {
          status: 200,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        });
      }

      case "toggle_invite": {
        await admin
          .from("invite_codes")
          .update({ enabled: Boolean(body.enabled) })
          .eq("code", body.code);
        break;
      }

      default:
        return new Response(JSON.stringify({ error: "Unknown action" }), {
          status: 400,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        });
    }

    return new Response(JSON.stringify({ ok: true }), {
      status: 200,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  } catch (err) {
    return new Response(JSON.stringify({ error: String(err) }), {
      status: 500,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }
});
