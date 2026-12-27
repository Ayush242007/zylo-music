# Zylo Usage Monitoring & Admin Dashboard Setup

> Signed by **ayushtarani** • Personal, non-commercial use only.

This guide explains how to deploy the Supabase anti-commercial-abuse backend (`backend/supabase/`) and the dark React + Vite admin dashboard (`admin_dashboard/`).

---

## 1. Create a Supabase Project

1. Go to [supabase.com](https://supabase.com) and create a new free-tier project.
2. In **Project Settings → API**, note:
   - **Project URL** (e.g., `https://xyzcompany.supabase.co`)
   - **Publishable Key** (safe to pass to Flutter via `--dart-define` and to `admin_dashboard/.env`)
   - **DO NOT** put the `service_role` key inside the Flutter app or `admin_dashboard/`.

---

## 2. Run the Database Schema

1. Open **SQL Editor** in your Supabase dashboard.
2. Paste the full contents of `backend/supabase/schema.sql` and click **Run**.
   This creates:
   - `users_profile` (role, status, `max_quality_override`, `invite_code`)
   - `devices` (random installation ID, model, OS version, app version)
   - `playback_events` (Realtime enabled)
   - `abuse_flags` (Realtime enabled)
   - `abuse_rules` (editable commercial-use anomaly thresholds)
   - `invite_codes`
   - Strict **Row-Level Security (RLS)** policies so regular users can never read others' data or escalate their own `role`/`status`.

---

## 3. Deploy Edge Functions

Install the Supabase CLI (`npm install -g supabase` or `npx supabase`) and run from `/home/antigravity/pulse`:

```bash
supabase login
supabase link --project-ref <YOUR_PROJECT_REF>

supabase functions deploy track-session
supabase functions deploy admin-actions
```

Supabase automatically injects `SUPABASE_URL`, `SUPABASE_ANON_KEY`, and `SUPABASE_SERVICE_ROLE_KEY` into Edge Functions.

---

## 4. Promote Your First Admin User

1. Sign up once from the Zylo app (**Settings → Account & Personal-Use Monitoring → Sign Up**) or create a user in **Supabase Auth → Users**.
2. Run in **SQL Editor**:

```sql
update public.users_profile
set role = 'admin', status = 'active'
where email = 'your-email@example.com';
```

---

## 5. Pass Keys to the Flutter App (Compile-Time Only)

Copy `config.env.example` to `config.env` (already in `.gitignore`):

```env
SUPABASE_URL=https://YOUR_PROJECT_REF.supabase.co
SUPABASE_PUBLISHABLE_KEY=YOUR_PUBLISHABLE_KEY
```

Build or run using `--dart-define-from-file`:

```bash
# Debug APK
flutter build apk --debug --dart-define-from-file=config.env

# Compact arm64 release APK (~21 MB)
flutter build apk --release --target-platform android-arm64 --dart-define-from-file=config.env
```

*(If you omit `--dart-define-from-file=config.env`, Zylo still runs completely offline/locally without monitoring login.)*

---

## 6. Run / Deploy the Admin Dashboard

```bash
cd admin_dashboard
cp .env.example .env
# Fill VITE_SUPABASE_URL and VITE_SUPABASE_PUBLISHABLE_KEY
npm install
npm run dev      # Local development
npm run build    # Production static bundle in admin_dashboard/dist/
```

You can host `admin_dashboard/dist/` for free on Vercel, Netlify, or Cloudflare Pages (set `VITE_SUPABASE_URL` and `VITE_SUPABASE_PUBLISHABLE_KEY` in the host's environment variables).

### Admin Dashboard Views
- **Live Now** — Real-time active listeners, current track & quality, device model, session duration.
- **Users & Devices** — Daily/7-day listening hours, downloads, unique IPs/24h, quality breakdown, and Commercial Risk Score (`Normal` / `Watch` / `Likely Business`).
- **Flagged Alerts** — Exact anomaly reason and evidence JSON.
- **Controls & Invite Codes** — Clear Flag, Suspend/Revoke, Cap Quality to Data Saver, Generate/Disable Invite Codes, and Export Audit CSV.
