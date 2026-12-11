import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../data/network_status.dart';
import '../../l10n/app_localizations.dart';
import '../../main.dart';

/// A strip across the top of the app while YouTube cannot be reached, and for
/// a moment after it can again.
///
/// Above every route rather than in one screen: being offline is a fact about
/// the app, and the screen that would explain it is whichever one is open. It
/// takes the status bar's inset for itself while it shows, so the app bar
/// below does not leave a second gap the height of the clock.
class NetworkStatusBar extends StatefulWidget {
  const NetworkStatusBar({
    super.key,
    required this.child,
    this.status,
    this.waiting,
  });

  final Widget child;

  /// Injected by tests; the app's own instance otherwise.
  final NetworkStatus? status;

  /// Whether the queue is holding a track for the network to come back.
  final ValueListenable<bool>? waiting;

  @override
  State<NetworkStatusBar> createState() => _NetworkStatusBarState();
}

enum _Shown { nothing, offline, backOnline }

class _NetworkStatusBarState extends State<NetworkStatusBar> {
  late final NetworkStatus _status = widget.status ?? network;
  late final ValueListenable<bool> _waiting =
      widget.waiting ?? playerService.waitingForNetwork;

  late _Shown _shown = _status.online ? _Shown.nothing : _Shown.offline;
  Timer? _hide;

  /// Long enough to be read, short enough not to become furniture.
  static const _backOnlineFor = Duration(seconds: 3);

  @override
  void initState() {
    super.initState();
    _status.addListener(_changed);
  }

  @override
  void dispose() {
    _status.removeListener(_changed);
    _hide?.cancel();
    super.dispose();
  }

  void _changed() {
    _hide?.cancel();
    if (!_status.online) {
      setState(() => _shown = _Shown.offline);
    } else if (_shown == _Shown.offline) {
      setState(() => _shown = _Shown.backOnline);
      _hide = Timer(_backOnlineFor, () {
        if (mounted) setState(() => _shown = _Shown.nothing);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final showing = _shown != _Shown.nothing;

    // One tree in every state, so the app below keeps its state when the bar
    // comes and goes; only the inset it is handed changes.
    return Column(
      children: [
        AnimatedSize(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: showing
              ? ValueListenableBuilder<bool>(
                  valueListenable: _waiting,
                  builder: (context, waiting, _) => _Strip(
                    shown: _shown,
                    waiting: waiting,
                    top: media.padding.top,
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: showing,
            child: widget.child,
          ),
        ),
      ],
    );
  }
}

class _Strip extends StatelessWidget {
  const _Strip({required this.shown, required this.waiting, required this.top});

  final _Shown shown;
  final bool waiting;
  final double top;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = Theme.of(context).colorScheme;
    final offline = shown == _Shown.offline;

    final background = offline ? colors.inverseSurface : colors.primaryContainer;
    final foreground =
        offline ? colors.onInverseSurface : colors.onPrimaryContainer;
    final text = !offline
        ? l10n.networkBackOnline
        : waiting
            ? l10n.networkOfflineWaiting
            : l10n.networkOffline;

    // The clock and battery sit on this strip now, so they take its contrast
    // rather than whatever the app bar below asked for.
    final dark = ThemeData.estimateBrightnessForColor(background) == Brightness.dark;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Material(
        color: background,
        child: Semantics(
          liveRegion: true,
          child: Padding(
            padding: EdgeInsets.fromLTRB(16, top + 6, 16, 8),
            child: Row(
              children: [
                Icon(
                  offline ? Icons.cloud_off_rounded : Icons.cloud_done_rounded,
                  size: 18,
                  color: foreground,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    text,
                    style: Theme.of(context)
                        .textTheme
                        .labelLarge
                        ?.copyWith(color: foreground),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
