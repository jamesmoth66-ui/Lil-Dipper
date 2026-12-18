-- Lil Dipper reminders over Web Push (the iPhone home-screen web app).
--
-- The server learns only: a browser's push endpoint, the times of day it
-- wants to be woken (local "HH:MM", derived from reminder settings, never
-- from predictions) and its time zone. Pushes carry no payload; the app's
-- service worker decides on the device what to show, so no cycle dates,
-- predictions or reminder texts ever reach the server.
--
-- The `send-reminders` Edge Function runs every 5 minutes (pg_cron, see
-- supabase/README.md) and calls claim_due_push_subscriptions(), which marks
-- what it returns as sent. Calling it again in the same window returns
-- nothing, so an extra or unauthenticated invocation can't cause repeats.

create table public.push_subscriptions (
  id           uuid primary key default gen_random_uuid(),
  user_id      uuid not null default auth.uid() references auth.users (id) on delete cascade,
  -- Only the browsers' own push services: the function POSTs to this URL.
  endpoint     text not null unique check (
                 length(endpoint) <= 1024 and endpoint ~ ('^https://(fcm\.googleapis\.com|web\.push\.apple\.com'
                 || '|[a-z0-9-]+\.push\.services\.mozilla\.com|[a-z0-9-]+\.notify\.windows\.com)/')),
  times        text[] not null default '{}',
  tz           text not null check (length(tz) <= 64),
  last_sent_at timestamptz,
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

create index push_subscriptions_user on public.push_subscriptions (user_id);

alter table public.push_subscriptions enable row level security;

-- Each user sees and manages only their own browsers' subscriptions.
create policy push_read on public.push_subscriptions
  for select to authenticated using (user_id = auth.uid());
create policy push_insert on public.push_subscriptions
  for insert to authenticated with check (user_id = auth.uid());
create policy push_update on public.push_subscriptions
  for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy push_delete on public.push_subscriptions
  for delete to authenticated using (user_id = auth.uid());

-- Validates what clients send (each time exactly "HH:MM", at most 8, a known
-- time zone, at most 10 browsers per user) and keeps updated_at current.
-- last_sent_at is protected by column grants below, not here, so the claim
-- function can set it.
create function public.push_subscriptions_guard() returns trigger
language plpgsql set search_path = '' as $$
begin
  if cardinality(new.times) > 8 or exists (
    select 1 from unnest(new.times) t
    where t is null or t !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
  ) then
    raise exception 'times must be up to 8 values like 09:00' using errcode = '22023';
  end if;
  if not exists (select 1 from pg_catalog.pg_timezone_names where name = new.tz) then
    raise exception 'unknown time zone' using errcode = '22023';
  end if;
  if tg_op = 'INSERT' then
    -- Serialise inserts per user so concurrent ones can't pass the cap.
    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtext(new.user_id::text));
  end if;
  if tg_op = 'INSERT' and (
    select count(*) from public.push_subscriptions s
    where s.user_id = new.user_id and s.endpoint <> new.endpoint -- re-syncing one is fine
  ) >= 10 then
    raise exception 'too many push subscriptions' using errcode = '54000';
  end if;
  new.updated_at := now();
  return new;
end $$;

create trigger push_subscriptions_guard
  before insert or update of endpoint, times, tz on public.push_subscriptions
  for each row execute function public.push_subscriptions_guard();

-- Subscriptions with a time that fell in the last `window_minutes` (local
-- time) and hasn't been sent since that moment. Marks them sent and returns
-- them, atomically (row locks make a concurrent second call wait and then
-- see the new last_sent_at), so each time of day is pushed at most once.
create function public.claim_due_push_subscriptions(window_minutes int default 5)
returns table (id uuid, endpoint text)
language sql security definer set search_path = '' as $$
  update public.push_subscriptions s
  set last_sent_at = now()
  where exists (
    select 1
    from (
      select (floor(extract(epoch from ((now() at time zone s.tz)::time - t::time)) / 60)::int + 1440) % 1440 as ago
      from unnest(s.times) t
      where t ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
    ) slot
    where slot.ago < window_minutes
      -- not yet sent since this slot's moment (now, rounded down, minus ago)
      and (s.last_sent_at is null
           or s.last_sent_at < date_trunc('minute', now()) - make_interval(mins => slot.ago))
  )
  returning s.id, s.endpoint
$$;

-- Push services answer 404/410 for subscriptions that no longer exist.
create function public.drop_push_subscription(sub uuid) returns void
language sql security definer set search_path = '' as $$
  delete from public.push_subscriptions where id = sub
$$;

-- ---------------------------------------------------------------- grants

revoke all on function public.claim_due_push_subscriptions(int), public.drop_push_subscription(uuid)
  from public, anon, authenticated;
grant execute on function public.claim_due_push_subscriptions(int), public.drop_push_subscription(uuid)
  to service_role;
revoke all on public.push_subscriptions from anon, authenticated;
-- Clients may only set endpoint, times and tz; user_id comes from the
-- default (and RLS), last_sent_at only from the claim function.
grant select, delete on public.push_subscriptions to authenticated;
grant insert (endpoint, times, tz), update (endpoint, times, tz) on public.push_subscriptions to authenticated;
