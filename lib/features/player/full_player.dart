import 'dart:ui';

import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../core/theme/app_theme.dart';
import '../../data/models/song.dart' show thumbnailAt;
import '../../l10n/app_localizations.dart';
import '../../main.dart';
import '../nightstand/idle_watcher.dart';
import '../nightstand/nightstand.dart';
import '../shared/song_menu.dart';
import 'cast_sheet.dart';
import 'lyrics_view.dart';
import 'playback_sheet.dart';
import 'swipe_to_change.dart';
import 'queue_sheet.dart';

/// The player in its expanded state.
///
/// Presentational, like its collapsed counterpart: the sheet owns the size and
/// the drag, so this only draws and can be faded in mid-gesture.
///
/// The cover is the background as well as the subject — blurred and darkened
/// behind everything — so the screen takes the colour of whatever is playing
/// without a palette having to be computed for it.
class FullPlayer extends StatefulWidget {
  const FullPlayer({super.key, required this.item, required this.onCollapse});

  final MediaItem item;
  final VoidCallback onCollapse;

  static String format(Duration duration) {
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  State<FullPlayer> createState() => _FullPlayerState();
}

class _FullPlayerState extends State<FullPlayer> {
  /// Whether the words have taken the cover's place. In place rather than over
  /// it: reading along and reaching for pause are the same moment.
  bool _showLyrics = false;

  /// Swaps the cover for the video, or back, keeping the second the track had
  /// reached. Asked of the service rather than tracked here: which engine is
  /// sounding is playback's business, and the screen only reflects it.
  Future<void> _toggleVideo() async {
    if (playerService.showingVideo) {
      await playerService.hideVideo();
      if (mounted) setState(() {});
      return;
    }

    final shown = await playerService.showVideo();
    if (!mounted) return;
    setState(() {});
    // Said out loud rather than left as a button that did nothing: most songs
    // are art tracks and have no video anywhere, and a search that came back
    // empty looks exactly like one that never ran.
    // While casting the refusal is the session's, not the track's: saying the
    // song has no video would be wrong about a song that does.
    if (!shown) {
      final l10n = AppLocalizations.of(context)!;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            playerService.casting ? l10n.videoNotWhileCasting : l10n.videoNone,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final art = widget.item.artUri?.toString();
    final size = MediaQuery.sizeOf(context);

    // Side by side once the screen is wider than it is tall. Stacking a square
    // cover above the controls on a landscape phone leaves the cover a sliver:
    // there is height for one of the two, and it is not the picture.
    final sideBySide = size.width > size.height;

    // This widget is only built once the panel is past a quarter of its
    // travel, so "the player is open" — one of the two conditions for the
    // nightstand to come up by itself — comes free with being mounted.
    return StreamBuilder<PlaybackState>(
      stream: playerService.playbackState,
      builder: (context, playback) => IdleWatcher(
        seconds: settings.nightstandIdleSeconds,
        enabled: playback.data?.playing ?? false,
        onIdle: () => openNightstand(context),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (art != null) _Backdrop(url: art),
            SafeArea(
              child: Column(
                children: [
                  _Handle(onCollapse: widget.onCollapse),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: sideBySide
                          ? Row(
                              children: [
                                Expanded(child: _stage(art)),
                                const SizedBox(width: 32),
                                Expanded(
                                  // Scrollable rather than fixed: on a
                                  // short landscape screen the panel is a
                                  // couple of pixels taller than the space,
                                  // and a player that reports an overflow to
                                  // its user is worse than one that lets
                                  // them nudge it.
                                  child: SingleChildScrollView(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: _panel(),
                                    ),
                                  ),
                                ),
                              ],
                            )
                          : Column(
                              children: [
                                Expanded(child: _stage(art)),
                                const SizedBox(height: 16),
                                ..._panel(),
                                const SizedBox(height: 8),
                              ],
                            ),
                    ),
                  ),
                  // What is coming, one tap away, named rather than
                  // hidden behind an icon nobody presses to find out.
                  const _QueueHandle(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The cover, or the words in its place. Sized from what it is given rather
  /// than from the screen, so the same widget fits both layouts.
  Widget _stage(String? art) {
    if (playerService.showingVideo) {
      final controller = playerService.video.controller;
      if (controller != null) {
        return AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          child: _VideoStage(
            key: const ValueKey('video'),
            controller: controller,
          ),
        );
      }
    }

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 300),
      child: _showLyrics
          ? LyricsView(
              // Keyed by the song, the way the cover below is, and not by
              // "the words" in the abstract. A switcher tells its children
              // apart by their key alone — its default transition builds its
              // own key out of the child's — and with a key that never
              // changed, a track change replaced the entry without ever
              // taking the old one down: no deactivate, no dispose, one more
              // live copy of the words on the stage per song, each still
              // following playback. On screen that read as the words being
              // stuck on the song the panel was opened with; they were only
              // underneath. Measured on a device, before and after.
              key: ValueKey('lyrics/${playerService.currentSong?.videoId}'),
              song: playerService.currentSong,
            )
          : LayoutBuilder(
              builder: (context, constraints) => Center(
                child: _Cover(
                  key: ValueKey(widget.item.id),
                  url: art,
                  size: [
                    constraints.maxWidth,
                    constraints.maxHeight,
                    420.0,
                  ].reduce((a, b) => a < b ? a : b),
                ),
              ),
            ),
    );
  }

  List<Widget> _panel() => [
    _Title(item: widget.item),
    const SizedBox(height: 16),
    _QuickActions(
      showingLyrics: _showLyrics,
      onToggleLyrics: () => setState(() => _showLyrics = !_showLyrics),
      onToggleVideo: _toggleVideo,
    ),
    const SizedBox(height: 8),
    _ProgressBar(total: widget.item.duration ?? Duration.zero),
    const _Controls(),
  ];
}

/// The cover, blurred to a wash of its own colours, under a scrim heavy enough
/// that text stays readable over a white sleeve.
class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.url});

  /// A backdrop is a wash of colour, not a picture: it is scaled across the
  /// whole screen and then blurred past any detail it ever had. Decoding it at
  /// the size it arrived at would cost megabytes to produce something a
  /// postage stamp produces just as well.
  static const _backdropPixels = 128;

  final String url;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Stack(
      fit: StackFit.expand,
      children: [
        ImageFiltered(
          imageFilter: ImageFilter.blur(sigmaX: 40, sigmaY: 40),
          child: Image.network(
            thumbnailAt(url, _backdropPixels),
            fit: BoxFit.cover,
            cacheWidth: _backdropPixels,
            errorBuilder: (_, _, _) => ColoredBox(color: colors.surface),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                colors.surface.withValues(alpha: 0.35),
                colors.surface.withValues(alpha: 0.72),
                colors.surface.withValues(alpha: 0.96),
              ],
              stops: const [0, 0.6, 1],
            ),
          ),
        ),
      ],
    );
  }
}

/// A grab handle rather than a back arrow: this panel is dragged shut, not
/// navigated away from. The track's menu sits beside it.
class _Handle extends StatelessWidget {
  const _Handle({required this.onCollapse});

  final VoidCallback onCollapse;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Row(
      children: [
        const CastButton(),
        Expanded(
          child: GestureDetector(
            onTap: onCollapse,
            behavior: HitTestBehavior.opaque,
            child: Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  color: colors.onSurfaceVariant.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
        ),
        SizedBox(
          width: 48,
          child: IconButton(
            tooltip: AppLocalizations.of(context)!.tipMore,
            icon: const Icon(Icons.more_vert_rounded),
            onPressed: () {
              final song = playerService.currentSong;
              if (song != null) showSongMenu(context, song);
            },
          ),
        ),
      ],
    );
  }
}

class _Title extends StatelessWidget {
  const _Title({required this.item});

  final MediaItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Column(
      children: [
        Text(
          item.title,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
            letterSpacing: -0.5,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          item.artist ?? '',
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// The four things reached for while a track plays, one tap each instead of two
/// through a menu: a radio from here, the words, keeping it, liking it.
class _QuickActions extends StatelessWidget {
  const _QuickActions({
    required this.showingLyrics,
    required this.onToggleLyrics,
    required this.onToggleVideo,
  });

  final bool showingLyrics;
  final VoidCallback onToggleLyrics;
  final Future<void> Function() onToggleVideo;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final song = playerService.currentSong;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _RoundAction(
          icon: Icons.radio_rounded,
          tooltip: l10n.menuRadio,
          onPressed: song == null ? null : () => playerService.startRadio(song),
        ),
        _RoundAction(
          icon: Icons.lyrics_outlined,
          tooltip: l10n.lyricsTitle,
          selected: showingLyrics,
          onPressed: onToggleLyrics,
        ),
        // Offered on every track, not only the ones served with a picture:
        // when this track carries none, the switch goes looking for the video
        // version by name. That search is a few round trips, so the button
        // spins while it runs.
        if (song != null)
          ValueListenableBuilder<bool>(
            valueListenable: playerService.searchingVideo,
            builder: (context, searching, _) => _RoundAction(
              icon: playerService.showingVideo
                  ? Icons.music_note_rounded
                  : Icons.smart_display_outlined,
              tooltip: playerService.showingVideo
                  ? l10n.videoShowSong
                  : l10n.videoShowVideo,
              selected: playerService.showingVideo,
              busy: searching,
              onPressed: searching ? null : onToggleVideo,
            ),
          ),
        ListenableBuilder(
          listenable: downloads,
          builder: (context, _) {
            final saved = song != null && downloads.has(song.videoId);
            final busy = song != null && downloads.isDownloading(song.videoId);
            return _RoundAction(
              icon: saved
                  ? Icons.download_done_rounded
                  : Icons.download_outlined,
              tooltip: saved ? l10n.menuRemoveDownload : l10n.menuDownload,
              selected: saved,
              busy: busy,
              onPressed: song == null || busy
                  ? null
                  : () => saved
                        ? downloads.remove(song.videoId)
                        : playerService.download(song),
            );
          },
        ),
        ValueListenableBuilder<DateTime?>(
          valueListenable: playerService.sleepAt,
          builder: (context, sleeping, _) => _RoundAction(
            icon: sleeping == null ? Icons.tune_rounded : Icons.bedtime_rounded,
            tooltip: l10n.playbackControls,
            selected: sleeping != null,
            onPressed: () => showPlaybackSheet(context),
          ),
        ),
        ListenableBuilder(
          listenable: likes,
          builder: (context, _) {
            final liked = song != null && likes.isLiked(song.videoId);
            return _RoundAction(
              icon: liked
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              tooltip: l10n.menuLike,
              selected: liked,
              onPressed: song == null || !session.isSignedIn
                  ? null
                  : () => likes.toggle(song),
            );
          },
        ),
      ],
    );
  }
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.selected = false,
    this.busy = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool selected;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: selected
            ? colors.primaryContainer
            : colors.surfaceContainerHighest.withValues(alpha: 0.55),
        foregroundColor: selected ? colors.onPrimaryContainer : null,
        padding: const EdgeInsets.all(12),
      ),
      icon: busy
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(icon),
    );
  }
}

/// The cover, swipeable, and lifted off its own blurred background — without a
/// shadow it dissolves into the wash it came from.
class _Cover extends StatelessWidget {
  const _Cover({super.key, required this.url, required this.size});

  final String? url;
  final double size;

  @override
  Widget build(BuildContext context) {
    return SwipeToChangeTrack(
      travel: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.45),
              blurRadius: 36,
              offset: const Offset(0, 14),
            ),
          ],
        ),
        child: Artwork(url: url, size: size, radius: 24),
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    return StreamBuilder<PlaybackState>(
      stream: playerService.playbackState,
      builder: (context, snapshot) {
        final state = snapshot.data;
        final playing = state?.playing ?? false;
        final busy =
            state?.processingState == AudioProcessingState.loading ||
            state?.processingState == AudioProcessingState.buffering;

        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const ShuffleButton(),
            IconButton(
              iconSize: 36,
              tooltip: l10n.tipPrevious,
              icon: const Icon(Icons.skip_previous_rounded),
              onPressed: playerService.skipToPrevious,
            ),
            const SizedBox(width: 4),
            SizedBox(
              width: 72,
              height: 72,
              child: busy
                  ? const Center(child: CircularProgressIndicator())
                  : IconButton.filled(
                      iconSize: 38,
                      tooltip: playing ? l10n.tipPause : l10n.tipPlay,
                      // A squircle rather than a circle: it is the biggest
                      // target on the screen and the shape should say so.
                      style: IconButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(22),
                        ),
                      ),
                      icon: Icon(
                        playing
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                      ),
                      onPressed: playing
                          ? playerService.pause
                          : playerService.play,
                    ),
            ),
            const SizedBox(width: 4),
            IconButton(
              iconSize: 36,
              tooltip: l10n.tipNext,
              icon: const Icon(Icons.skip_next_rounded),
              onPressed: playerService.skipToNext,
            ),
            const RepeatButton(),
          ],
        );
      },
    );
  }
}

/// Seek bar driven by the player's own position stream rather than the media
/// session, so the handle moves smoothly instead of once per state broadcast.
class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.total});

  final Duration total;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return StreamBuilder<Duration>(
      stream: playerService.shownPosition,
      builder: (context, snapshot) {
        final position = snapshot.data ?? Duration.zero;
        final duration = playerService.shownDuration ?? total;
        final max = duration.inMilliseconds.toDouble();
        final value = position.inMilliseconds.clamp(0, max.toInt()).toDouble();

        final labels = theme.textTheme.labelMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        );

        return Column(
          children: [
            SliderTheme(
              // Thin track, small handle: this is a readout first and a control
              // second, and the default sizes read as a form field.
              data: SliderThemeData(
                trackHeight: 4,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
                inactiveTrackColor: theme.colorScheme.onSurface.withValues(
                  alpha: 0.18,
                ),
              ),
              child: Slider(
                value: max <= 0 ? 0 : value,
                max: max <= 0 ? 1 : max,
                onChanged: max <= 0
                    ? null
                    : (next) => playerService.seek(
                        Duration(milliseconds: next.round()),
                      ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(FullPlayer.format(position), style: labels),
                  Text(FullPlayer.format(duration), style: labels),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// A pull tab for the queue that says what is next, rather than an icon the
/// listener has to press to find out.
class _QueueHandle extends StatelessWidget {
  const _QueueHandle();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    return StreamBuilder<List<MediaItem>>(
      stream: playerService.queue,
      builder: (context, snapshot) {
        final queue = snapshot.data ?? const <MediaItem>[];
        final at = playerService.currentIndex + 1;
        final next = at < queue.length ? queue[at].title : null;

        return InkWell(
          onTap: () => showQueueSheet(context),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
            child: Row(
              children: [
                Icon(
                  Icons.keyboard_arrow_up_rounded,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    next == null
                        ? l10n.queueTitle
                        : '${l10n.queueTitle}: $next',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The video in the cover's place.
///
/// Black behind it on purpose: a video is letterboxed more often than not, and
/// the blurred artwork showing through the bars reads as a rendering fault
/// rather than as a frame.
class _VideoStage extends StatelessWidget {
  const _VideoStage({super.key, required this.controller});

  final VideoController controller;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: Video(
          controller: controller,
          // The app draws its own transport underneath; a second set of
          // controls over the picture would be two of everything.
          controls: NoVideoControls,
          // Music, not a film: the sound has to carry on when the screen goes
          // away. Left at its default the picture pauses on backgrounding and
          // takes the song with it, which is the one thing a music player may
          // never do.
          pauseUponEnteringBackgroundMode: false,
          // The app already decides when the screen stays awake — see the
          // nightstand's idle watcher. Two owners of that decision fight.
          wakelock: false,
        ),
      );
}
