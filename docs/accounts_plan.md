# Accounts and membership (decided 2026-12-03, built in 0.9.0)

> **Switched off since 0.11.0 (2026-12-04)** at the owner's request while the whole app is tested:
> `kAccountsEnabled = false` in `lib/account/account.dart` hides the sign-in menu and opens every feature.
> Google sign-in waits until a Wanospace Gmail/Google account exists. Set the flag to true to bring membership back.

Owner decisions: login is **optional**. It is about being a **member or not**, not paid vs free:
signing up is free and easy (Google or email). Without an account at most **2 PDF + WMP files**;
everything else stays free.

## What needs an account

| | Guest (no account) | Member (signed in) |
|---|---|---|
| Basemaps (street, satellite, terrain shading), My location, direction arrow | ✓ | ✓ |
| KML / KMZ / GPX / GeoJSON, offline MBTiles basemaps | ✓ unlimited | ✓ |
| PDF maps & documents + WMP / DMP projects | **2 in total** | unlimited |
| Markers, photos with coordinates, tracking, measure, route | ✓ | ✓ |
| Fire detections (NASA FIRMS) | — | ✓ |
| Topographic map | — | ✓ |

Files above the limit are never deleted: after signing out they stay in the Library with a lock; the
two oldest (by import time) stay usable. Code: `lib/account/` (`account.dart`, `limits.dart`,
`account_screen.dart`).

## Security and privacy as built

- **Supabase Auth** (project `zbvnywrvxkrvkwdqfubt`): email + password (min. 8 characters with letters
  and digits, checked in the app) with email confirmation and password reset; Google via OAuth in the
  browser. PKCE flow; the app never sees a Google password.
- **Session** in Android Keystore-backed storage (`flutter_secure_storage`), also the PKCE verifier.
- **Keys**: only the URL and the *publishable* key are in the app, passed at build time
  (`--dart-define-from-file=config/supabase.json`, git-ignored; template `config/supabase.example.json`).
  Without that file the app builds with accounts switched off.
- **Database** (`supabase/migrations/20261203130000_member_profiles.sql`, applied):
  - `public.profiles` (id, display_name, created_at, updated_at): RLS on; members can read their own
    row and change only `display_name`; signed-out clients have no access at all.
  - Row created by a trigger on sign-up (`handle_new_member`, security definer, not callable via API).
  - `delete_my_account()`: deletes the caller's login (and profile, by cascade). Google Play requires
    in-app account deletion.
  - Supabase security advisor: only remaining notice is `delete_my_account` being callable by signed-in
    users, which is intended (it can only delete the caller).
- **Nothing else is uploaded**: projects, photos, markers and tracks stay on the phone.
- **Honest limit**: checks inside the app can be bypassed by a modified APK. FIRMS is still fetched
  straight from NASA; to really protect member data it has to come through a Supabase Edge Function
  that checks the token (later, together with DinamikaMaps base datasets).

## Steps only the owner can do (Supabase / Google dashboards)

1. Supabase ▸ Authentication ▸ URL Configuration ▸ **Redirect URLs**: add
   `com.wanospace.wanomaps://login-callback`. Without it, confirmation and reset links land on the
   default Site URL instead of the app (the email still gets confirmed).
2. **Google sign-in**: Google Cloud Console ▸ APIs & Services ▸ Credentials ▸ OAuth client ID, type
   *Web application*, authorised redirect URI `https://zbvnywrvxkrvkwdqfubt.supabase.co/auth/v1/callback`.
   Then Supabase ▸ Authentication ▸ Sign In / Providers ▸ Google: turn on, paste Client ID and Client
   Secret. (OAuth consent screen: app name WanoMaps, support email.)
3. **Email sending**: Supabase's built-in mail only delivers to members of the Supabase organisation
   and a few per hour. For real users set a custom SMTP (Authentication ▸ Emails ▸ SMTP Settings), e.g.
   Resend, Brevo or Zoho.
4. Recommended: Authentication ▸ Providers ▸ Email ▸ minimum password length 8; Attack Protection ▸
   leaked-password protection and CAPTCHA on sign-up.

## Licensing notes

- NASA FIRMS data is free to use with attribution.
- OpenTopoMap's free tiles are not meant for heavy use by a large app: before many members use the
  topographic map it needs its own source (self-hosted tiles from DEM/contours, or a licensed provider).

## Next

- Edge Function proxy for member data (FIRMS, later DMP base datasets).
- Account screen: change email / password while signed in.
