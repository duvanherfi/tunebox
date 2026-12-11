import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

/// Whether YouTube can be reached right now.
///
/// Two sources, because neither is enough alone. The platform's link events
/// say when a network comes or goes, but a link is not a route: a phone whose
/// battery manager has cut the app's background data (MIUI/HyperOS does this
/// with the screen off) still reports Wi-Fi. So every event, and every request
/// that fails, is settled by actually opening a socket to YouTube — and while
/// that fails it keeps being retried, so the answer turns back to online
/// without anyone having to ask.
class NetworkStatus extends ChangeNotifier {
  NetworkStatus({Future<bool> Function()? probe}) : _probe = probe ?? _reachYouTube;

  /// One that never probes and always answers online: the old behaviour, where
  /// every failure was taken as YouTube refusing the track. For tests and for
  /// any caller that has no network to reason about.
  NetworkStatus.assumeOnline() : _probe = _alwaysOnline;

  final Future<bool> Function() _probe;

  StreamSubscription<List<ConnectivityResult>>? _links;
  Timer? _retry;
  Future<bool>? _checking;
  Duration _backoff = _firstRetry;
  final _waiters = <Completer<void>>[];

  static const _firstRetry = Duration(seconds: 2);
  static const _longestRetry = Duration(seconds: 30);

  bool _online = true;
  bool get online => _online;

  /// Starts listening to the platform's link events. Separate from the
  /// constructor so tests can drive [check] without a platform channel.
  Future<void> start() async {
    final connectivity = Connectivity();
    _links = connectivity.onConnectivityChanged.listen((_) => _recheck());
    try {
      final links = await connectivity.checkConnectivity();
      if (links.every((link) => link == ConnectivityResult.none)) {
        _set(false);
        _scheduleRetry();
      }
    } catch (_) {
      // No plugin on this platform: failures alone will drive the answer.
    }
  }

  /// Probes now and answers whether YouTube is reachable. Concurrent callers
  /// share one probe.
  Future<bool> check() => _checking ??= _runProbe();

  /// Completes the next time the network is found to be reachable, at once if
  /// it already is.
  Future<void> untilOnline() {
    if (_online) return Future.value();
    final waiter = Completer<void>();
    _waiters.add(waiter);
    return waiter.future;
  }

  void _recheck() {
    // A new link is the moment to look again, not after the backoff it had
    // grown to while the phone sat in a tunnel.
    _backoff = _firstRetry;
    _retry?.cancel();
    unawaited(check());
  }

  Future<bool> _runProbe() async {
    try {
      final reachable = await _probe();
      _set(reachable);
      if (reachable) {
        _retry?.cancel();
        _backoff = _firstRetry;
      } else {
        _scheduleRetry();
      }
      return reachable;
    } finally {
      _checking = null;
    }
  }

  void _scheduleRetry() {
    if (_retry?.isActive ?? false) return;
    _retry = Timer(_backoff, () => unawaited(check()));
    final doubled = _backoff * 2;
    _backoff = doubled > _longestRetry ? _longestRetry : doubled;
  }

  void _set(bool online) {
    if (online) {
      for (final waiter in _waiters) {
        waiter.complete();
      }
      _waiters.clear();
    }
    if (_online == online) return;
    _online = online;
    notifyListeners();
  }

  @override
  void dispose() {
    _links?.cancel();
    _retry?.cancel();
    super.dispose();
  }

  static Future<bool> _alwaysOnline() async => true;

  /// The host every stream and every browse call goes to. A socket rather than
  /// a DNS lookup, because a lookup can be answered from a cache while the
  /// route itself is blocked.
  static Future<bool> _reachYouTube() async {
    try {
      final socket = await Socket.connect(
        'music.youtube.com',
        443,
        timeout: const Duration(seconds: 6),
      );
      socket.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }
}
