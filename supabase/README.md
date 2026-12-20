# Sync server setup (owner steps)

The app's sync code is finished and tested against an in-memory server that has the same rules (`app/lib/sync/transport.dart`, `MemoryServer`). **It has not yet run against a live Supabase project**, because creating that project is an owner action. These steps take about 15 minutes and stay on the free tier.

## 1. Create the project

1. Sign up at supabase.com with your own account. Claude never handles this password.
2. Create a new project:
   - **Region:** London (`eu-west-2`).
   - **Database password:** a strong one. Keep it in your password manager.
   - **Plan:** free. It pauses after 7 days with no activity; any sync wakes it up again.

When the project is created, under **Data access**:
- **Enable Data API:** on.
- **Grant API access to new tables automatically:** off. The schema grants exactly what it needs.
- **Enable RLS on new tables automatically:** on.

## 2. Apply the schema

In the dashboard, open **SQL Editor** and run [`migrations/20261211000000_sync.sql`](migrations/20261211000000_sync.sql). With the Supabase CLI you can run `supabase db push` instead.

Check that **Table Editor** shows `devices`, `wrapped_keys` and `records`, each with "RLS enabled".

## 3. Sign-in with a shared invite code

New accounts need an invite code you choose and share. The code is kept only in your database, never in this repository or the app.

1. **Authentication → Sign In / Providers → Email:**
   - Turn on **Email** and "Confirm email".
   - Set the **OTP length to 6**.
2. **SQL Editor:** run [`migrations/20261220000000_invite_code.sql`](migrations/20261220000000_invite_code.sql), then add your code:
   `insert into private.invite_codes (code) values (lower('YOUR-CODE'));`
   Only after that:
3. **Authentication → Sign In / Providers:** turn **on** "Allow new users to sign up". The trigger refuses any new account without the code.
4. **Authentication → Email Templates → Magic Link** and **Confirm signup:** make sure both show the code (`{{ .Token }}`). The app asks for the 6-digit code, not a link.
5. **Authentication → Emails → SMTP Settings:** set up a custom SMTP sender. Supabase's built-in sender only emails members of your Supabase team, so nobody else would get a code.

To change the code: `delete from private.invite_codes; insert into private.invite_codes (code) values (lower('NEW-CODE'));` Existing accounts keep working.

## 4. Build the app with the server address

**Project Settings → API** shows the *Project URL* and the *anon public* key. The anon key is meant to be public; row-level security protects the data.

```powershell
flutter build apk --release --dart-define=SUPABASE_URL=https://YOUR-PROJECT.supabase.co --dart-define=SUPABASE_ANON_KEY=YOUR-ANON-KEY
```

The same two `--dart-define` values work for `flutter build windows` and `flutter build ios`. Without them, the app builds with sync switched off and says so on the sync screen.

Don't commit the values to the repository. Keep them in a local, git-ignored script, or in CI secrets later.

## 5. First live test (checklist)

- [ ] Phone: Settings → Sync across devices → sign in with the code from the email → "This is my first device" → save and confirm the recovery code.
- [ ] Second device: sign in with the same email → "Add this device to my account". Both screens show the same 6-digit code; approve it on the phone.
- [ ] Log something on each device; it appears on the other within about 5 seconds of both being open.
- [ ] Airplane mode on one device: log things, reconnect, and both converge.
- [ ] Remove the second device from the phone: the second device shows the "removed" message on its next sync.
- [ ] A third device can join with the recovery code alone.
- [ ] In the dashboard **Table Editor → records**, the `ciphertext` column contains only base64. There are no categories, dates or notes anywhere.

## 6. Web app (iPhone home screen) and reminders

The web build is the iPhone route without an Apple Developer account. It uses the same Supabase project. Reminders reach the iPhone through Web Push, so they need two extra server pieces.

### 6.1 Push schema

Run [`migrations/20261215000000_push.sql`](migrations/20261215000000_push.sql) in the **SQL Editor**. It adds `push_subscriptions` (RLS on). For each browser, the server stores only:
- the push endpoint;
- the times of day to wake it (`HH:MM`);
- its time zone.

The server never learns dates, predictions or what a reminder says.

Then run [`tests/push_smoke.sql`](tests/push_smoke.sql). It always ends with an error, which rolls everything back. "push smoke test PASSED" means it works.

### 6.2 Push function

1. **Edge Functions → Deploy a new function → via Editor**:
   - name it `send-reminders`;
   - paste [`functions/send-reminders/index.ts`](functions/send-reminders/index.ts);
   - turn **off** "Enforce JWT verification".

   It is safe to call publicly: each due reminder is claimed atomically, so extra calls send nothing.
2. **Edge Functions → Secrets:** add `VAPID_PRIVATE_JWK`. Its value is in the git-ignored `supabase/.env.vapid`. Never commit or share it.
3. **Integrations → Cron:** turn on `pg_cron` and `pg_net`, then run in the SQL Editor (with your project URL):

```sql
select cron.schedule('send-reminders', '*/5 * * * *', $$
  select net.http_post(url := 'https://YOUR-PROJECT.supabase.co/functions/v1/send-reminders',
                       headers := '{"Content-Type": "application/json"}'::jsonb, body := '{}'::jsonb)
$$);
```

### 6.3 Build and host

1. Put these in `app/.env.supabase.json` (git-ignored): `SUPABASE_URL`, `SUPABASE_ANON_KEY` and `WEB_PUSH_PUBLIC_KEY`. The public key matches the private one in `.env.vapid`.
2. Run `app/tool/build_web.sh`. It builds `app/build/web` with:
   - CanvasKit served from our own domain (no Google CDN);
   - a strict Content-Security-Policy, written to `_headers` for Cloudflare Pages.
3. Upload `app/build/web` to Cloudflare Pages, e.g. on `app.lildipper.co.uk`.

### 6.4 On the iPhone

1. Open the site in Safari, then **Share → Add to Home Screen**, and open it from the Home Screen.
2. Sign in to sync there. A Home Screen app keeps its own storage, separate from Safari tabs.
3. Switch on reminders in Settings and allow notifications.

Safari may clear website storage after a long time unused. Sync and the recovery code are the backup.
