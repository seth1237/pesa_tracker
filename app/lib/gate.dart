import 'package:flutter/material.dart';

import 'auth.dart';
import 'auth_page.dart';
import 'db.dart';
import 'pin_page.dart';
import 'simulation.dart';

enum GatePhase { loading, auth, setPin, unlock, home }

/// Routes splash → account → local PIN → home, and re-locks after idle.
class AppGate extends StatefulWidget {
  final Store store;
  final Widget Function(Store store) homeBuilder;

  const AppGate({super.key, required this.store, required this.homeBuilder});

  @override
  State<AppGate> createState() => AppGateState();
}

class AppGateState extends State<AppGate> with WidgetsBindingObserver {
  GatePhase _phase = GatePhase.loading;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _resolve();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Do not refresh last_active on pause — idle is measured from the last tap.
    if (state == AppLifecycleState.resumed) {
      _onResume();
    }
  }

  Future<void> _onResume() async {
    if (_phase != GatePhase.home) return;
    if (await shouldLockForIdle(widget.store)) {
      if (!mounted) return;
      setState(() => _phase = GatePhase.unlock);
      return;
    }
    await markActive(widget.store);
  }

  Future<void> _resolve() async {
    if (simulationMode) {
      await markActive(widget.store);
      if (!mounted) return;
      setState(() => _phase = GatePhase.home);
      return;
    }
    final session = await loadSession(widget.store);
    if (session == null) {
      if (!mounted) return;
      setState(() => _phase = GatePhase.auth);
      return;
    }
    if (!await hasPin(widget.store)) {
      if (!mounted) return;
      setState(() => _phase = GatePhase.setPin);
      return;
    }
    if (await shouldLockForIdle(widget.store)) {
      if (!mounted) return;
      setState(() => _phase = GatePhase.unlock);
      return;
    }
    await markActive(widget.store);
    if (!mounted) return;
    setState(() => _phase = GatePhase.home);
  }

  void _afterAuth() async {
    if (!await hasPin(widget.store)) {
      setState(() => _phase = GatePhase.setPin);
    } else {
      await markActive(widget.store);
      setState(() => _phase = GatePhase.home);
    }
  }

  /// Call from settings after logout.
  Future<void> signOut() async {
    await clearSession(widget.store);
    if (!mounted) return;
    setState(() => _phase = GatePhase.auth);
  }

  /// Touch activity while the user is navigating the home UI.
  Future<void> noteActivity() => markActive(widget.store);

  @override
  Widget build(BuildContext context) {
    return switch (_phase) {
      GatePhase.loading => const Scaffold(
          body: Center(child: CircularProgressIndicator()),
        ),
      GatePhase.auth => AuthPage(
          store: widget.store,
          onSignedIn: _afterAuth,
        ),
      GatePhase.setPin => SetPinPage(
          store: widget.store,
          onDone: () => setState(() => _phase = GatePhase.home),
        ),
      GatePhase.unlock => UnlockPinPage(
          store: widget.store,
          onUnlocked: () => setState(() => _phase = GatePhase.home),
        ),
      GatePhase.home => Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => noteActivity(),
          child: widget.homeBuilder(widget.store),
        ),
    };
  }
}
