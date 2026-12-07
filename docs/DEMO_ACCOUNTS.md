# Demo Accounts

> **DEMO / TESTING ONLY.** These accounts use deliberately simple passwords and
> `@carbonplatform.test` email addresses. Never enable them, or the testing seed,
> in a production deployment. The accounts are real Supabase Auth users in the
> demo project, but they are not production identities.

---

## 1. The five primary accounts

These are the accounts to use in the demo. They exist in **both**:

- **Supabase Auth / cloud mode** — real email + password authentication through
  `POST /auth/v1/token?grant_type=password`.
- **Offline demo mode** — local Drift/SQLite accounts with salted password hashes
  created by `DemoSeedService`.

| # | Username | Email | Password | Role | Scope |
|---|----------|-------|----------|------|-------|
| 1 | `superadmin` | `superadmin@carbonplatform.test` | `superadmin@123` | Super Admin | Whole platform |
| 2 | `admin` | `admin@carbonplatform.test` | `admin@123` | Society Admin | Model Green Society (Lahore) |
| 3 | `officer` | `officer@carbonplatform.test` | `officer@123` | Environmental Officer | Model Green Society (Lahore) |
| 4 | `resident` | `resident@carbonplatform.test` | `resident@123` | Resident | House 14-B, Model Green Society |
| 5 | `buyer` | `buyer@carbonplatform.test` | `buyer@123` | Carbon Credit Buyer | Marketplace / orders |

`DEMO — Horizon Textiles (simulated buyer)` is the cloud buyer organisation;
the offline seed uses `Green Horizon Sustainability Corp (DEMO)`. No real
payment is ever taken.

---

## 2. How to sign in

### Cloud mode (real Supabase Auth — recommended for the auth demo)

1. Start the app with a valid `.env` containing `SUPABASE_URL` and
   `SUPABASE_PUBLISHABLE_KEY`.
2. On the login screen keep the **Cloud Email** mode selected. The form opens
   in **Sign In** mode; do not switch it to sign-up.
3. Enter a **username** (for example `superadmin`) or the full email address.
4. Enter the matching password.

The app resolves the five usernames to their demo emails in
`SessionNotifier.resolveDemoEmail`, then calls Supabase Auth. The
`service_role` / secret key is **never** used or shipped in the Flutter app.

### Offline mode (local SQLite demo)

1. On the login screen tap **Seed Demo Dataset (105+ Trees)** once.
2. Switch the mode selector to **Offline**.
3. Sign in with the same username and password from the table above.

Offline mode also works with the full email address. It is fully local and does
not require network access.

### One-tap role demo

The login screen also has role buttons (Super Admin, Society Admin, Officer,
Resident, Buyer). Each button seeds the local dataset and signs in as that role.
This is the fastest path for a live presentation when network access is
unreliable.

---

## 3. Supporting cloud accounts

These accounts exist in Supabase Auth and in the cloud demo dataset. They are
useful for showing multi-society isolation and cross-society denial.

| Email | Password | Role | Society |
|-------|----------|------|---------|
| `admin.isb@carbonplatform.test` | `DemoAdmin@123` | Society Admin | Margalla Eco Heights (Islamabad) |
| `admin.khi@carbonplatform.test` | `DemoAdmin@123` | Society Admin | Clifton Canopy Enclave (Karachi) |
| `officer.isb@carbonplatform.test` | `DemoOfficer@123` | Environmental Officer | Margalla Eco Heights (Islamabad) |
| `officer.khi@carbonplatform.test` | `DemoOfficer@123` | Environmental Officer | Clifton Canopy Enclave (Karachi) |
| `resident01@carbonplatform.test` … `resident09@carbonplatform.test` | `DemoResident@123` | Resident | Model Green Society (Lahore) |
| `resident10@carbonplatform.test` … `resident19@carbonplatform.test` | `DemoResident@123` | Resident | Margalla Eco Heights (Islamabad) |
| `resident20@carbonplatform.test` … `resident29@carbonplatform.test` | `DemoResident@123` | Resident | Clifton Canopy Enclave (Karachi) |

The local offline seed uses `resident1` … `resident30` usernames with password
`Test@1234!`. The five primary accounts above always use their own passwords.

---

## 4. Society invite codes

| Society | City | Invite code |
|---------|------|-------------|
| Model Green Society | Lahore | `GREEN-LHR1` |
| Margalla Eco Heights | Islamabad | `ECOS-ISB2` |
| Clifton Canopy Enclave | Karachi | `CANP-KHI3` |

Residents join with an invite code and then submit a house application. House
applications start in `pending_verification` and must be approved by a Society
Admin.

---

## 5. Account creation rules

| Action | Who may do it |
|--------|---------------|
| Create a society | Super Admin only |
| Create a Society Admin | Super Admin only |
| Create an Environmental Officer | Super Admin only |
| Self-register as Resident or Buyer | Public sign-up |
| Verify a buyer account | Super Admin / Society Admin |
| Verify or reject a house | Society Admin (same society) |
| Verify a tree or measurement | Environmental Officer (same society) or Super Admin |
| Mark a project "officially verified" | Super Admin only, and only with a real registry record |

When the Super Admin creates a staff account while signed in through
**Cloud Email**, the app calls the Super Admin-only
`create_staff_account_with_password` RPC. That RPC creates a real Supabase Auth
user (bcrypt password) and the matching `public.users` profile with the same
UUID, so the new Society Admin or Environmental Officer can sign in
immediately. The service-role key is never used by the app.

Staff can sign in with either their **username** or their **email address**.
The initial password must be at least 8 characters. If the Super Admin is
working offline, the staff account is local-only; sign in as Super Admin in
Cloud Email mode first if the account must also work in the cloud.

These rules are enforced in both the local repository layer and the Supabase
RLS policies/triggers. See [Role Permissions](ROLE_PERMISSIONS.md).

---

## 6. Password handling

- **Cloud:** Supabase Auth stores passwords with its own secure hashing. The app
  never sees a password hash.
- **Offline:** `PasswordHasher` creates a salted SHA-256 hash. Plain-text
  passwords are never stored.
- The app only reads `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` from `.env`.
  The publishable key is intentionally public. The secret/service-role key is
  not present in the Flutter source, assets, or build.
- The local seed and reset actions are disabled in release builds by
  `AppConstants.enableTestingSeed` and `kReleaseMode`.

---

## 7. Login troubleshooting

| Symptom | Cause | Fix |
|---------|-------|-----|
| Login button does nothing, no error | Older build threw `Bad state: Too many elements` because an offline seed account and its cloud account shared a username | Fixed: the local lookup now returns all matches and sign-in picks the record whose password verifies. Rebuild/restart the app. |
| "Invalid login credentials" in **Cloud Email** mode | The account only exists in the local offline database | Sign in as Super Admin in Cloud Email mode and recreate the staff account. |
| A red banner says cloud sign-in could not start | `.env` is missing from the build, or the device is offline | Confirm `assets/.env` exists in the build, check the connection, restart the app. |
| Super Admin password rejected | Cloud password changed or account had an old hash | The demo cloud password is reset to `superadmin@123`. Use the full email `superadmin@carbonplatform.test` if the username does not resolve. |

The five demo accounts are cloud-confirmed and active. The Super Admin cloud
password was re-hashed server-side with bcrypt (`extensions.crypt`) so
`superadmin@123` is guaranteed to work.
