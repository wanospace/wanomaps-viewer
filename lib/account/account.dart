/// Optional WanoMaps membership (Supabase Auth).
///
/// Without an account the app works as before, with two limits (see [kGuestFileLimit] and
/// [isMemberFeature]). Signing up is free: email + password, or Google.
///
/// Privacy and security:
/// * Only the project URL and the *publishable* key ship in the app (build-time
///   `--dart-define-from-file=config/supabase.json`, git-ignored). The secret key never leaves Supabase.
/// * The session is kept in Android Keystore-backed storage (flutter_secure_storage), not in plain prefs.
/// * Sign-in uses PKCE; Google sign-in opens Google's own page in the browser, the app never sees the
///   Google password.
/// * The server keeps only the login (email, hashed password) and a profile row with a display name,
///   readable by its owner only (Row Level Security). Projects, photos, markers and tracks stay on the
///   phone. "Delete account" removes the login and the profile on the server.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _url = String.fromEnvironment('SUPABASE_URL');
const _key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

/// Google OAuth *Web* client ID (public, not a secret): the one entered in Supabase ▸ Authentication ▸
/// Providers ▸ Google. With it, Android signs in natively: Google's own account sheet names the app
/// ("WanoMaps") and no browser opens. Without it the browser flow below is used.
const _googleWebClientId = String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');
bool get _nativeGoogle => _googleWebClientId.isNotEmpty && !kIsWeb && Platform.isAndroid;
bool _googleReady = false;

/// Deep link the browser returns to after Google sign-in, email confirmation or password reset.
/// Must be listed in Supabase ▸ Authentication ▸ URL Configuration ▸ Redirect URLs.
const kAuthRedirect = 'com.wanospace.wanomaps://login-callback'; // URI schemes allow no underscore

/// Without an account: at most this many PDF maps/documents and .wmp projects together.
const kGuestFileLimit = 2;

/// Map datasets and basemaps that need an account (ids from the dataset catalogue / basemaps).
const kMemberDatasets = {'firms'};
const kMemberBasemaps = {'topo'};
bool isMemberFeature(String id) => kMemberLimits && (kMemberDatasets.contains(id) || kMemberBasemaps.contains(id));

/// Membership switch. Off since 2026-12-03 at the owner's request: no sign-in menu and every feature
/// open (no file limit, no member-only layers) while the whole app is being tested. The account code
/// stays; set to true to bring membership back.
const kAccountsEnabled = true;

/// Member-only limits (guest file limit, member-only layers). Off: signing in is optional and
/// every feature stays open for everyone; the account is for news and update emails.
const kMemberLimits = false;

/// Google sign-in. Off since 2026-12-04 (Phase 02): the Supabase redirect URL and the Android OAuth
/// client are not set up yet, so the flow cannot finish. Email sign-in stays. The Google code stays;
/// set to true to bring the button back.
const kGoogleSignInEnabled = false;

bool get accountsAvailable => kAccountsEnabled && _url.isNotEmpty && _key.isNotEmpty;

/// Call once before runApp. Without build config the app runs with accounts switched off.
Future<void> initAccounts() async {
  if (!accountsAvailable) return;
  try {
    await Supabase.initialize(
      url: _url,
      publishableKey: _key,
      authOptions: const FlutterAuthClientOptions(
        authFlowType: AuthFlowType.pkce,
        localStorage: _SecureSessionStorage(),
        pkceAsyncStorage: _SecurePkceStorage(),
      ),
      debug: false,
    );
  } on Object catch (e) {
    debugPrint('accounts unavailable: $e');
  }
}

SupabaseClient? get _client {
  try {
    return accountsAvailable ? Supabase.instance.client : null;
  } on Object {
    return null;
  }
}

const _secure = FlutterSecureStorage(aOptions: AndroidOptions());
const _sessionKey = 'wanomaps.session';

class _SecureSessionStorage extends LocalStorage {
  const _SecureSessionStorage();
  @override
  Future<void> initialize() async {}
  @override
  Future<bool> hasAccessToken() async => (await _secure.read(key: _sessionKey)) != null;
  @override
  Future<String?> accessToken() => _secure.read(key: _sessionKey);
  @override
  Future<void> removePersistedSession() => _secure.delete(key: _sessionKey);
  @override
  Future<void> persistSession(String persistSessionString) => _secure.write(key: _sessionKey, value: persistSessionString);
}

class _SecurePkceStorage extends GotrueAsyncStorage {
  const _SecurePkceStorage();
  @override
  Future<String?> getItem({required String key}) => _secure.read(key: 'wanomaps.pkce.$key');
  @override
  Future<void> removeItem({required String key}) => _secure.delete(key: 'wanomaps.pkce.$key');
  @override
  Future<void> setItem({required String key, required String value}) => _secure.write(key: 'wanomaps.pkce.$key', value: value);
}

class AccountState {
  const AccountState({this.available = false, this.user, this.recovering = false});
  final bool available; // accounts configured in this build
  final User? user;
  final bool recovering; // opened from a password-reset link: ask for a new password

  /// Without membership in this build everybody gets every feature.
  bool get isMember => !available || user != null;
  String get email => user?.email ?? '';
  String get displayName {
    final m = user?.userMetadata ?? const {};
    final n = '${m['full_name'] ?? m['name'] ?? ''}'.trim();
    return n.isNotEmpty ? n : email.split('@').first;
  }

  /// 'google' or 'email'
  String get provider => '${user?.appMetadata['provider'] ?? 'email'}';
}

class AccountException implements Exception {
  AccountException(this.message);
  final String message; // English; shown through tr()
  @override
  String toString() => message;
}

final accountProvider = NotifierProvider<AccountController, AccountState>(AccountController.new);

class AccountController extends Notifier<AccountState> {
  StreamSubscription<AuthState>? _sub;

  @override
  AccountState build() {
    final c = _client;
    if (c == null) return const AccountState();
    _sub = c.auth.onAuthStateChange.listen((e) {
      if (!ref.mounted) return;
      state = AccountState(available: true, user: e.session?.user, recovering: e.event == AuthChangeEvent.passwordRecovery);
    }, onError: (_) {});
    ref.onDispose(() => _sub?.cancel());
    return AccountState(available: true, user: c.auth.currentUser);
  }

  SupabaseClient get _c => _client ?? (throw AccountException('Accounts are not available in this build.'));

  /// Returns true when signed in straight away, false when a confirmation email was sent.
  Future<bool> signUp(String email, String password, String name) => _guard(() async {
        final r = await _c.auth.signUp(
          email: email.trim(),
          password: password,
          emailRedirectTo: kAuthRedirect,
          data: {if (name.trim().isNotEmpty) 'full_name': name.trim()},
        );
        return r.session != null;
      });

  Future<void> signIn(String email, String password) =>
      _guard(() => _c.auth.signInWithPassword(email: email.trim(), password: password));

  Future<void> signInWithGoogle() => _guard(() async {
        if (!kGoogleSignInEnabled) throw AccountException('Google sign-in is not available yet.');
        // ask the server first, so a provider that is not switched on yet gives a clear message
        // instead of an error page in the browser
        if (await _googleEnabled() == false) throw AccountException('Google sign-in is not switched on yet.');
        if (_nativeGoogle) return _nativeGoogleSignIn();
        final ok = await _c.auth.signInWithOAuth(OAuthProvider.google,
            redirectTo: kAuthRedirect, authScreenLaunchMode: LaunchMode.externalApplication);
        if (!ok) throw AccountException('The sign-in page could not be opened.');
      });

  /// Android account sheet → Google ID token → Supabase session. The token's audience is the Web
  /// client ID, which Supabase accepts because it is the provider's client ID.
  Future<void> _nativeGoogleSignIn() async {
    final g = GoogleSignIn.instance;
    if (!_googleReady) {
      await g.initialize(serverClientId: _googleWebClientId);
      _googleReady = true;
    }
    final GoogleSignInAccount account;
    try {
      account = await g.authenticate();
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) return; // closed the sheet
      throw AccountException('Google sign-in failed: ${e.description ?? e.code.name}');
    }
    final idToken = account.authentication.idToken;
    if (idToken == null) throw AccountException('Google did not return a sign-in token.');
    await _c.auth.signInWithIdToken(provider: OAuthProvider.google, idToken: idToken);
  }

  Future<void> sendPasswordReset(String email) =>
      _guard(() => _c.auth.resetPasswordForEmail(email.trim(), redirectTo: kAuthRedirect));

  Future<void> setNewPassword(String password) => _guard(() async {
        await _c.auth.updateUser(UserAttributes(password: password));
        state = AccountState(available: true, user: _c.auth.currentUser);
      });

  Future<void> updateName(String name) => _guard(() async {
        await _c.auth.updateUser(UserAttributes(data: {'full_name': name.trim()}));
        await _c.from('profiles').update({'display_name': name.trim()}).eq('id', _c.auth.currentUser!.id);
      });

  Future<void> signOut() => _guard(() async {
        try {
          await _c.auth.signOut();
        } on Object {
          // the session is removed on the phone before the server is told; offline, only that call fails
          if (_c.auth.currentSession != null) rethrow;
        }
        // forget the Google account choice too, so the next sign-in can pick another account
        if (_googleReady) await GoogleSignIn.instance.signOut();
      });

  /// Deletes the login and profile on the server, then signs out here. Files on the phone stay.
  Future<void> deleteAccount() => _guard(() async {
        await _c.rpc<void>('delete_my_account');
        try {
          await _c.auth.signOut(scope: SignOutScope.local);
        } on Object {
          // the user is gone on the server; the local session is cleared below anyway
        }
        await _secure.delete(key: _sessionKey);
        state = const AccountState(available: true);
      });

  Future<T> _guard<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on AuthException catch (e) {
      throw AccountException(_authMessage(e));
    } on PostgrestException catch (e) {
      throw AccountException('Server error: ${e.message}');
    } on AccountException {
      rethrow;
    } on Object catch (e) {
      final s = '$e';
      if (s.contains('SocketException') || s.contains('Failed host lookup')) throw AccountException('No internet connection.');
      throw AccountException(s);
    }
  }
}

/// null when the server could not be asked (then the browser shows whatever happens).
Future<bool?> _googleEnabled() async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final req = await client.getUrl(Uri.parse('$_url/auth/v1/settings'));
    req.headers.set('apikey', _key);
    final res = await req.close().timeout(const Duration(seconds: 8));
    final body = jsonDecode(await res.transform(utf8.decoder).join());
    final ext = body is Map ? body['external'] : null;
    return ext is Map ? ext['google'] == true : null;
  } on Object {
    return null;
  } finally {
    client.close();
  }
}

String _authMessage(AuthException e) {
  final code = e.code ?? '';
  return switch (code) {
    'invalid_credentials' => 'Wrong email or password.',
    'email_not_confirmed' => 'Please confirm your email first: open the link we sent you.',
    'user_already_exists' || 'email_exists' => 'An account with this email already exists. Sign in instead.',
    'weak_password' => 'Password too weak: use at least 8 characters with letters and numbers.',
    'over_email_send_rate_limit' || 'over_request_rate_limit' => 'Too many attempts. Wait a few minutes and try again.',
    'email_address_invalid' => 'This email address is not valid.',
    'provider_disabled' || 'validation_failed' when e.message.toLowerCase().contains('provider') =>
      'Google sign-in is not switched on yet.',
    _ => e.message.isEmpty ? 'Sign-in failed.' : e.message,
  };
}

/// Guest limit check: true when another PDF or project may be added.
bool canAddLimitedFile(AccountState a, int pdfAndProjects) => !kMemberLimits || a.isMember || pdfAndProjects < kGuestFileLimit;

/// Which limited files a guest may open: the first [kGuestFileLimit] by import time. Keys are any ids.
Set<String> openableForGuest(Map<String, DateTime?> importedAt) {
  final ids = importedAt.keys.toList()
    ..sort((a, b) => (importedAt[a] ?? DateTime(0)).compareTo(importedAt[b] ?? DateTime(0)));
  return ids.take(kGuestFileLimit).toSet();
}
