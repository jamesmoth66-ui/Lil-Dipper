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

## 3. Make sign-in invite-only

1. **Authentication → Sign In / Providers → Email:**
   - Turn on **Email** and "Confirm email".
   - Set the **OTP length to 6**.
2. **Authentication → Sign In / Providers:** turn **off** "Allow new users to sign up".
3. **Authentication → Users → Invite user:** add each friend's email.
4. **Authentication → Email Templates → Magic Link:** make sure the template shows the code (`{{ .Token }}`). The app asks for the 6-digit code, not a link.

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
