import 'package:flutter/material.dart';

import 'auth.dart';
import 'db.dart';
import 'theme.dart';

/// First-run / signed-out screen. Account create and login require the network.
class AuthPage extends StatefulWidget {
  final Store store;
  final VoidCallback onSignedIn;

  const AuthPage({super.key, required this.store, required this.onSignedIn});

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage> {
  final _url = TextEditingController();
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
    final url = await widget.store.get('url') ?? '';
    final email = await widget.store.get('email') ?? '';
    if (!mounted) return;
    setState(() {
      _url.text = url;
      _email.text = email;
    });
  }

  @override
  void dispose() {
    _url.dispose();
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
          ? await registerAccount(
              url: _url.text,
              email: _email.text,
              password: _password.text,
            )
          : await loginAccount(
              url: _url.text,
              email: _email.text,
              password: _password.text,
            );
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
      backgroundColor: PesaColors.cream,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 36, 24, 24),
          children: [
            Text('elevate', style: elevateSerif(size: 34, weight: FontWeight.w700)),
            const SizedBox(height: 6),
            const GoldUnderline(width: 56),
            const SizedBox(height: 12),
            Text(
              _create
                  ? 'Create an account to back up your money story. You need to be online for this step.'
                  : 'Sign in to restore your sync session. You need to be online for this step.',
              style: elevateSans(size: 14, color: PesaColors.muted, height: 1.4),
            ),
            const SizedBox(height: 28),
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: PesaColors.paper,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(children: [
                Expanded(child: _modeChip('Create account', true)),
                Expanded(child: _modeChip('Sign in', false)),
              ]),
            ),
            const SizedBox(height: 22),
            _field(
              controller: _url,
              label: 'Server address',
              hint: 'https://your-server.example',
              keyboard: TextInputType.url,
            ),
            const SizedBox(height: 14),
            _field(
              controller: _email,
              label: 'Email',
              hint: 'you@example.com',
              keyboard: TextInputType.emailAddress,
            ),
            const SizedBox(height: 14),
            _field(
              controller: _password,
              label: 'Password',
              hint: _create ? 'At least 8 characters' : 'Your password',
              obscure: _obscure,
              suffix: IconButton(
                onPressed: () => setState(() => _obscure = !_obscure),
                icon: Icon(
                  _obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined,
                  color: PesaColors.muted,
                ),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 14),
              Text(_error!, style: elevateSans(color: PesaColors.rust, size: 13)),
            ],
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _busy ? null : _submit,
                style: FilledButton.styleFrom(
                  backgroundColor: PesaColors.forest,
                  foregroundColor: PesaColors.gold,
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: _busy
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.4,
                          color: PesaColors.gold,
                        ),
                      )
                    : Text(
                        _create ? 'Create account' : 'Sign in',
                        style: elevateSans(weight: FontWeight.w800, color: PesaColors.gold),
                      ),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              'After this, you will set a local opening PIN. That PIN works offline and only unlocks this phone.',
              style: elevateSans(size: 12, color: PesaColors.muted, height: 1.4),
            ),
          ],
        ),
      ),
    );
  }

  Widget _modeChip(String label, bool createMode) {
    final selected = _create == createMode;
    return Material(
      color: selected ? PesaColors.forest : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => setState(() {
          _create = createMode;
          _error = null;
        }),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: elevateSans(
              weight: FontWeight.w700,
              color: selected ? PesaColors.gold : PesaColors.ink,
            ),
          ),
        ),
      ),
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String label,
    required String hint,
    TextInputType? keyboard,
    bool obscure = false,
    Widget? suffix,
  }) {
    return TextField(
      controller: controller,
      keyboardType: keyboard,
      obscureText: obscure,
      style: elevateSans(weight: FontWeight.w600),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        filled: true,
        fillColor: PesaColors.paper,
        suffixIcon: suffix,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}
