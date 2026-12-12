-- Lil Dipper encrypted sync: server schema (see SYNC_DESIGN.md).
--
-- The server stores only ciphertext. It can see: opaque record ids (HMACs),
-- each record's HLC (a timestamp plus random device tag), key ids, padded
-- ciphertext sizes, device public keys and generic device labels.
--
-- Every table has row-level security. Writes to `records` and device
-- revocation go through SECURITY DEFINER functions so the rules below hold
-- regardless of what a client sends.

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------- devices

create table public.devices (
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  id          uuid not null,
  public_key  text not null check (char_length(public_key) = 44),        -- base64 X25519
  label       text not null check (char_length(label) between 1 and 40),  -- app-generated
  session_id  uuid,                                                       -- auth session that registered it
  created_at  timestamptz not null default now(),
  revoked_at  timestamptz,
  primary key (user_id, id)
);
alter table public.devices enable row level security;

-- True unless the caller's auth session belongs to a revoked device.
create function public.session_ok() returns boolean
language sql stable security definer set search_path = '' as $$
  select auth.uid() is not null and not exists (
    select 1 from public.devices d
    where d.user_id = auth.uid()
      and d.revoked_at is not null
      and d.session_id = nullif(auth.jwt() ->> 'session_id', '')::uuid
  )
$$;

create policy devices_read on public.devices
  for select to authenticated using (user_id = auth.uid() and public.session_ok());

-- Registers (or re-registers after sign-in) this device. Revoked devices
-- can't come back with the same id.
create function public.register_device(device uuid, public_key text, label text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null then raise exception 'not signed in' using errcode = '42501'; end if;
  if exists (select 1 from public.devices d
             where d.user_id = auth.uid() and d.id = device and d.revoked_at is not null) then
    raise exception 'device revoked' using errcode = '42501', hint = 'device_revoked';
  end if;
  insert into public.devices (user_id, id, public_key, label, session_id)
  values (auth.uid(), device, public_key, label, nullif(auth.jwt() ->> 'session_id', '')::uuid)
  on conflict (user_id, id) do update
    set session_id = excluded.session_id, label = excluded.label
    where devices.public_key = excluded.public_key;
end $$;

-- Revokes a device: marks it, removes its wrapped keys and ends its auth
-- session so its refresh token stops working.
create function public.revoke_device(device uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare sid uuid;
begin
  if not public.session_ok() then raise exception 'not allowed' using errcode = '42501'; end if;
  update public.devices set revoked_at = now()
    where user_id = auth.uid() and id = device and revoked_at is null
    returning session_id into sid;
  delete from public.wrapped_keys where user_id = auth.uid() and recipient = device::text;
  if sid is not null then
    delete from auth.sessions where id = sid and user_id = auth.uid();
  end if;
end $$;

-- ---------------------------------------------------------------- keys

create table public.wrapped_keys (
  user_id    uuid not null default auth.uid() references auth.users on delete cascade,
  recipient  text not null check (recipient ~ '^(recovery|recovery-secret|recovery-public|[0-9a-f-]{36})$'),
  key_id     int  not null check (key_id >= 0),
  blob       jsonb not null check (pg_column_size(blob) < 4096),
  created_at timestamptz not null default now(),
  primary key (user_id, recipient, key_id)
);
alter table public.wrapped_keys enable row level security;

create policy keys_read on public.wrapped_keys
  for select to authenticated using (user_id = auth.uid() and public.session_ok());
create policy keys_insert on public.wrapped_keys
  for insert to authenticated with check (user_id = auth.uid() and public.session_ok());
create policy keys_update on public.wrapped_keys
  for update to authenticated using (user_id = auth.uid() and public.session_ok())
  with check (user_id = auth.uid());

-- ---------------------------------------------------------------- records

create sequence public.records_seq;

create table public.records (
  user_id     uuid not null default auth.uid() references auth.users on delete cascade,
  id          uuid not null,
  seq         bigint not null,
  hlc         text collate "C" not null check (hlc ~ '^[0-9]{15}-[0-9]{5}-[A-Za-z0-9_-]{1,32}$'),
  key_id      int  not null,
  nonce       text not null check (char_length(nonce) = 32),               -- base64, 24 bytes
  ciphertext  text not null check (char_length(ciphertext) < 90000),       -- base64
  updated_at  timestamptz not null default now(),
  primary key (user_id, id)
);
create index records_user_seq on public.records (user_id, seq);
alter table public.records enable row level security;

create policy records_read on public.records
  for select to authenticated using (user_id = auth.uid() and public.session_ok());
-- No insert/update/delete policies: writes only through push_records().

-- Conditional upsert: a record is replaced only by a strictly newer
-- (hlc, key_id), so an old version pushed late never wins. Pushes for one
-- user are serialised, so `seq` order equals commit order and readers that
-- page by `seq > cursor` never skip a row.
create function public.push_records(batch jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  uid uuid := auth.uid();
  current_key int;
  r jsonb;
begin
  if not public.session_ok() then raise exception 'not allowed' using errcode = '42501'; end if;
  if jsonb_typeof(batch) <> 'array' or jsonb_array_length(batch) > 500 then
    raise exception 'bad batch' using errcode = '22023';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(uid::text, 0));
  select coalesce(max(key_id), 0) into current_key
    from public.wrapped_keys where user_id = uid and recipient = 'recovery';
  for r in select * from jsonb_array_elements(batch) loop
    if (r ->> 'key_id')::int < current_key then
      raise exception 'stale key' using errcode = 'P0001', hint = 'stale_key:' || current_key;
    end if;
    insert into public.records as t (user_id, id, seq, hlc, key_id, nonce, ciphertext)
    values (uid, (r ->> 'id')::uuid, nextval('public.records_seq'), r ->> 'hlc',
            (r ->> 'key_id')::int, r ->> 'nonce', r ->> 'ciphertext')
    on conflict (user_id, id) do update
      set seq = excluded.seq, hlc = excluded.hlc, key_id = excluded.key_id,
          nonce = excluded.nonce, ciphertext = excluded.ciphertext, updated_at = now()
      where (excluded.hlc collate "C", excluded.key_id) > (t.hlc collate "C", t.key_id);
  end loop;
end $$;

-- ---------------------------------------------------------------- deletion

-- "Delete synced data": removes everything for the caller, then the auth
-- user itself.
create function public.delete_account() returns void
language plpgsql security definer set search_path = '' as $$
declare uid uuid := auth.uid();
begin
  if not public.session_ok() then raise exception 'not allowed' using errcode = '42501'; end if;
  delete from public.records where user_id = uid;
  delete from public.wrapped_keys where user_id = uid;
  delete from public.devices where user_id = uid;
  delete from auth.users where id = uid;
end $$;

-- ---------------------------------------------------------------- grants

revoke all on function public.push_records(jsonb), public.register_device(uuid, text, text),
  public.revoke_device(uuid), public.delete_account(), public.session_ok() from public, anon;
grant execute on function public.push_records(jsonb), public.register_device(uuid, text, text),
  public.revoke_device(uuid), public.delete_account(), public.session_ok() to authenticated;
revoke all on public.records, public.devices, public.wrapped_keys from anon;
-- Explicit, minimal table access, so this works whether or not the project
-- grants new tables to the API automatically. Writes to records and devices
-- only happen through the functions above; RLS still limits every row.
revoke all on public.records, public.devices, public.wrapped_keys from authenticated;
grant select on public.records, public.devices to authenticated;
grant select, insert, update on public.wrapped_keys to authenticated;
