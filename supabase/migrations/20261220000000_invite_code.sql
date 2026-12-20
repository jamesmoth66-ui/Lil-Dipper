-- Shared invite code for sync sign-up.
--
-- With "Allow new users to sign up" turned on, anyone could create an account.
-- This trigger refuses every new account whose sign-up does not carry a valid
-- invite code (the app sends it as user metadata, `invite_code`). Existing
-- accounts are not affected: they only sign in, which inserts nothing.
--
-- The code itself is not stored in this file. After running it, add yours in
-- the SQL Editor:
--   insert into private.invite_codes (code) values (lower('YOUR-CODE'));
-- To change it later, delete the old row and insert a new one. Codes are
-- compared ignoring case and surrounding spaces.

create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

create table if not exists private.invite_codes (
  code text primary key check (code = lower(btrim(code)) and length(code) >= 4)
);
revoke all on private.invite_codes from public, anon, authenticated;

create or replace function private.check_invite_code() returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  -- People invited from the dashboard do not need a code.
  if new.invited_at is not null then
    return new;
  end if;
  if exists (
    select 1 from private.invite_codes c
    where c.code = lower(btrim(coalesce(new.raw_user_meta_data ->> 'invite_code', '')))
  ) then
    return new;
  end if;
  raise exception 'invite code required';
end;
$$;
revoke all on function private.check_invite_code() from public, anon, authenticated;

drop trigger if exists check_invite_code on auth.users;
create trigger check_invite_code
  before insert on auth.users
  for each row execute function private.check_invite_code();
