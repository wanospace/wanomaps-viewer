/// Account page (Settings ▸ Account) and the "members only" prompt.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/i18n.dart';
import 'account.dart';

/// What membership adds; shown on the sign-in page and in the members-only prompt.
const kMemberBenefits = kMemberLimits
    ? [
        (Icons.folder_copy_outlined, 'More than 2 PDF maps and WMP projects'),
        (Icons.local_fire_department_outlined, 'Fire detections (NASA FIRMS)'),
        (Icons.terrain_outlined, 'Topographic map'),
        (Icons.workspace_premium_outlined, 'New member features as they come'),
      ]
    : [
        (Icons.mark_email_unread_outlined, 'Emails about new versions and features (coming soon; you can opt out)'),
        (Icons.workspace_premium_outlined, 'New member features as they come'),
      ];

/// Asks a guest to sign up. Returns true when they are a member afterwards.
Future<bool> requireMember(BuildContext context, WidgetRef ref, String reason) async {
  if (!kMemberLimits || ref.read(accountProvider).isMember) return true;
  final go = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      icon: const Icon(Icons.workspace_premium_outlined),
      title: Text(tr('For members')),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr(reason)),
        const SizedBox(height: 12),
        Text(tr('Membership is free: sign up with Google or your email.'), style: Theme.of(c).textTheme.bodySmall),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Not now'))),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('Sign up or sign in'))),
      ],
    ),
  );
  if (go != true || !context.mounted) return false;
  await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AccountScreen()));
  return ref.read(accountProvider).isMember;
}

class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = ref.watch(accountProvider);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Account'))),
      body: !a.available
          ? Padding(padding: const EdgeInsets.all(24), child: Text(tr('Accounts are not available in this build.')))
          : a.recovering
              ? const _NewPassword()
              : a.isMember
                  ? const _Member()
                  : const _SignIn(),
    );
  }
}

void _snack(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 6)));

// ------------------------------------------------------------------ signed out

class _SignIn extends ConsumerStatefulWidget {
  const _SignIn();
  @override
  ConsumerState<_SignIn> createState() => _SignInState();
}

class _SignInState extends ConsumerState<_SignIn> {
  final _email = TextEditingController(), _password = TextEditingController(), _name = TextEditingController();
  final _form = GlobalKey<FormState>();
  bool _signUp = false, _busy = false, _show = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() f) async {
    setState(() => _busy = true);
    try {
      await f();
    } on AccountException catch (e) {
      if (mounted) _snack(context, tr(e.message));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final ctl = ref.read(accountProvider.notifier);
    await _run(() async {
      if (_signUp) {
        final signedIn = await ctl.signUp(_email.text, _password.text, _name.text);
        if (!signedIn && mounted) {
          await showDialog<void>(
            context: context,
            builder: (c) => AlertDialog(
              icon: const Icon(Icons.mark_email_unread_outlined),
              title: Text(tr('Check your email')),
              content: Text(trf('We sent a confirmation link to {email}. Open it on this phone to finish signing up.', {'email': _email.text.trim()})),
              actions: [FilledButton(onPressed: () => Navigator.pop(c), child: Text(tr('OK')))],
            ),
          );
        }
      } else {
        await ctl.signIn(_email.text, _password.text);
      }
    });
  }

  Future<void> _forgot() async {
    final email = _email.text.trim();
    if (!email.contains('@')) {
      _snack(context, tr('Type your email above first.'));
      return;
    }
    await _run(() async {
      await ref.read(accountProvider.notifier).sendPasswordReset(email);
      if (mounted) _snack(context, trf('If {email} has an account, a link to set a new password is on its way.', {'email': email}));
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return AbsorbPointer(
      absorbing: _busy,
      child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 32), children: [
        Text(tr(kMemberLimits ? 'Become a member — free' : 'Sign in — optional and free'), style: t.headlineSmall),
        const SizedBox(height: 8),
        Text(tr(kMemberLimits ? 'Everything else in WanoMaps works without an account. Members also get:' : 'Every feature of WanoMaps works without an account. With an account you get:'), style: t.bodyMedium),
        const SizedBox(height: 8),
        for (final (icon, text) in kMemberBenefits)
          ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Icon(icon, color: cs.primary), title: Text(tr(text))),
        const SizedBox(height: 12),
        if (kGoogleSignInEnabled) ...[
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
            onPressed: () => _run(ref.read(accountProvider.notifier).signInWithGoogle),
            icon: const Text('G', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20)),
            label: Text(tr('Continue with Google')),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Row(children: [
              const Expanded(child: Divider()),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: Text(tr('or with email'), style: t.bodySmall)),
              const Expanded(child: Divider()),
            ]),
          ),
        ],
        SegmentedButton<bool>(
          segments: [
            ButtonSegment(value: false, label: Text(tr('Sign in'))),
            ButtonSegment(value: true, label: Text(tr('Sign up'))),
          ],
          selected: {_signUp},
          onSelectionChanged: (v) => setState(() => _signUp = v.first),
        ),
        const SizedBox(height: 14),
        Form(
          key: _form,
          child: Column(children: [
            if (_signUp) ...[
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                maxLength: 80,
                decoration: InputDecoration(labelText: tr('Name (optional)'), border: const OutlineInputBorder(), counterText: ''),
              ),
              const SizedBox(height: 12),
            ],
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.email],
              decoration: InputDecoration(labelText: tr('Email'), border: const OutlineInputBorder()),
              validator: (v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch((v ?? '').trim()) ? null : tr('This email address is not valid.'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _password,
              obscureText: !_show,
              autofillHints: [_signUp ? AutofillHints.newPassword : AutofillHints.password],
              decoration: InputDecoration(
                labelText: tr('Password'),
                helperText: _signUp ? tr('At least 8 characters, with letters and numbers') : null,
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  tooltip: tr(_show ? 'Hide password' : 'Show password'),
                  icon: Icon(_show ? Icons.visibility_off : Icons.visibility),
                  onPressed: () => setState(() => _show = !_show),
                ),
              ),
              validator: (v) {
                final p = v ?? '';
                if (!_signUp) return p.isEmpty ? tr('Type your password.') : null;
                return passwordProblem(p) == null ? null : tr(passwordProblem(p)!);
              },
            ),
          ]),
        ),
        const SizedBox(height: 16),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          onPressed: _submit,
          child: _busy
              ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
              : Text(tr(_signUp ? 'Create account' : 'Sign in')),
        ),
        if (!_signUp) TextButton(onPressed: _forgot, child: Text(tr('Forgot password?'))),
        const SizedBox(height: 16),
        const _PrivacyNote(),
      ]),
    );
  }
}

/// Null when the password is acceptable for a new account.
String? passwordProblem(String p) {
  if (p.length < 8) return 'At least 8 characters, with letters and numbers';
  if (!RegExp(r'[A-Za-z]').hasMatch(p) || !RegExp(r'\d').hasMatch(p)) return 'At least 8 characters, with letters and numbers';
  return null;
}

class _PrivacyNote extends StatelessWidget {
  const _PrivacyNote();
  @override
  Widget build(BuildContext context) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.lock_outline, size: 18, color: Theme.of(context).colorScheme.onSurfaceVariant),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            tr('Your projects, photos, markers and tracks stay on this phone; they are never uploaded. '
                    'The server keeps only your email and name, readable by you alone. Passwords are stored hashed '
                    'by Supabase.') +
                (kGoogleSignInEnabled ? ' ${tr('With Google, WanoMaps never sees your Google password.')}' : ''),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ]);
}

// ------------------------------------------------------------------ signed in

class _Member extends ConsumerStatefulWidget {
  const _Member();
  @override
  ConsumerState<_Member> createState() => _MemberState();
}

class _MemberState extends ConsumerState<_Member> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() f, {String? done}) async {
    setState(() => _busy = true);
    try {
      await f();
      if (done != null && mounted) _snack(context, tr(done));
    } on AccountException catch (e) {
      if (mounted) _snack(context, tr(e.message));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _rename(AccountState a) async {
    final c = TextEditingController(text: a.displayName);
    final name = await showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(tr('Name')),
        content: TextField(controller: c, autofocus: true, maxLength: 80, textCapitalization: TextCapitalization.words),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(d, c.text), child: Text(tr('Save'))),
        ],
      ),
    );
    c.dispose();
    if (name == null || name.trim().isEmpty) return;
    await _run(() => ref.read(accountProvider.notifier).updateName(name), done: 'Saved');
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        icon: const Icon(Icons.warning_amber_rounded),
        title: Text(tr('Delete your account?')),
        content: Text(tr('Your login and profile are deleted from the server for good; this cannot be undone. '
            'Files on this phone stay, but member features are switched off.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr('Cancel'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(d).colorScheme.error, foregroundColor: Theme.of(d).colorScheme.onError),
            onPressed: () => Navigator.pop(d, true),
            child: Text(tr('Delete account')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _run(ref.read(accountProvider.notifier).deleteAccount, done: 'Account deleted');
  }

  @override
  Widget build(BuildContext context) {
    final a = ref.watch(accountProvider);
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return AbsorbPointer(
      absorbing: _busy,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        if (_busy) const LinearProgressIndicator(),
        ListTile(
          leading: CircleAvatar(child: Text(a.displayName.isEmpty ? '?' : a.displayName[0].toUpperCase())),
          title: Text(a.displayName, style: t.titleMedium),
          subtitle: Text(a.email),
          trailing: IconButton(tooltip: tr('Change name'), icon: const Icon(Icons.edit_outlined), onPressed: () => _rename(a)),
        ),
        Card(
          color: cs.secondaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(Icons.workspace_premium, color: cs.onSecondaryContainer),
                const SizedBox(width: 8),
                Text(tr('Member'), style: t.titleSmall?.copyWith(color: cs.onSecondaryContainer)),
              ]),
              const SizedBox(height: 6),
              for (final (_, text) in kMemberBenefits)
                Text('✓  ${tr(text)}', style: t.bodySmall?.copyWith(color: cs.onSecondaryContainer)),
            ]),
          ),
        ),
        const SizedBox(height: 8),
        ListTile(
          leading: const Icon(Icons.login),
          title: Text(tr('Signed in with')),
          subtitle: Text(a.provider == 'google' ? 'Google' : tr('Email and password')),
        ),
        ListTile(
          leading: const Icon(Icons.logout),
          title: Text(tr('Sign out')),
          onTap: () => _run(ref.read(accountProvider.notifier).signOut),
        ),
        ListTile(
          leading: Icon(Icons.delete_forever_outlined, color: cs.error),
          title: Text(tr('Delete account'), style: TextStyle(color: cs.error)),
          subtitle: Text(tr('Removes your login and profile from the server')),
          onTap: _delete,
        ),
        const SizedBox(height: 12),
        const _PrivacyNote(),
      ]),
    );
  }
}

// ------------------------------------------------------------------ password reset link

class _NewPassword extends ConsumerStatefulWidget {
  const _NewPassword();
  @override
  ConsumerState<_NewPassword> createState() => _NewPasswordState();
}

class _NewPasswordState extends ConsumerState<_NewPassword> {
  final _p = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _p.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.all(20), children: [
        Text(tr('Set a new password'), style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 16),
        TextField(
          controller: _p,
          obscureText: true,
          autofillHints: const [AutofillHints.newPassword],
          decoration: InputDecoration(
              labelText: tr('New password'), helperText: tr('At least 8 characters, with letters and numbers'), border: const OutlineInputBorder()),
        ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _busy
              ? null
              : () async {
                  final problem = passwordProblem(_p.text);
                  if (problem != null) return _snack(context, tr(problem));
                  setState(() => _busy = true);
                  try {
                    await ref.read(accountProvider.notifier).setNewPassword(_p.text);
                    if (context.mounted) _snack(context, tr('Password changed'));
                  } on AccountException catch (e) {
                    if (context.mounted) _snack(context, tr(e.message));
                  } finally {
                    if (mounted) setState(() => _busy = false);
                  }
                },
          child: Text(tr('Save password')),
        ),
      ]);
}
