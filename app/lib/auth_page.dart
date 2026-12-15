import 'package:flutter/material.dart';

import 'auth.dart';
import 'db.dart';
import 'theme.dart';

/// Dark create-account / sign-in. Server URL is baked in.
class AuthPage extends StatefulWidget {
  final Store store;
  final VoidCallback onSignedIn;

  const AuthPage({super.key, required this.store, required this.onSignedIn});

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _create = true;
  bool _busy = false;
  bool _obscure = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _prefill();
  }

  Future<void> _prefill() async {
    await widget.store.set('url', defaultServerUrl);
    final email = await widget.store.get('email') ?? '';
    if (!mounted) return;
    setState(() => _email.text = email);
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final session = _create
          ? await registerAccount(email: _email.text, password: _password.text)
          : await loginAccount(email: _email.text, password: _password.text);
      await saveSession(widget.store, session);
      if (!mounted) return;
      widget.onSignedIn();
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PesaColors.voidBg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 40, 24, 28),
          children: [
            Text('elevate', style: elevateTitle(size: 22, color: PesaColors.lime)),
            const SizedBox(height: 28),
            Text(
              _create ? 'Create your\naccount' : 'Welcome\nback',
              style: elevateDisplay(size: 34),
            ),
            const SizedBox(height: 10),
            Text(
              _create
                  ? 'Back up and sync your data to the cloud. You need to be online.'
                  : 'Sign in to restore your backup and sync. You need to be online.',
              style: elevateBody(size: 14, color: PesaColors.textMuted, height: 1.4),
            ),
            const SizedBox(height: 28),
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: PesaColors.surface,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Row(children: [
                Expanded(child: _modeChip('Create account', true)),
                Expanded(child: _modeChip('Sign in', false)),
              ]),
            ),
            const SizedBox(height: 22),
            Text('Email', style: elevateLabel()),
            const SizedBox(height: 8),
            TextField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              style: elevateBody(weight: FontWeight.w600),
              decoration: const InputDecoration(hintText: 'you@example.com'),
            ),
            const SizedBox(height: 16),
            Text('Password', style: elevateLabel()),
            const SizedBox(height: 8),
            TextField(
              controller: _password,
              obscureText: _obscure,
              style: elevateBody(weight: FontWeight.w600),
              decoration: InputDecoration(
                hintText: _create ? 'At least 8 characters' : '••••••••',
                suffixIcon: IconButton(
                  onPressed: () => setState(() => _obscure = !_obscure),
                  icon: Icon(
                    _obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                    color: PesaColors.textMuted,
                  ),
                ),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: elevateBody(size: 13, color: PesaColors.coral)),
            ],
            const SizedBox(height: 28),
            SizedBox(
              width: double.infinity,
              height: 54,
              child: FilledButton(
                onPressed: _busy ? null : _submit,
                style: FilledButton.styleFrom(
                  backgroundColor: PesaColors.lime,
                  foregroundColor: PesaColors.voidBg,
                  disabledBackgroundColor: PesaColors.surface2,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
                child: _busy
                    ? SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.4,
                          color: PesaColors.onCta,
                        ),
                      )
                    : Text(
                        _create ? 'Create account' : 'Sign in',
                        style: elevateBody(
                          weight: FontWeight.w800,
                          color: PesaColors.onCta,
                        ),
                      ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Next you’ll set a local PIN — it works offline.',
              style: elevateBody(size: 12, color: PesaColors.textMuted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _modeChip(String label, bool createMode) {
    final selected = _create == createMode;
    return Material(
      color: selected ? PesaColors.lime : Colors.transparent,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => setState(() {
          _create = createMode;
          _error = null;
        }),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: elevateBody(
              weight: FontWeight.w700,
              color: selected ? PesaColors.voidBg : PesaColors.textMuted,
            ),
          ),
        ),
      ),
    );
  }
}
