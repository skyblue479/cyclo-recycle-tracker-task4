import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'firestore_cyclo_repository.dart';
import 'integration_session_factory.dart';

/// Owns exactly one repository for a keyed authenticated UI session.
/// E1 intentionally renders a diagnostic dashboard; E2 replaces that body.
class IntegrationSessionGate extends StatefulWidget {
  const IntegrationSessionGate({
    super.key,
    required this.uid,
    required this.adminScope,
    required this.factory,
    required this.onLogout,
    this.dashboardBuilder,
  });

  final String uid;
  final bool adminScope;
  final IntegrationSessionFactory factory;
  final Future<void> Function() onLogout;
  final Widget Function(FirestoreCycloRepository repository)? dashboardBuilder;

  @override
  State<IntegrationSessionGate> createState() => _IntegrationSessionGateState();
}

class _IntegrationSessionGateState extends State<IntegrationSessionGate> {
  FirestoreCycloRepository? _repository;
  bool _busy = true;
  bool _failed = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant IntegrationSessionGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uid != widget.uid || oldWidget.adminScope != widget.adminScope ||
        oldWidget.factory != widget.factory) {
      _release();
      _busy = true;
      _failed = false;
      unawaited(_load());
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _release() {
    _generation++;
    final old = _repository;
    _repository = null;
    old?.removeListener(_changed);
    old?.dispose();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    try {
      final repo = _repository ?? widget.factory(widget.uid, widget.adminScope);
      if (_repository == null) {
        _repository = repo;
        repo.addListener(_changed);
      }
      if (repo.sessionUid != widget.uid || repo.adminScope != widget.adminScope ||
          !repo.sessionActive) {
        throw StateError('Repository scope mismatch.');
      }
      const timeout = Duration(seconds: 20);
      if (widget.adminScope) {
        await repo.verifyAdminSession().timeout(timeout);
      } else {
        await repo.refreshOwnProfile().timeout(timeout);
      }
      if (!mounted || generation != _generation || !repo.sessionActive) return;
      await repo.refreshCatalogue().timeout(timeout);
      if (widget.dashboardBuilder != null) {
        if (widget.adminScope) {
          await repo.refreshAdminDirectory().timeout(timeout);
          await repo.refreshSystemNotifications().timeout(timeout);
        } else {
          await repo.refreshOwnHistory().timeout(timeout);
          await repo.refreshOwnNotifications().timeout(timeout);
          await repo.refreshOwnRedemptions().timeout(timeout);
        }
      }
      if (!mounted || generation != _generation) return;
      if (!repo.sessionActive || (widget.adminScope && !repo.isAdminAuthorized)) {
        throw StateError('Session no longer authorized.');
      }
      setState(() {
        _busy = false;
        _failed = false;
      });
    } catch (_) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _busy = false;
        _failed = true;
      });
    }
  }

  void _retry() {
    if (_busy || _repository?.sessionActive == false) return;
    _release(); // A timed-out request must never publish into a new attempt.
    setState(() {
      _busy = true;
      _failed = false;
    });
    unawaited(_load());
  }

  Future<void> _logout() async {
    _release();
    if (mounted) setState(() => _busy = true);
    await widget.onLogout();
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final repo = _repository;
    final invalid = repo != null && (!repo.sessionActive ||
        (repo.sessionUid != widget.uid || repo.adminScope != widget.adminScope));
    if (!_busy && !_failed && !invalid && repo != null &&
        (!widget.adminScope || repo.isAdminAuthorized) && widget.dashboardBuilder != null) {
      // Separate route stack disappears with the authenticated gate.
      return Navigator(
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (_) => widget.dashboardBuilder!(repo),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('CYCLO · Database Session'), actions: [
        TextButton(onPressed: _logout, child: const Text('Sign out')),
      ]),
      body: Center(child: SingleChildScrollView(child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Phase E1 · Repository session gate'),
          const SizedBox(height: 16),
          if (invalid) ...[
            const Text('Session ended. Protected data cleared.'),
          ] else if (_busy) ...[
            const CircularProgressIndicator(),
            const Text('Verifying repository session...'),
          ] else if (!_failed && repo != null && repo.isLoaded &&
              (widget.adminScope ? repo.isAdminAuthorized : repo.currentProfile != null)) ...[
            const Text('E1 SESSION READY'),
            Text(widget.adminScope ? 'Scope: ADMIN' : 'Scope: USER'),
            if (!widget.adminScope) ...[
              Text('Profile: ${repo.currentProfile!.username}'),
              Text('Available points: ${repo.wallet!.availablePoints}'),
            ],
            Text('Materials: ${repo.materials.length}'),
            Text('Centres: ${repo.centres.length}'),
            Text('Vouchers: ${repo.vouchers.length}'),
            const Text('Read-only integration gate. Module integration comes next.'),
          ] else ...[
            const Text('Repository could not be verified. No demo data displayed.'),
            FilledButton(onPressed: _retry, child: const Text('Retry')),
          ],
        ]),
      ))),
    );
  }
}
