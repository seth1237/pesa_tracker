import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';

import 'db.dart';
import 'simulation.dart';

const _prefKey = 'biometric_unlock';

final LocalAuthentication _auth = LocalAuthentication();

Future<bool> biometricUnlockEnabled(Store store) async {
  final raw = await store.get(_prefKey);
  if (raw == null) return true; // default on when hardware exists
  return raw == '1';
}

Future<void> setBiometricUnlockEnabled(Store store, bool on) async {
  await store.set(_prefKey, on ? '1' : '0');
}

Future<bool> deviceSupportsBiometrics() async {
  if (simulationMode) return false;
  try {
    final can = await _auth.canCheckBiometrics;
    final supported = await _auth.isDeviceSupported();
    if (!can && !supported) return false;
    final types = await _auth.getAvailableBiometrics();
    return types.isNotEmpty || supported;
  } on PlatformException {
    return false;
  } catch (_) {
    return false;
  }
}

/// Prompt system biometric. Returns true when unlocked.
Future<bool> tryBiometricUnlock({
  String reason = 'Unlock Elevate',
}) async {
  if (simulationMode) return false;
  try {
    return await _auth.authenticate(
      localizedReason: reason,
      biometricOnly: true,
      persistAcrossBackgrounding: true,
    );
  } on PlatformException {
    return false;
  } catch (_) {
    return false;
  }
}
