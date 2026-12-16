import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'auth.dart';
import 'biometrics.dart';
import 'db.dart';
import 'theme.dart';

/// First-time PIN with numeric keypad (4–6 digits).
class SetPinPage extends StatefulWidget {
  final Store store;
  final VoidCallback onDone;

  const SetPinPage({super.key, required this.store, required this.onDone});

  @override
  State<SetPinPage> createState() => _SetPinPageState();
}

class _SetPinPageState extends State<SetPinPage> {
  String _pin = '';
  String? _confirming;
  String? _error;

  bool get _isConfirm => _confirming != null;

  void _tap(String d) {
    HapticFeedback.selectionClick();
    setState(() {
      _error = null;
      if (_pin.length >= 6) return;
      _pin += d;
      if (_pin.length >= 4 && !_isConfirm && _pin.length == 6) {
        // allow 4–6; user presses Save when ready for 4–5
      }
    });
  }

  void _back() {
    if (_pin.isEmpty) return;
    setState(() {
      _pin = _pin.substring(0, _pin.length - 1);
      _error = null;
    });
  }

  Future<void> _continue() async {
    if (_pin.length < 4) {
      setState(() => _error = 'Use 4–6 digits.');
      return;
    }
    if (!_isConfirm) {
      setState(() {
        _confirming = _pin;
        _pin = '';
        _error = null;
      });
      return;
    }
    if (_pin != _confirming) {
      setState(() {
        _error = 'PINs don’t match. Use 4–6 digits.';
        _pin = '';
      });
      return;
    }
    await setPin(widget.store, _pin);
    await markActive(widget.store);
    if (!mounted) return;
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: PesaColors.voidBg,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 36, 24, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('elevate',
                        style: elevateTitle(size: 20, color: PesaColors.lime)),
                    const SizedBox(height: 28),
                    Text(
                      _isConfirm ? 'Confirm\nyour PIN' : 'Set your\nopening PIN',
                      style: elevateDisplay(size: 32),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _isConfirm
                          ? 'Enter the same PIN once more to save it.'
                          : 'Locks after ~3 minutes idle. Stored only on this device — works offline.',
                      style: elevateBody(
                          size: 14, color: PesaColors.textMuted, height: 1.4),
                    ),
                    const SizedBox(height: 36),
                    Text(
                      _isConfirm ? 'CONFIRM PIN' : 'CREATE PIN',
                      style: elevateLabel(),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var i = 0; i < 6; i++)
                          Container(
                            width: 12,
                            height: 12,
                            margin: const EdgeInsets.symmetric(horizontal: 7),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: i < _pin.length
                                  ? PesaColors.lime
                                  : PesaColors.surface2,
                              border: i < _pin.length
                                  ? null
                                  : Border.all(color: PesaColors.line),
                            ),
                          ),
                      ],
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 16),
                      Center(
                        child: Text(_error!,
                            style: elevateBody(size: 13, color: PesaColors.coral)),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            _Keypad(onDigit: _tap, onBack: _back),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
              child: SizedBox(
                width: double.infinity,
                height: 52,
                child: FilledButton(
                  onPressed: _continue,
                  style: FilledButton.styleFrom(
                    backgroundColor: PesaColors.lime,
                    foregroundColor: PesaColors.onCta,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                  child: Text(
                    _isConfirm ? 'Save PIN' : 'Continue',
                    style: elevateBody(
                        weight: FontWeight.w800, color: PesaColors.onCta),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Idle unlock with the same keypad.
class UnlockPinPage extends StatefulWidget {
  final Store store;
  final VoidCallback onUnlocked;

  const UnlockPinPage({super.key, required this.store, required this.onUnlocked});

  @override
  State<UnlockPinPage> createState() => _UnlockPinPageState();
}

class _UnlockPinPageState extends State<UnlockPinPage> {
  String _pin = '';
  String? _error;
  bool _biometricAvailable = false;
  bool _preferBiometric = true;
  bool _showPin = false;

  @override
  void initState() {
    super.initState();
    _bootBiometric();
  }

  Future<void> _bootBiometric() async {
    final enabled = await biometricUnlockEnabled(widget.store);
    final supported = await deviceSupportsBiometrics();
    if (!mounted) return;
    setState(() {
      _preferBiometric = enabled;
      _biometricAvailable = supported;
      _showPin = !(enabled && supported);
    });
    if (enabled && supported) {
      await _tryBio();
    }
  }

  Future<void> _tryBio() async {
    final ok = await tryBiometricUnlock(reason: 'Unlock Elevate with biometrics');
    if (!mounted) return;
    if (ok) {
      await markActive(widget.store);
      if (!mounted) return;
      widget.onUnlocked();
      return;
    }
    setState(() => _showPin = true);
  }

  void _tap(String d) {
    HapticFeedback.selectionClick();
    setState(() {
      _error = null;
      if (_pin.length >= 6) return;
      _pin += d;
    });
    if (_pin.length >= 4) _tryUnlock();
  }

  void _back() {
    if (_pin.isEmpty) return;
    setState(() {
      _pin = _pin.substring(0, _pin.length - 1);
      _error = null;
    });
  }

  Future<void> _tryUnlock() async {
    final ok = await verifyPin(widget.store, _pin);
    if (!mounted) return;
    if (!ok) {
      if (_pin.length >= 6) {
        setState(() {
          _error = 'Wrong PIN.';
          _pin = '';
        });
      }
      return;
    }
    await markActive(widget.store);
    if (!mounted) return;
    widget.onUnlocked();
  }

  @override
  Widget build(BuildContext context) {
    final showBioGate = _biometricAvailable && _preferBiometric && !_showPin;
    return Scaffold(
      backgroundColor: PesaColors.voidBg,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(24, 48, 24, 12),
                child: Column(
                  children: [
                    Image.asset(
                      'assets/brand/dashboard_header.png',
                      height: 36,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) => Text('elevate',
                          style:
                              elevateTitle(size: 20, color: PesaColors.lime)),
                    ),
                    const SizedBox(height: 36),
                    Text(
                      showBioGate
                          ? 'Unlock with\nfingerprint'
                          : 'Enter your\nopening PIN',
                      textAlign: TextAlign.center,
                      style: elevateDisplay(size: 30),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      showBioGate
                          ? 'Or use your PIN if biometrics are unavailable.'
                          : 'Works offline. Your account session stays signed in.',
                      textAlign: TextAlign.center,
                      style: elevateBody(size: 13, color: PesaColors.textMuted),
                    ),
                    if (showBioGate) ...[
                      const SizedBox(height: 40),
                      Icon(Icons.fingerprint,
                          size: 72, color: PesaColors.brand),
                      const SizedBox(height: 20),
                      FilledButton(
                        onPressed: _tryBio,
                        style: FilledButton.styleFrom(
                          backgroundColor: PesaColors.lime,
                          foregroundColor: PesaColors.onCta,
                        ),
                        child: Text('Try fingerprint',
                            style: elevateBody(
                                weight: FontWeight.w800,
                                color: PesaColors.onCta)),
                      ),
                      TextButton(
                        onPressed: () => setState(() => _showPin = true),
                        child: Text('Use PIN instead',
                            style: elevateBody(
                                weight: FontWeight.w700,
                                color: PesaColors.brand)),
                      ),
                    ] else ...[
                      const SizedBox(height: 36),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (var i = 0; i < 6; i++)
                            Container(
                              width: 12,
                              height: 12,
                              margin: const EdgeInsets.symmetric(horizontal: 7),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: i < _pin.length
                                    ? PesaColors.lime
                                    : PesaColors.surface2,
                              ),
                            ),
                        ],
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 14),
                        Text(_error!,
                            style: elevateBody(
                                size: 13, color: PesaColors.coral)),
                      ],
                      if (_biometricAvailable && _preferBiometric)
                        TextButton(
                          onPressed: () {
                            setState(() => _showPin = false);
                            _tryBio();
                          },
                          child: Text('Use fingerprint',
                              style: elevateBody(
                                  weight: FontWeight.w700,
                                  color: PesaColors.brand)),
                        ),
                    ],
                  ],
                ),
              ),
            ),
            if (!showBioGate) ...[
              _Keypad(onDigit: _tap, onBack: _back),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
                child: SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: FilledButton(
                    onPressed: () async {
                      if (_pin.length < 4) {
                        setState(() => _error = 'Use 4–6 digits.');
                        return;
                      }
                      final ok = await verifyPin(widget.store, _pin);
                      if (!mounted) return;
                      if (!ok) {
                        setState(() {
                          _error = 'Wrong PIN.';
                          _pin = '';
                        });
                        return;
                      }
                      await markActive(widget.store);
                      if (!mounted) return;
                      widget.onUnlocked();
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: PesaColors.lime,
                      foregroundColor: PesaColors.onCta,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                      ),
                    ),
                    child: Text('Unlock',
                        style: elevateBody(
                            weight: FontWeight.w800, color: PesaColors.onCta)),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Keypad extends StatelessWidget {
  final void Function(String) onDigit;
  final VoidCallback onBack;

  const _Keypad({required this.onDigit, required this.onBack});

  @override
  Widget build(BuildContext context) {
    Widget key(String label, {VoidCallback? onTap, Widget? child, String? semanticLabel}) {
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.all(ElevateSpace.xxs + 2),
          child: ElevatePressable(
            onPressed: onTap,
            semanticLabel: semanticLabel ?? label,
            child: Material(
              color: PesaColors.surface,
              borderRadius: ElevateRadii.lgAll,
              child: SizedBox(
                height: 56,
                child: Center(
                  child: child ??
                      Text(label, style: elevateTitle(size: ElevateType.titleLg - 2)),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18),
      child: Column(
        children: [
          for (final row in [
            ['1', '2', '3'],
            ['4', '5', '6'],
            ['7', '8', '9'],
          ])
            Row(children: [
              for (final d in row) key(d, onTap: () => onDigit(d)),
            ]),
          Row(children: [
            const Expanded(child: SizedBox()),
            key('0', onTap: () => onDigit('0')),
            key('',
                onTap: onBack,
                semanticLabel: 'Delete',
                child: Icon(Icons.backspace_outlined,
                    color: PesaColors.textMuted)),
          ]),
        ],
      ),
    );
  }
}
