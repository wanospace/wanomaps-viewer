# WanoMaps — release signing guide

**For the owner.** Every step with passwords is done by you alone. Never paste a password or the keystore into a chat, an issue, an email or a cloud drive that others can open.

## Status (4 December 2026)

The owner created the release keystore and `android/key.properties` on the build PC. Version 0.16.3 is the first release-signed APK.

Release certificate fingerprints. These are public values: they go into Google Cloud and Play Console, never the keystore or its password.
- SHA-1: `BA:C2:86:FE:AF:E1:A7:1F:C9:40:2B:1D:52:68:33:D4:42:D8:B4:0E`
- SHA-256: `1A:7E:8F:9F:E0:E0:8E:7A:03:83:76:3F:ED:79:33:45:46:F2:24:6D:37:DC:DF:5F:53:26:6E:7E:17:05:4E:9E`

Checked on the emulator:
- Installing 0.16.3 over the debug-signed 0.16.2 is refused (`INSTALL_FAILED_UPDATE_INCOMPATIBLE: signatures do not match`), as expected.
- After uninstalling, 0.16.3 installs and starts.
- Installing the same release-signed APK again as an update succeeds.

## Why this matters

Android identifies an app by its package name **and** its signing key.
- Until 0.16.1, release APKs were signed with the debug key of the build PC. That key is not secret and is different on every PC.
- Play Store needs a real release key.
- An app signed with one key can only be updated by an APK signed with **the same key**.

**If you lose the keystore or its password, you can never update the installed app again.** Keep two backups.

## What the build does now (since Phase 02, Task A)

`android/app/build.gradle.kts` reads `android/key.properties`:

| Situation | Release APK is signed with |
|---|---|
| `key.properties` present, with all four values | Your release key |
| `key.properties` missing or incomplete (CI, other PCs) | The debug key, and Gradle prints `WARNING: android/key.properties missing or incomplete - release APK is signed with the DEBUG key.` Such APKs are for testing only. |
| `key.properties` points to a keystore that does not exist, or a wrong password | The build **fails**. It never falls back silently. |

Debug builds (`flutter run`, `flutter build apk --debug`, CI) are not affected.

All three situations were checked on 4 December 2026:
- Without the file, the APK certificate was `CN=Android Debug`.
- With a throwaway test keystore, the certificate was that keystore's (`CN=Throwaway Test`).
- With a path to a keystore that does not exist, the build stopped with `Keystore file ... not found for signing config 'release'`.
- The throwaway keystore and the test `key.properties` were deleted after the check.

`android/key.properties` and `*.jks` are ignored by Git (checked with `git check-ignore`).

## Step 1: create the keystore (once)

Use the JDK that Flutter uses (`flutter doctor -v` shows it; Android Studio has one in `jbr\bin`). In PowerShell, from a folder **outside** the repository, for example `D:\Keys\WanoMaps\`:

```powershell
keytool -genkeypair -v -keystore wanomaps-release.jks -storetype PKCS12 -alias wanomaps -keyalg RSA -keysize 4096 -validity 10000
```

- keytool asks for a password and for your name and organisation. Type the password yourself. Use a long one and store it in your password manager.
- With PKCS12, the key password is the same as the store password.
- `-validity 10000` is about 27 years. Play Store requires validity past the year 2033.

## Step 2: back up

Copy `wanomaps-release.jks` to two places you control, for example an encrypted USB drive and a private, encrypted cloud folder. Store the password separately from the file, in a password manager.

## Step 3: connect it to the build

Create `android\key.properties` in the repository (Git ignores it) with four lines:

```properties
storeFile=D:/Keys/WanoMaps/wanomaps-release.jks
storePassword=YOUR_PASSWORD
keyAlias=wanomaps
keyPassword=YOUR_PASSWORD
```

- Use forward slashes in the path.
- A relative path is read from the `android/` folder.

Check that Git does not see it. The command must print the ignore rule:

```powershell
git check-ignore -v android/key.properties
```

## Step 4: build and check

```powershell
flutter build apk --release --split-per-abi --target-platform android-arm64,android-x64 --dart-define-from-file=config/supabase.json
```

Then check the signer. It must show your name, not `Android Debug`:

```powershell
& "$env:LOCALAPPDATA\Android\Sdk\build-tools\36.0.0\apksigner.bat" verify --print-certs build\app\outputs\flutter-apk\app-arm64-v8a-release.apk
```

Your SDK path may differ; on this PC it is `C:\src\android-sdk`.

## Step 5: SHA-1 for Google sign-in (later)

Google sign-in needs the release key's SHA-1 in an **Android** OAuth client in Google Cloud. To print it:

```powershell
keytool -list -v -keystore D:\Keys\WanoMaps\wanomaps-release.jks -alias wanomaps
```

The fingerprints are public values, safe to paste into Google Cloud. If you later publish through Play Store with Play App Signing, add Google's app-signing SHA-1 as well (Play Console → App integrity).

## One-time reinstall for testers

APKs up to 0.16.1 are debug-signed. The first release-signed APK will not install over them: Android shows "App not installed" or a "conflicts with an existing package" message. Each tester must:
1. In WanoMaps, export markers and tracks (GPX/KML). Photos are already in the phone gallery.
2. Uninstall WanoMaps. This deletes the app's own data on the phone.
3. Install the new APK and import the exported files again.

After this, all later updates install normally, as long as the same keystore is used.

## Never

- Never commit `key.properties`, `*.jks` or `*.keystore`.
- Never put the keystore or its password in CI secrets without a decision to sign in CI. Today CI builds only debug APKs.
- Never create a second release key for the same app. Updates would break for everyone who installed the first one.
