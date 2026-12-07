# Staff Provisioning, Password Visibility & Login Performance

Date: 2026-12-07
Project: `zegvgjphmbualvseubwa` (`C:\carbon_credit`)

## 1. Super Admin staff creation (single online path)

Flow (online):

1. `SessionNotifier.createStaffAccount` (Super Admin only) validates role,
   password length and society, then calls
   `SupabaseSyncService.createStaffAccountRemote`.
2. That RPC calls `public.create_staff_account_with_password`, a
   `SECURITY DEFINER` function that creates:
   - the `auth.users` row with a bcrypt password,
   - the `auth.identities` email identity,
   - the `public.users` profile with `role` and `society_id`.
3. Only then is the local Drift profile written (`synced = false`) so the new
   staff member can also sign in offline.
4. If the local write fails, the app calls `public.admin_delete_user` to remove
   the Auth user + profile, so no orphaned Auth account is left behind.
   The staff dialog also requires password confirmation and blocks double taps.

The dialog is a `ConsumerStatefulWidget` that owns its `TextEditingController`s
and disposes them in `State.dispose()`. Disposing them in a `finally` right
after `showDialog` returned caused "A TextEditingController was used after being
disposed" during the closing animation; the settings change-password dialog was
moved to the same pattern.

The Flutter client never receives the Supabase secret/service-role key.

SQL applied: `supabase/ops/2026-12-07_staff_rollback_and_login_perf.sql`
(also merged into `supabase/schema.sql`).

Verified against the live project with a real Super Admin JWT:

- created a `society_admin` for `Model Green Society` (200),
- the new account signed in through Supabase Auth with that password (200,
  Auth user id matched the created profile id),
- its profile returned the right `role` and `society_id`,
- it could see only its own society: 13 user rows / 36 tree rows, 0 outside,
- duplicate email/username creation (case-insensitive) returned `400` with
  "A user with this email or username already exists" and did not disturb the
  original account,
- wrong password returned `400`,
- `admin_delete_user` removed the account and sign-in then returned `400`.

## 2. Password field reuse

`lib/features/widgets/password_field.dart` is the single password input:

- login (Cloud Email / Offline sign-in + sign-up),
- Super Admin "Provision Society Staff Account" — password + confirm password,
- Settings → Change Password — current, new, confirm.

All use the same `visibility_off` / `visibility` suffix icon and start hidden.

## 3. Login performance

Blocking login work is now only:

1. Supabase Auth password grant,
2. the signed-in user's profile (explicit narrow column list),
3. that user's society row.

Everything else (catalogues, trees, measurements, notifications, other
societies) is pulled after the session is published by
`SessionNotifier._warmCloudCaches`.

Measured on the same machine against the live project (warm runs):

| Stage | Before | After |
|---|---|---|
| Auth password grant | ~230 ms | ~230 ms |
| Profile | `select *`, whole visible user set | narrow `select`, 1 row: ~185-250 ms |
| Society | `select *` + extra catalogue pulls | narrow `select`, 1 row: ~150-190 ms |
| Extra blocking pulls | users\*, societies\*, projects\*, listings\*, notifications\*, trees\*, houses\*, requests\* = ~1.23 s sequential | none (background) |
| Total network on login | ~1.46 s | ~0.56 s (measured 0.44-0.58 s) |

New staff account measured end-to-end (Auth + profile + society):
444 ms, 530 ms, 577 ms over three runs.

Live app stopwatch logs (warm run, staff account):
`[login] supabase.auth @ 178ms`, `[login] profile fetched @ 558ms`,
`[login] session ready (blocking) @ 564ms`; background sync completed at
1796 ms without blocking the dashboard.

`measurements.params_json` is `jsonb` in Postgres, so PostgREST returns a map,
not a string. The pull now JSON-encodes it before writing to Drift; this fixed
`[login] background sync failed: type ... is not a subtype of type 'String?'`.

Changes:

- `SupabaseSyncService` pulls use one request per table with explicit columns
  and a single batched Drift transaction (`insertAll(..., insertOrReplace)`).
- Background warm-up uses `Future.wait`; heavy work no longer blocks the UI.
- Session persistence: the Auth session is restored by Supabase and the active
  local user id is kept in `SharedPreferences`; restoration reads the local
  profile before touching the network.
- Login button shows a spinner and rejects a second tap while loading.
- Indexes added: `lower(email)`, `lower(username)`, `(status, role)` on users,
  `upper(invite_code)` on societies.
- `users_select` / `societies_select` policies now evaluate
  `auth.uid()`, `current_user_role()` and `current_user_society_id()` once per
  query via `(select ...)` instead of once per row.

## 4. Self sign-up repair (2026-12-08)

Reported as "cloud provision error" on sign-up plus "account cannot log in".

Root causes:

1. Supabase Auth **Confirm email** was ON. `/auth/v1/signup` therefore returned
   no session, the app showed "Account created! Verify email.", and password
   login failed until the email link was clicked.
2. There was no `auth.users` trigger creating the matching `public.users`
   profile, so self sign-ups could exist in Auth with no role/society profile.

Fixes:

- Project setting: **Authentication → Sign In / Providers → Confirm email = OFF**
  (new users can sign up; `Allow new users to sign up` stays ON).
- `supabase/ops/2026-12-08_signup_profile_trigger.sql` (also in
  `supabase/schema.sql`): `handle_new_auth_user` trigger inserts the
  `public.users` profile with the metadata name/role (restricted to `resident`
  and `carbon_credit_buyer`), a unique username, and `email_verified`;
  `handle_auth_user_confirmed` keeps `email_verified` in sync; a one-time
  backfill repairs older orphaned Auth users.
- Login screen sign-up now rejects a username without `@` with
  "Enter a valid email address"; the provider also guards sign-up so a typed
  username is never mapped to a demo account's email.

Verified live:

- self sign-up returned `200` with a session and a `public.users` row,
- that account logged in immediately (`200`) and loaded its profile,
- the same flow through the app reached "Join or Create Society" with a live
  session,
- temporary test accounts were removed with `admin_delete_user`.

## 5. Staff provisioning: seed society id vs cloud UUID (2026-12-08)

Reported error:

```text
Cloud provision error: invalid input syntax for type uuid: "seed-soc-islamabad"
```

Cause: the offline demo seeds store societies with string ids such as
`seed-soc-islamabad`, while `create_staff_account_with_password(p_society_id uuid)`
requires the Supabase UUID. The dropdown could show both the seed row and the
pulled cloud row with the same name, and the seed row was selectable.

Fix:

- When a cloud session is active, the staff dialog only offers societies whose
  id is a UUID (`isUuidValue`), so seed rows are no longer selectable.
- If only seed rows are present, `SessionNotifier` resolves the cloud id by
  invite code first, then name + city, pulls societies, and uses that UUID for
  both the RPC and the local profile mirror.
- `SupabaseSyncService.createStaffAccountRemote` rejects a non-UUID with
  "Invalid society id for cloud provisioning. Run Sync Now and retry."
- If no matching cloud society exists, the dialog shows
  "This society is not available in the cloud yet. Run Sync Now and try again."
- Staff creation now requires a real cloud session when Supabase is configured.
  A locally restored profile with no Auth session used to create a local-only
  account that could never sign in; it now waits briefly for session restore,
  then shows "Cloud sign-in is required to create staff accounts. Sign out and
  sign in again, then retry."

Verified through the app (Super Admin → Users & Roles → Add Staff, Margalla Eco
Heights): created an Environmental Officer with `society_id
11111111-0000-4000-8000-000000000002`, that account signed in with `200`, and
both cloud and local test rows were deleted afterwards.

## Verification commands

```powershell
flutter analyze --no-pub   # No issues found
flutter test --no-pub      # 40/40 passed
flutter build web --no-pub
```

Cloud probes used the publishable key only; see the session transcript or the
temporary scripts under the OpenCode temp directory.
