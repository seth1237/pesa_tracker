import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'auth.dart';
import 'db.dart';
import 'theme.dart';

/// Create the local opening PIN (first time after sign-in).
class SetPinPage extends StatefulWidget {
  final Store store;
  final VoidCallback onDone;

  const SetPinPage({super.key, required this.store, required this.onDone});

  @override
  State<SetPinPage> createState() => _SetPinPageState();
}

class _SetPinPageState extends State<SetPinPage> {
  final _pin = TextEditingController();
  final _confirm = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _pin.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_pin.text != _confirm.text) {
        throw Exception('PINs do not match.');
      }
      await setPin(widget.store, _pin.text);
      await markActive(widget.store);
      if (!mounted) return;
      widget.onDone();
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
          padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
          children: [
            Text('Opening PIN', style: elevateSerif(size: 28)),
            const SizedBox(height: 6),
            const GoldUnderline(width: 52),
            const SizedBox(height: 12),
            Text(
              'This PIN stays on your phone. You will be asked for it after the app sits idle for a few minutes — even offline.',
              style: elevateSans(size: 14, color: PesaColors.muted, height: 1.4),
            ),
            const SizedBox(height: 28),
            _pinField(_pin, 'Create PIN (4–6 digits)'),
            const SizedBox(height: 14),
            _pinField(_confirm, 'Confirm PIN'),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: elevateSans(color: PesaColors.rust, size: 13)),
            ],
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _busy ? null : _save,
              style: FilledButton.styleFrom(
                backgroundColor: PesaColors.forest,
                foregroundColor: PesaColors.gold,
                padding: const EdgeInsets.symmetric(vertical: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: Text('Save PIN',
                  style: elevateSans(weight: FontWeight.w800, color: PesaColors.gold)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Unlock after idle. Fully offline — only checks the local hash.
class UnlockPinPage extends StatefulWidget {
  final Store store;
  final VoidCallback onUnlocked;

  const UnlockPinPage({super.key, required this.store, required this.onUnlocked});

  @override
  State<UnlockPinPage> createState() => _UnlockPinPageState();
}

class _UnlockPinPageState extends State<UnlockPinPage> {
  final _pin = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final ok = await verifyPin(widget.store, _pin.text);
    if (!mounted) return;
    if (!ok) {
      setState(() {
        _busy = false;
        _error = 'Wrong PIN.';
        _pin.clear();
      });
      return;
    }
    await markActive(widget.store);
    if (!mounted) return;
    widget.onUnlocked();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PesaColors.cream,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 72, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('elevate', style: elevateSerif(size: 30, weight: FontWeight.w700)),
              const SizedBox(height: 6),
              const GoldUnderline(width: 48),
              const SizedBox(height: 18),
              Text('Enter your opening PIN', style: elevateSerif(size: 22)),
              const SizedBox(height: 8),
              Text(
                'Works offline. Your account session stays signed in.',
                style: elevateSans(size: 13, color: PesaColors.muted),
              ),
              const SizedBox(height: 28),
              _pinField(_pin, 'PIN', onSubmitted: (_) => _unlock()),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: elevateSans(color: PesaColors.rust, size: 13)),
              ],
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _busy ? null : _unlock,
                  style: FilledButton.styleFrom(
                    backgroundColor: PesaColors.forest,
                    foregroundColor: PesaColors.gold,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: Text('Unlock',
                      style: elevateSans(
                          weight: FontWeight.w800, color: PesaColors.gold)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Widget _pinField(
  TextEditingController controller,
  String label, {
  void Function(String)? onSubmitted,
}) {
  return TextField(
    controller: controller,
    obscureText: true,
    keyboardType: TextInputType.number,
    maxLength: 6,
    onSubmitted: onSubmitted,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    style: elevateSans(size: 22, weight: FontWeight.w700, letterSpacing: 6),
    decoration: InputDecoration(
      labelText: label,
      counterText: '',
      filled: true,
      fillColor: PesaColors.paper,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
    ),
  );
}
