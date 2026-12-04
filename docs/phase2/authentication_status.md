# WanoMaps — authentication status (Phase 02, Task B)

Checked 4 December 2026 on version 0.16.1 plus the Task B sign-out fix.
Production data was not touched:
- no account was created, signed in or deleted;
- the database was only read: one function definition and the policy names.

Labels:
- **Verified (code):** read in the source.
- **Verified (server):** read from the live Supabase project; read-only.
- **Verified (emulator):** tried on the Android emulator.
- **Pending:** needs the owner or a real phone.

## Summary

| Item | Status |
|---|---|
| Email sign-up, sign-in, password reset | Verified (code); the live flow is **Pending** (phone test below) |
| Email confirmation required | Verified (server): `mailer_autoconfirm = false` |
| Deep link `com.wanospace.wanomaps://login-callback` | Verified (code + emulator): the link opens the app and does not crash it. Whether Supabase allows this redirect URL is **Pending** (dashboard; cannot be read with the public key). |
| Session kept after restart | Verified (code): the session and the PKCE verifier are stored in Android secure storage. After a phone reboot: **Pending**. |
| Logout | Verified (code). **Fixed in Task B:** offline, the app showed "No internet connection" although the user was already signed out on the phone. |
| Account deletion | Verified (server + code); the live run is **Pending** |
| Google sign-in | **Not working by design.** Switched off in the app (`kGoogleSignInEnabled = false`). The Google provider *is* already on in Supabase (`external.google = true`); the missing piece is the Android OAuth client with the release SHA-1. |
| Error messages | Verified (code); all have Indonesian text in `i18n_id.dart`. One gap: see "Known gaps". |

## How it works (from the code)

### Setup
- `initAccounts()` in `lib/account/account.dart` starts Supabase with **PKCE**.
- The URL, publishable key and Google web client ID come from `--dart-define-from-file=config/supabase.json`. That file is ignored by Git and holds no service key.
- Without these values, the app runs with accounts switched off and every feature open (`kMemberLimits = false`).

### Storage
- The session is stored under `wanomaps.session` and the PKCE verifier under `wanomaps.pkce.*`, both with `flutter_secure_storage` (Android Keystore).
- The session is not in plain SharedPreferences.

### Sign-up
`signUp(email, password, name)`:
- sends `emailRedirectTo: kAuthRedirect`;
- returns `false` when a confirmation email was sent, which is always the case on this project.

Password rule in the app: 8+ characters with letters and digits (tested in `member_limits_test.dart`).

### Confirmation and reset links
- The email link goes to Supabase, which redirects to `com.wanospace.wanomaps://login-callback?code=…`.
- The manifest intent filter opens the app, and `supabase_flutter` exchanges the code for a session using the stored PKCE verifier.
- A reset link raises `passwordRecovery`, and the account screen asks for a new password (`setNewPassword`).

### Logout
- `signOut()` removes the session on the phone first, then tells the server.
- Since Task B, a failure of only the server call (offline) is ignored, because the phone is already signed out. Any other failure is still shown.

### Account deletion
`deleteAccount()` calls the RPC `delete_my_account`, then signs out locally and clears secure storage. Files on the phone stay.

Server side (read 4 December 2026):
- `SECURITY DEFINER` with `search_path = ''`;
- refuses when `auth.uid()` is null;
- deletes only `auth.users where id = auth.uid()`;
- `profiles` is removed by `ON DELETE CASCADE`.

### Profiles
- RLS policies: "members read own profile" (select) and "members update own profile" (update).
- The trigger `on_auth_user_created` creates the profile.

### Errors
- `_guard` turns Supabase errors into plain messages: wrong password, email not confirmed, account exists, weak password, rate limit, invalid email, no internet.
- These messages have Indonesian translations.

## Known gaps

1. **A failed or expired link is silent.** Tested on the emulator with a fake code: the app opened and showed nothing. The same will happen with:
   - a confirmation link older than its expiry;
   - a link opened on a different phone than the one used to sign up (PKCE needs the verifier stored on the signing-up phone).

   The user is not told why they are still signed out. A small fix is possible: show a message when the code exchange fails. Not done; it needs your approval.
2. **Google sign-in:** see "Dashboard and console steps" below.

## Dashboard and console steps (owner)

| # | Where | What | Needed for |
|---|---|---|---|
| 1 | Supabase → Authentication → URL Configuration → Redirect URLs | Add `com.wanospace.wanomaps://login-callback` | Email confirmation and password reset links opening the app |
| 2 | Supabase → Authentication → URL Configuration → Site URL | Any page you own (for example the WanoMaps website). It is used only when no redirect is given. | Fallback |
| 3 | Supabase → Authentication → Attack Protection | Turn on **leaked password protection** | Security (advisor warning) |
| 4 | Supabase → Authentication → Emails | Optional: your own SMTP. The built-in sender is limited to a few emails per hour. | Reliable confirmation emails for more than a few testers |
| 5 | Google Cloud → Credentials | After the release keystore exists (Task A): create an **Android** OAuth client for package `com.wanospace.wanomaps_viewer` with the release SHA-1 | Google sign-in |
| 6 | App | Set `kGoogleSignInEnabled = true`, build, then run the Google test below | Google sign-in |

## Phone test (real Android device)

Use a test email address you own. Record the result of each step (OK or the message seen) and a screenshot where useful.
These tests create and then delete one real account; that is expected.

**Before:** steps 1 and 3 of the dashboard table are done. Install the APK on the phone. Use a mobile network or Wi-Fi.

| # | Step | Expected |
|---|---|---|
| 1 | Settings → Account → create an account with the test email, a name and a password `abc12345` | "Check your email" message; no sign-in yet |
| 2 | Try to sign in before confirming | "Please confirm your email first…" |
| 3 | Open the confirmation email **on the same phone** and tap the link | WanoMaps opens; the account screen shows the name and email |
| 4 | Close WanoMaps from the recent apps list, open it again | Still signed in |
| 5 | Restart the phone, open WanoMaps | Still signed in |
| 6 | Sign out | Signed out; the map still works |
| 7 | Sign in with a wrong password | "Wrong email or password." |
| 8 | Sign in with the right password | Signed in |
| 9 | Flight mode on, sign out | Signed out, **no** error message (Task B fix) |
| 10 | Flight mode off. "Forgot password", enter the test email, open the email on the phone and tap the link | WanoMaps opens and asks for a new password |
| 11 | Set a new password, sign out, sign in with the new one | Signed in |
| 12 | Change the display name | The new name shows after restarting the app |
| 13 | Delete the account (confirm the dialog) | Signed out; your markers, tracks and files are still on the phone |
| 14 | Try to sign in with the deleted account | "Wrong email or password." |
| 15 | Open an old confirmation link from step 3 again | The app opens and nothing happens (known gap 1) |

**Google test** (only after dashboard steps 5–6):
1. Continue with Google and pick an account. Expected: signed in, with the Google name shown.
2. Sign out, then Continue with Google again. Expected: you can pick a different account.
3. Delete the account. Expected: signed out.

## Changed in Task B

- `lib/account/account.dart`: `signOut()` no longer reports a network error after the session was already removed on the phone.
- `lib/account/account_screen.dart`: the privacy text mentions Google only when Google sign-in is switched on. Indonesian text added; the old string was removed.
- No database or schema change.
