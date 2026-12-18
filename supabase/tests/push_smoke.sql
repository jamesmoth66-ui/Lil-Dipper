-- Smoke test for 20261215000000_push.sql. Run it in the SQL Editor after the
-- migration. It changes nothing: it always ends by raising an error, which
-- rolls everything back. The message says whether it passed.
--   Pass: "push smoke test PASSED (rolled back, nothing changed)"
--   Fail: an assertion message describing what went wrong.
do $$
declare
  uid uuid := (select id from auth.users order by created_at limit 1);
  now_hm text := to_char(now() at time zone 'Europe/London', 'HH24:MI');
  n int;
begin
  assert uid is not null, 'needs at least one user (invite yourself first)';

  insert into public.push_subscriptions (user_id, endpoint, times, tz)
  values (uid, 'https://web.push.apple.com/smoke-test', array[now_hm], 'Europe/London');

  select count(*) into n from public.claim_due_push_subscriptions(10) c
  where c.endpoint = 'https://web.push.apple.com/smoke-test';
  assert n = 1, format('first claim should return the row, got %s', n);

  select count(*) into n from public.claim_due_push_subscriptions(10) c
  where c.endpoint = 'https://web.push.apple.com/smoke-test';
  assert n = 0, format('second claim in the same window should return nothing, got %s', n);

  -- A time an hour away is not due.
  update public.push_subscriptions
  set times = array[to_char((now() + interval '1 hour') at time zone 'Europe/London', 'HH24:MI')]
  where endpoint = 'https://web.push.apple.com/smoke-test';
  select count(*) into n from public.claim_due_push_subscriptions(10) c
  where c.endpoint = 'https://web.push.apple.com/smoke-test';
  assert n = 0, format('a time an hour away should not be due, got %s', n);

  -- Bad input is rejected.
  begin
    insert into public.push_subscriptions (user_id, endpoint, times, tz)
    values (uid, 'https://web.push.apple.com/smoke-bad', array['08:05', ''], 'Europe/London');
    raise exception 'an empty time was accepted';
  exception when sqlstate '22023' then null;
  end;
  begin
    insert into public.push_subscriptions (user_id, endpoint, times, tz)
    values (uid, 'https://web.push.apple.com/smoke-bad', array['08:05,09:00'], 'Europe/London');
    raise exception 'a joined time was accepted';
  exception when sqlstate '22023' then null;
  end;
  begin
    insert into public.push_subscriptions (user_id, endpoint, times, tz)
    values (uid, 'https://example.com/not-a-push-service', array['08:05'], 'Europe/London');
    raise exception 'a non-push endpoint was accepted';
  exception when check_violation then null;
  end;
  begin
    insert into public.push_subscriptions (user_id, endpoint, times, tz)
    values (uid, 'https://web.push.apple.com/smoke-bad', array['08:05'], 'Mars/Olympus');
    raise exception 'an unknown time zone was accepted';
  exception when sqlstate '22023' then null;
  end;

  raise exception 'push smoke test PASSED (rolled back, nothing changed)';
end $$;
