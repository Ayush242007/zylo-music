-- =============================================================================
-- Zylo (by ayushtarani) — Personal-Use Monitoring & Anti-Commercial-Abuse Schema
-- Deploy via Supabase SQL Editor or `supabase db push`
-- =============================================================================

create extension if not exists "pgcrypto";

-- 1. User profiles & enforcement status
create table if not exists public.users_profile (
  id uuid primary key references auth.users(id) on delete cascade,
  email text not null,
  display_name text not null default '',
  role text not null default 'user' check (role in ('user', 'admin')),
  status text not null default 'active' check (status in ('active', 'flagged', 'suspended', 'revoked')),
  max_quality_override text check (max_quality_override in ('hi_res_lossless', 'lossless', 'high_quality', 'data_saver')),
  invite_code text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- 2. Registered devices (random installation UUID only — NO IMEI/contacts/phone)
create table if not exists public.devices (
  installation_id text primary key,
  user_id uuid not null references public.users_profile(id) on delete cascade,
  device_model text not null default 'Unknown',
  os_version text not null default '',
  app_version text not null default '1.0.0',
  last_seen_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);

-- 3. Playback & download session events
create table if not exists public.playback_events (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users_profile(id) on delete cascade,
  installation_id text not null,
  track_id text not null default '',
  track_title text not null default '',
  artist text not null default '',
  quality_tier text not null default 'high_quality',
  source text not null default 'auto',
  is_offline boolean not null default false,
  event_type text not null check (event_type in ('app_open', 'stream_start', 'heartbeat', 'stream_stop', 'download')),
  ip_hash text,
  country text,
  created_at timestamptz not null default now()
);

create index if not exists idx_playback_events_user_time
  on public.playback_events (user_id, created_at desc);
create index if not exists idx_playback_events_type_time
  on public.playback_events (event_type, created_at desc);

-- 4. Automated abuse flags explaining exact anomaly evidence
create table if not exists public.abuse_flags (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users_profile(id) on delete cascade,
  reason text not null,
  severity text not null default 'medium' check (severity in ('low', 'medium', 'high')),
  evidence_json jsonb not null default '{}'::jsonb,
  resolved boolean not null default false,
  resolved_at timestamptz,
  resolved_by uuid references public.users_profile(id),
  created_at timestamptz not null default now()
);

-- 5. Configurable commercial-use detection rules
create table if not exists public.abuse_rules (
  rule_key text primary key,
  description text not null,
  threshold_value numeric not null,
  window_hours integer not null default 24,
  enabled boolean not null default true,
  updated_at timestamptz not null default now()
);

insert into public.abuse_rules (rule_key, description, threshold_value, window_hours, enabled)
values
  ('continuous_hours_per_day', 'Flag when daily playback exceeds threshold hours for 3+ consecutive days', 10, 24, true),
  ('concurrent_streams', 'Flag when simultaneous active streams exceed threshold on one account', 1, 1, true),
  ('distinct_ips_24h', 'Flag when distinct hashed IPs in 24h exceed threshold', 3, 24, true),
  ('downloads_24h', 'Flag when encrypted downloads in 24h exceed threshold', 200, 24, true),
  ('kiosk_loop_repeats', 'Flag rapid identical track restarts per hour (kiosk/store loop)', 15, 1, true)
on conflict (rule_key) do nothing;

-- 6. Optional invite codes gate
create table if not exists public.invite_codes (
  code text primary key,
  created_by uuid references public.users_profile(id),
  note text not null default '',
  max_uses integer not null default 1,
  uses_count integer not null default 0,
  enabled boolean not null default true,
  expires_at timestamptz,
  created_at timestamptz not null default now()
);

-- Automatically create users_profile row on Supabase Auth signup
create or replace function public.handle_new_user()
returns trigger as $$
begin
  insert into public.users_profile (id, email, display_name, invite_code)
  values (
    new.id,
    coalesce(new.email, ''),
    coalesce(new.raw_user_meta_data->>'display_name', split_part(coalesce(new.email, 'user'), '@', 1)),
    new.raw_user_meta_data->>'invite_code'
  )
  on conflict (id) do nothing;
  return new;
end;
$$ language plpgsql security definer;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute procedure public.handle_new_user();

-- =============================================================================
-- Helper: is_admin()
-- =============================================================================
create or replace function public.is_admin()
returns boolean as $$
  select exists (
    select 1 from public.users_profile
    where id = auth.uid() and role = 'admin'
  );
$$ language sql security definer stable;

-- =============================================================================
-- Strict Row-Level Security (RLS)
-- Regular users can ONLY read their own profile/devices/events and NEVER
-- modify their own role, status, or max_quality_override.
-- =============================================================================
alter table public.users_profile enable row level security;
alter table public.devices enable row level security;
alter table public.playback_events enable row level security;
alter table public.abuse_flags enable row level security;
alter table public.abuse_rules enable row level security;
alter table public.invite_codes enable row level security;

-- users_profile policies
create policy "Users can read own profile"
  on public.users_profile for select
  using (auth.uid() = id or public.is_admin());

create policy "Admins can update any profile"
  on public.users_profile for update
  using (public.is_admin())
  with check (public.is_admin());

-- devices policies
create policy "Users read own devices"
  on public.devices for select
  using (auth.uid() = user_id or public.is_admin());

create policy "Users upsert own devices"
  on public.devices for insert
  with check (auth.uid() = user_id);

create policy "Users update own devices"
  on public.devices for update
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

-- playback_events policies (written primarily via track-session Edge Function)
create policy "Users read own events"
  on public.playback_events for select
  using (auth.uid() = user_id or public.is_admin());

create policy "Users insert own events"
  on public.playback_events for insert
  with check (auth.uid() = user_id);

-- abuse_flags policies (admin only)
create policy "Admins manage abuse flags"
  on public.abuse_flags for all
  using (public.is_admin())
  with check (public.is_admin());

-- abuse_rules policies (admin only)
create policy "Admins manage abuse rules"
  on public.abuse_rules for all
  using (public.is_admin())
  with check (public.is_admin());

-- invite_codes policies (admin only)
create policy "Admins manage invite codes"
  on public.invite_codes for all
  using (public.is_admin())
  with check (public.is_admin());

-- Enable Realtime on playback_events and abuse_flags for Live Now dashboard
alter publication supabase_realtime add table public.playback_events;
alter publication supabase_realtime add table public.abuse_flags;
