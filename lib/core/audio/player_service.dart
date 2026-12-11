import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../../data/models/playlist.dart';
import '../../data/models/search.dart';
import '../../data/models/song.dart';
import '../../data/play_history.dart';
import '../../data/audio_cache.dart';
import '../../data/device_songs.dart';
import '../../data/downloads.dart';
import '../../data/likes.dart';
import '../../data/network_status.dart';
import '../../data/resume_point.dart';
import '../../data/settings.dart';
import '../innertube/innertube_client.dart';
import '../scrobble/scrobbler.dart';
import 'cast_engine.dart';
import 'cast_server.dart';
import 'stream_proxy.dart';
import 'video_playback.dart';

/// Bridges the queue of [Song]s to the platform's native player and media
/// notification.
///
/// The queue holds tracks, not URLs, and each stream is resolved at the moment
/// it starts playing. That is deliberate: YouTube's audio URLs are signed and
/// expire within minutes, so a queue of pre-resolved URLs would rot while the
/// user listened to the first track.
class PlayerService extends BaseAudioHandler with SeekHandler {
  PlayerService(
    this._innertube,
    this._history,
    this._settings,
    this._downloads,
    this._cache,
    this._scrobbler,
    this._likes,
    this._resume,
    this._browseLabels, {
    NetworkStatus? network,
  }) : _network = network ?? NetworkStatus.assumeOnline() {
    _wirePlayerStreams();
    _settings.addListener(_applySettings);
    // The heart in the shade is drawn from playback state, so a like made
    // anywhere else has to republish it.
    _likes.addListener(_publishState);
    _applySettings();
    unawaited(_restoreEqualizer());
  }

  final InnertubeClient _innertube;
  final PlayHistory _history;
  final Settings _settings;
  final Downloads _downloads;
  final AudioCache _cache;
  final Scrobbler _scrobbler;
  final Likes _likes;
  final ResumePoint _resume;

  /// Tells a track YouTube refused from a track that could not be asked for.
  /// The first is stepped over; the second is waited out, because skipping it
  /// would only burn the rest of the queue against the same dead network.
  final NetworkStatus _network;

  static const _likeAction = 'like';
  static const _shuffleAction = 'shuffle';
  static const _repeatAction = 'repeat';
  static const _radioAction = 'radio';

  /// How many refused tracks in a row the queue steps over before giving up.
  static const _refusalsBeforeGivingUp = 5;

  /// Names for what a car shows. Passed in rather than looked up, because this
  /// class runs without a widget tree and the translations live in one.
  final ({
    String likes,
    String playlists,
    String albums,
    String artists,
    String downloads,
    String history,
    String shuffle,
    String repeat,
    String radio,
  }) _browseLabels;

  /// Whether this platform has the effects at all.
  ///
  /// They are Android's own, and just_audio activates every effect in the
  /// pipeline regardless of platform — it filters which ones it *sends* on
  /// load, but not which ones it activates. Carried onto macOS they make
  /// `MissingPluginException` out of every `setAudioSource`, which `_playIndex`
  /// reads as a track YouTube refused: the queue steps over the whole list in
  /// silence, one skip per track. Measured on macOS, invisible on Android.
  static final bool supportsEqualizer = Platform.isAndroid;

  /// Whether caching a stream while it plays works here.
  ///
  /// `LockCachingAudioSource` hands the audio to the platform through
  /// just_audio's own stream source, and AVFoundation cannot open what comes
  /// out: every track dies with `AVErrorFileFormatNotRecognized` (-11828) even
  /// when the format is the mp4 it asked for. Measured on macOS by turning this
  /// one thing off — with it off the same track plays. Elsewhere the audio
  /// still goes through [StreamProxy]; it just is not written to disk on the
  /// way past.
  static final bool supportsStreamCaching = Platform.isAndroid;

  /// Effects sit in the pipeline whether or not they are switched on: Android
  /// attaches them when the audio session opens, so one added later would not
  /// take hold until the next track.
  final AndroidEqualizer? _equalizer =
      supportsEqualizer ? AndroidEqualizer() : null;
  final AndroidLoudnessEnhancer? _loudness =
      supportsEqualizer ? AndroidLoudnessEnhancer() : null;

  late final _player = AudioPlayer(
    audioPipeline: AudioPipeline(
      androidAudioEffects: [?_loudness, ?_equalizer],
    ),
  );
  final _proxy = StreamProxy();
  final _video = VideoPlayback();

  /// The speaker across the room, when a Cast session is open. While it is,
  /// it is the engine: the phone plays nothing and only serves the bytes.
  final _cast = CastEngine.instance;
  final _castServer = CastServer();

  /// Moves the bar between the receiver's half-second progress reports.
  Timer? _castTicker;

  /// How long a paused session keeps the phone awake. The receiver resuming
  /// with its buffer empty needs this phone to answer, so a short pause keeps
  /// the locks; a session left paused for the evening should not hold the
  /// CPU and a high-performance Wi-Fi lock all night. Resuming after this
  /// takes them again as soon as the receiver reports it is playing.
  static const _castIdleGrace = Duration(minutes: 5);
  Timer? _castIdleTimer;
  bool _castLocked = false;

  /// Whether the sound is coming out of a Cast receiver right now.
  bool get casting => _cast.connected;

  /// The picture engine, for the widget that draws it. Only ever open while
  /// [showingVideo]; the rest of the time it holds no decoder at all.
  VideoPlayback get video => _video;

  /// The video formats the current track came with, best first, and the audio
  /// stream they belong beside. Both from one answer: the URLs are minted for
  /// one client and expire together, so pairing them across two resolutions
  /// would be pairing two different identities.
  List<VideoStream> _videoStreams = const [];

  /// The sound that belongs beside [_videoStreams].
  ///
  /// Usually the same stream that is already playing, since both halves came
  /// from one answer. Not so when the picture was *found* rather than served:
  /// a counterpart is a different upload with its own audio, and pairing this
  /// track's sound with that track's picture would be two different edits
  /// pretending to be one.
  AudioStream? _videoAudio;

  /// Whether the listener asked for the picture, as opposed to whether one is
  /// on screen right now. Kept across tracks so skipping to the next song does
  /// not silently drop back to audio, and consulted again on every track
  /// because most of them have nothing to show.
  bool _videoWanted = false;

  /// Whether a picture is ready to show for the track playing right now.
  bool get hasVideo => _videoStreams.isNotEmpty && _videoAudio != null;

  /// Whether a counterpart is being looked for. The button spins on this: the
  /// search is a handful of round trips and happens with someone waiting.
  final searchingVideo = ValueNotifier<bool>(false);

  /// Whether the picture is what is sounding right now. This is the flag that
  /// decides which engine the media session is describing.
  bool get showingVideo => _video.isOpen;

  /// Nothing taller is worth fetching: no phone screen resolves it, a car
  /// dashboard resolves less, and the bytes are paid for either way.
  static const _maxVideoHeight = 720;

  /// Null where the platform has no equalizer; the settings screen offers the
  /// bands only where there is something behind them.
  AndroidEqualizer? get equalizer => _equalizer;

  /// The queue in the order it will play, which is what the queue screen shows
  /// and what shuffling rearranges.
  List<Song> _songs = const [];

  /// The same tracks in the order they arrived, kept only so that turning
  /// shuffle off puts the album back the way its maker intended.
  List<Song> _unshuffled = const [];

  int _index = 0;

  /// Bumped every time the queue is replaced. Reading the rest of a shuffled
  /// collection happens behind the music, and a page that lands after the
  /// listener has moved on belongs to a queue that no longer exists.
  int _generation = 0;

  /// Bumped by every [_playIndex], so a load that finishes — or a wait for the
  /// network that ends — after the listener has moved on knows it is stale.
  int _ticket = 0;

  /// True while the current track is waiting for the network to come back.
  /// Read by the interface, which says so instead of showing a frozen bar.
  final waitingForNetwork = ValueNotifier<bool>(false);

  /// Completed to abandon a wait for the network: pause and stop mean "not
  /// now", and the music must not start on its own when the signal returns.
  Completer<void>? _abandonWait;

  /// How many tracks past the current one are fetched to disk ahead of time.
  /// Two, so a short track followed by a tunnel still finds its successor.
  static const _prefetchDepth = 2;

  /// How far into a track the prefetch starts: late enough not to compete
  /// with the current track's own first windows.
  static const _prefetchDelay = Duration(seconds: 15);

  Timer? _prefetchTimer;
  bool _prefetching = false;

  /// Tracks on disk only because they were fetched ahead while the cache is
  /// switched off. They are deleted once they fall out of the window, so the
  /// setting still means what it says.
  final _prefetchedOnly = <String>{};

  /// The stream a track served from disk was resolved to afterwards, so its
  /// listen can still be reported to the account.
  ({String videoId, AudioStream stream})? _lateReport;

  /// CPU and Wi-Fi locks for local playback, held while playing, waiting for
  /// the network or fetching ahead, and released a while after all three stop.
  /// just_audio leaves ExoPlayer's wake mode off, so without these the radio
  /// may doze between the proxy's windows with the screen off.
  bool _playbackLocked = false;
  Timer? _playbackIdleTimer;
  static const _playbackIdleGrace = Duration(minutes: 1);

  AudioServiceRepeatMode _repeat = AudioServiceRepeatMode.none;
  bool _shuffled = false;

  /// Whether a finished queue reaches for YouTube's radio instead of stopping.
  /// On by default: someone who pressed play on one song usually meant "play
  /// music", and the queue running dry is not a decision they made.
  bool get autoplay => _settings.autoplay;

  /// When the music will stop by itself, if it will. Exposed as a notifier so
  /// the interface can count down without polling the player.
  final sleepAt = ValueNotifier<DateTime?>(null);
  Timer? _sleep;

  /// Stops the music after [after], or cancels a pending stop when null.
  void sleepAfter(Duration? after) {
    _sleep?.cancel();
    if (after == null) {
      _sleep = null;
      sleepAt.value = null;
      return;
    }
    sleepAt.value = DateTime.now().add(after);
    _sleep = Timer(after, () {
      sleepAt.value = null;
      // Paused rather than stopped: someone who fell asleep to an album should
      // find it where they left it, not back at the start of nothing.
      pause();
    });
  }

  /// Puts the saved band gains back.
  ///
  /// Deliberately without a timeout: the equalizer's parameters only exist once
  /// Android has opened an audio session, so this waits — possibly for minutes,
  /// until the first track plays — and then applies them.
  Future<void> _restoreEqualizer() async {
    final equalizer = _equalizer;
    if (equalizer == null) return;
    final gains = _settings.bandGains;
    if (gains.isEmpty) return;
    final parameters = await equalizer.parameters;
    for (var i = 0; i < parameters.bands.length && i < gains.length; i++) {
      await parameters.bands[i].setGain(gains[i]);
    }
  }

  void _applySettings() {
    _player.setSpeed(_settings.speed);
    _player.setSkipSilenceEnabled(_settings.skipSilence);
    _loudness?.setEnabled(_settings.normalizeVolume);
    // A few decibels: enough to lift a quiet master to meet a loud one, not so
    // much that anything clips.
    _loudness?.setTargetGain(_settings.normalizeVolume ? 0.5 : 0);
    _equalizer?.setEnabled(_settings.equalizerEnabled);
  }

  int _savedAt = -1;

  /// Volume the fade is working towards, so a fade-out in progress is not
  /// undone by the stream's next tick.
  double _fadeTarget = 1;

  /// Raises the volume from silence over the configured seconds.
  Future<void> _fadeIn() async {
    final seconds = _settings.fadeSeconds;
    if (seconds <= 0) {
      await _player.setVolume(1);
      return;
    }
    _fadeTarget = 1;
    await _player.setVolume(0);
    const step = Duration(milliseconds: 100);
    final steps = seconds * 1000 ~/ step.inMilliseconds;
    for (var i = 1; i <= steps; i++) {
      await Future<void>.delayed(step);
      if (_fadeTarget != 1) return; // A new track took over mid-fade.
      await _player.setVolume(i / steps);
    }
  }

  void _fadeOutNearTheEnd(Duration position) {
    if (!_player.playing) return;

    final seconds = _settings.fadeSeconds;
    final total = _player.duration;
    final left = total == null ? null : total - position;

    if (seconds <= 0 || left == null || left > Duration(seconds: seconds)) {
      // Not in the fade-out: either there is no fade at all, or the playhead is
      // comfortably inside the track. A fade-out that had already started has
      // to be undone right here — seeking back from the last seconds of a track
      // is the ordinary way to arrive — because the only thing that ever raises
      // the volume again is [_fadeIn], and that runs when the *next* track
      // starts. Without this the rest of the track plays under a volume meant
      // for its final second: the bar moves, the counter runs, nothing is
      // heard.
      _undoFadeOut();
      return;
    }

    final ratio = (left.inMilliseconds / (seconds * 1000)).clamp(0.0, 1.0);
    _fadeTarget = ratio;
    _player.setVolume(ratio);
  }

  /// Returns the volume a fade-out took away. A no-op when no fade-out is in
  /// force, so it never fights the fade-in on its way up.
  void _undoFadeOut() {
    if (_fadeTarget == 1) return;
    _fadeTarget = 1;
    _player.setVolume(1);
  }

  /// Where a restored track should start, until the first play consumes it.
  ///
  /// Nothing is fetched to restore a queue: reopening the app costs no network
  /// and no battery, and the stream is only resolved when someone actually
  /// presses play — at which point it opens at the second it was left on.
  Duration? _pending;

  /// Whether the player currently holds audio for [_index]. False after a
  /// restore, which is how play() knows it has to load before it can start.
  bool _loaded = false;

  /// Pending confirmation that the current track was really listened to.
  /// Cancelled whenever the track changes, so skipping past something never
  /// counts as having been heard.
  Timer? _watchtime;

  Song? get currentSong =>
      _index >= 0 && _index < _songs.length ? _songs[_index] : null;

  List<Song> get songs => _songs;
  int get currentIndex => _index;

  AudioPlayer get player => _player;

  /// The position to put on screen: the player's own once audio is loaded, and
  /// the remembered one before that. A restored track shows where it will
  /// resume from, rather than sitting at zero until someone presses play.
  ///
  /// Only while there is a length to go with it. The two labels either side of
  /// the bar answer the same question, so a remembered position beside a length
  /// nobody knows reads as 1:13 of 0:00 — two answers, one of them wrong.
  /// One tick per movement of whichever engine is playing.
  ///
  /// Merged here rather than at each listener because the interface should not
  /// have to know there are two engines: it asks for the position and gets the
  /// position, whether the sound is coming from `just_audio` or from libmpv.
  final _ticks = StreamController<Duration>.broadcast();

  Stream<Duration> get shownPosition => _ticks.stream.map((position) {
        if (_loaded) return position;
        if (shownDuration == null) return Duration.zero;
        return _pending ?? Duration.zero;
      });

  /// Likewise for the length: known from the listing before the stream opens.
  Duration? get shownDuration =>
      (casting
          ? _cast.duration
          : showingVideo
              ? _video.duration
              : _player.duration) ??
      currentSong?.duration;

  /// Where the sound is coming from right now.
  ///
  /// Two engines, one at a time: `just_audio` for the ordinary case, libmpv
  /// while a video is on screen. Everything the media session publishes reads
  /// through these rather than off a player directly, so the notification, the
  /// lock screen and the car keep describing whichever one is actually making
  /// noise.
  Duration get _enginePosition =>
      casting ? _cast.livePosition : _localPosition;
  bool get _enginePlaying => casting ? _cast.playing : _localPlaying;

  /// The phone's own engines, which is what a Cast session takes over from.
  Duration get _localPosition =>
      showingVideo ? _video.position : _player.position;
  bool get _localPlaying => showingVideo ? _video.playing : _player.playing;

  void _wirePlayerStreams() {
    _player.positionStream.listen((position) {
      if (!showingVideo && !casting && !_ticks.isClosed) _ticks.add(position);
    });
    _wireCast();
    _video.stateChanges.listen((_) {
      if (!_ticks.isClosed) _ticks.add(_enginePosition);
      // libmpv has no `playbackEventStream` of its own to drive the session, so
      // every move it makes is republished here by hand.
      if (showingVideo) _publishState();
    });

    // The picture running out is the same event as the audio running out: the
    // queue lives here and decides what follows.
    _video.completions.listen((_) {
      if (!showingVideo) return;
      if (_repeat == AudioServiceRepeatMode.one) {
        unawaited(_playIndex(_index));
      } else {
        unawaited(_advance());
      }
    });

    _player.playbackEventStream.listen(
      (event) => playbackState.add(_transformState()),
      onError: (Object error, StackTrace stack) =>
          playbackState.add(playbackState.value.copyWith(
        processingState: AudioProcessingState.error,
        playing: false,
      )),
    );

    // Where the music is, written down every few seconds and whenever it
    // starts or stops. Every few rather than every tick: this is a file, and
    // losing at most five seconds of position is not worth the writes.
    _player.positionStream.listen((position) {
      final second = position.inSeconds;
      if (second == _savedAt || second % 5 != 0) return;
      _savedAt = second;
      unawaited(_saveResumePoint());
    });
    _player.playingStream.listen((_) {
      unawaited(_saveResumePoint());
      _syncPlaybackLocks();
    });

    // Fading out is driven by position rather than by a timer: seeking, pausing
    // and speed changes all move the end of a track around, and a timer set
    // when it started would be wrong by then.
    _player.positionStream.listen(_fadeOutNearTheEnd);

    // just_audio reports completion of the single loaded track; advancing the
    // queue is this class's job because the queue lives here, not in the player.
    _player.processingStateStream.listen((state) {
      if (state != ProcessingState.completed) return;
      if (_repeat == AudioServiceRepeatMode.one) {
        unawaited(_playIndex(_index));
      } else {
        unawaited(_advance());
      }
    });
  }

  PlaybackState _transformState() {
    final song = currentSong;
    final liked = song != null && _likes.isLiked(song.videoId);
    // Waiting for the network is still playing as far as the session is
    // concerned: shown paused, Android takes the service out of the
    // foreground and an aggressive battery manager kills it before the signal
    // is back.
    final waiting = waitingForNetwork.value && !casting;
    final playing = _enginePlaying || waiting;

    return PlaybackState(
      controls: [
        MediaControl.skipToPrevious,
        if (playing) MediaControl.pause else MediaControl.play,
        MediaControl.skipToNext,
        // Liking from the shade, where half of it happens. No stop button: the
        // system already offers a way out of a media notification, and the one
        // audio_service draws is a bare white square.
        //
        // These are custom actions rather than notification buttons, so they
        // reach Android Auto's control row without crowding the phone's shade.
        // Every icon named here must survive the release shrinker — see
        // res/raw/keep.xml, and the test that keeps the two in step.
        if (_likes.canLike)
          MediaControl.custom(
            androidIcon: liked
                ? 'drawable/ic_favorite_filled'
                : 'drawable/ic_favorite',
            label: 'Like',
            name: _likeAction,
          ),
        MediaControl.custom(
          androidIcon: 'drawable/ic_auto_shuffle',
          label: _browseLabels.shuffle,
          name: _shuffleAction,
        ),
        MediaControl.custom(
          androidIcon: _repeat == AudioServiceRepeatMode.one
              ? 'drawable/ic_auto_repeat_one'
              : 'drawable/ic_auto_repeat',
          label: _browseLabels.repeat,
          name: _repeatAction,
        ),
        MediaControl.custom(
          androidIcon: 'drawable/ic_auto_radio',
          label: _browseLabels.radio,
          name: _radioAction,
        ),
      ],
      systemActions: const {MediaAction.seek},
      androidCompactActionIndices: const [0, 1, 2],
      processingState: waiting
          ? AudioProcessingState.buffering
          : casting
          ? switch (_cast.state) {
              CastPlayerState.loading => AudioProcessingState.loading,
              CastPlayerState.buffering => AudioProcessingState.buffering,
              // Idle between tracks is not the end of the session: the queue
              // is about to load the next one, and an idle state here would
              // take the notification down in the gap.
              CastPlayerState.idle => _loaded
                  ? AudioProcessingState.ready
                  : AudioProcessingState.idle,
              _ => AudioProcessingState.ready,
            }
          : showingVideo
          ? (_video.buffering
              ? AudioProcessingState.buffering
              : AudioProcessingState.ready)
          : switch (_player.processingState) {
              ProcessingState.idle => AudioProcessingState.idle,
              ProcessingState.loading => AudioProcessingState.loading,
              ProcessingState.buffering => AudioProcessingState.buffering,
              ProcessingState.ready => AudioProcessingState.ready,
              ProcessingState.completed => AudioProcessingState.completed,
            },
      playing: playing,
      updatePosition: _enginePosition,
      // Never behind the playhead. libmpv's cache figure is whatever its
      // demuxer last reported and it comes back smaller than the position
      // often enough — measured at 0:25 against a playhead at 1:28 — that
      // taken literally it draws a buffer bar trailing the music, which reads
      // as a stall that is not happening.
      bufferedPosition: casting
          ? _cast.livePosition
          : showingVideo
          ? (_video.buffered > _video.position
              ? _video.buffered
              : _video.position)
          : _player.bufferedPosition,
      speed: _player.speed,
      queueIndex: _index,
      repeatMode: _repeat,
      shuffleMode: _shuffled
          ? AudioServiceShuffleMode.all
          : AudioServiceShuffleMode.none,
    );
  }

  MediaItem _toMediaItem(Song song) => MediaItem(
        id: song.videoId,
        title: song.title,
        // The performer when the row named one; the whole metadata line only
        // as a fallback, since a notification reading "Song • 5.3M plays" says
        // nothing about who is playing.
        artist: song.artist ??
            (song.subtitle.isEmpty ? 'YouTube Music' : song.subtitle),
        duration: song.duration,
        artUri: song.highResThumbnailUrl == null
            ? null
            : Uri.parse(song.highResThumbnailUrl!),
      );

  /// Puts back what was playing when the app last closed, paused and at the
  /// second it stopped on. The queue and the modes come back with it.
  Future<void> restore() async {
    if (_resume.isEmpty) return;

    _generation++;
    _songs = List.of(_resume.songs);
    _unshuffled = List.of(_resume.songs);
    _index = _resume.index;
    _shuffled = _resume.shuffled;
    _repeat = AudioServiceRepeatMode.values[
        _resume.repeatMode.clamp(0, AudioServiceRepeatMode.values.length - 1)];
    _pending = _resume.position;
    _loaded = false;

    _publishQueue();
    mediaItem.add(_toMediaItem(_songs[_index]));
    playbackState.add(playbackState.value.copyWith(
      processingState: AudioProcessingState.ready,
      playing: false,
      updatePosition: _resume.position,
      queueIndex: _index,
      repeatMode: _repeat,
      shuffleMode: _shuffled
          ? AudioServiceShuffleMode.all
          : AudioServiceShuffleMode.none,
    ));
  }

  /// Writes down where the music is, so the next launch — or the next car —
  /// can pick it up. Cheap enough to call on every change worth remembering.
  Future<void> _saveResumePoint() async {
    if (_songs.isEmpty) return;
    await _resume.save(
      songs: _songs,
      index: _index,
      position: _loaded ? _enginePosition : (_pending ?? Duration.zero),
      shuffled: _shuffled,
      repeatMode: _repeat.index,
    );
  }

  /// Replaces the queue and starts playing.
  ///
  /// [startIndex] is the track the listener pointed at, when they pointed at
  /// one: a row tapped in a list means "play this one", shuffled or not. Null
  /// means they did not point at anything — the shuffle button on a playlist
  /// hands over the list and no opinion about where in it to begin — and
  /// shuffled, that difference is the whole point: with an opinion the queue
  /// opens where it was asked to, without one the shuffle decides. Pinning
  /// track one either way is how shuffling a playlist kept starting on the same
  /// song.
  Future<void> setQueue(
    List<Song> songs, {
    int? startIndex,
    List<Song>? inOrder,
  }) async {
    _generation++;
    _songs = List.of(songs);

    // [inOrder] says [songs] arrived already in the order it should play — the
    // server's own shuffle — and carries the order to go back to when shuffle
    // is turned off. It is what the screen holds, which can be less than what
    // the shuffle drew, so anything the list does not know is kept on the end
    // rather than dropped: restoring the order must not shorten the queue.
    _unshuffled = inOrder == null
        ? List.of(songs)
        : [
            ...inOrder,
            for (final song in songs)
              if (!inOrder.contains(song)) song,
          ];

    var start = startIndex ?? 0;
    if (inOrder == null && _shuffled && _songs.isNotEmpty) {
      final asked = startIndex != null && start >= 0 && start < _songs.length
          ? _songs[start]
          : null;
      _songs = List.of(_songs)..shuffle();
      start = asked == null ? 0 : _songs.indexOf(asked);
    }

    _publishQueue();
    if (!await _playIndex(start)) await _advance();
  }

  /// Puts a track right after the one playing, for "play next".
  Future<void> playNext(Song song) async {
    if (_songs.isEmpty) return setQueue([song]);
    _insert(song, _index + 1);
  }

  /// Puts a track at the end of the queue.
  Future<void> addToQueue(Song song) async {
    if (_songs.isEmpty) return setQueue([song]);
    _insert(song, _songs.length);
  }

  void _insert(Song song, int at) {
    // A track already queued moves rather than doubling: two identical rows in
    // a queue are never what someone meant.
    final existing = _songs.indexOf(song);
    if (existing >= 0) {
      if (existing == _index) return;
      _songs.removeAt(existing);
      if (existing < _index) _index--;
      if (existing < at) at--;
    }
    _songs.insert(at.clamp(0, _songs.length), song);
    if (!_unshuffled.contains(song)) _unshuffled.add(song);
    _publishQueue();
  }

  /// Moves a track within the queue, as dragging a row does. [to] is the
  /// destination once the track has been lifted out.
  Future<void> moveQueueItem(int from, int to) async {
    if (from < 0 || from >= _songs.length) return;
    final playing = currentSong;
    final song = _songs.removeAt(from);
    _songs.insert(to.clamp(0, _songs.length), song);

    // The track that is playing keeps playing wherever it ends up, so the
    // index follows the song rather than the position.
    if (playing != null) _index = _songs.indexOf(playing);
    _publishQueue();
  }

  /// Drops a track from the queue. Removing what is playing moves on to the
  /// next one, which is the only reading of the gesture that makes sense.
  @override
  Future<void> removeQueueItemAt(int index) async {
    if (index < 0 || index >= _songs.length) return;
    final song = _songs.removeAt(index);
    _unshuffled.remove(song);

    if (_songs.isEmpty) {
      _publishQueue();
      await stop();
      return;
    }
    if (index < _index) {
      _index--;
      _publishQueue();
    } else if (index == _index) {
      _index = index.clamp(0, _songs.length - 1);
      _publishQueue();
      await _playIndex(_index);
    } else {
      _publishQueue();
    }
  }

  @override
  Future<void> setRepeatMode(AudioServiceRepeatMode repeatMode) async {
    _repeat = repeatMode;
    playbackState.add(playbackState.value.copyWith(repeatMode: repeatMode));
  }

  @override
  Future<void> setShuffleMode(AudioServiceShuffleMode shuffleMode) async {
    _shuffled = shuffleMode != AudioServiceShuffleMode.none;
    if (_shuffled) {
      _shuffleAround(_index);
    } else {
      // Back to the arrival order, with the current track still current.
      final playing = currentSong;
      _songs = _unshuffled.where(_songs.contains).toList();
      _index = playing == null ? 0 : _songs.indexOf(playing).clamp(0, _songs.length - 1);
    }
    _publishQueue();
    playbackState.add(playbackState.value.copyWith(shuffleMode: shuffleMode));
  }

  /// Shuffles what is still to come, without stopping the music.
  ///
  /// The track at [around] stays where it is and everything after it is
  /// reordered. Shuffling the whole queue instead — which is what this used to
  /// do — dropped the playing track at a random place and turned everything
  /// that landed above it into the part of the pass already gone by: a switch
  /// flicked on the second track of a hundred played, on average, fifty of
  /// them. Nobody reading "shuffle" means "and skip half of it".
  ///
  /// This is not the shuffle a playlist's own button runs. That one arrives
  /// through [setQueue] with no track asked for, and the whole list is fair
  /// game there — which is what keeps it from opening on track one every time.
  void _shuffleAround(int around) {
    if (_songs.isEmpty) return;
    final at = around.clamp(0, _songs.length - 1);
    final ahead = _songs.sublist(at + 1)..shuffle();
    _songs = [..._songs.sublist(0, at + 1), ...ahead];
    _index = at;
  }

  /// Adds tracks to the order that turning shuffle off goes back to, once each.
  ///
  /// The two lists do not hold the same tracks while a shuffle is running: the
  /// order is what the screen listed, and the queue is what the shuffle drew,
  /// which reaches past it. So a page arriving with something new to the queue
  /// is not news to the order, and adding it blind put it in twice — measured
  /// on a 124-track playlist, turning shuffle off gave a queue of 180.
  void _rememberOrder(Iterable<Song> songs) {
    for (final song in songs) {
      if (!_unshuffled.contains(song)) _unshuffled.add(song);
    }
  }

  /// Republishes the state from the player as it is right now.
  ///
  /// For the moments the player itself has no event to offer — a like taken
  /// elsewhere, a track that never loaded — where the media session would
  /// otherwise keep describing the situation before it.
  void _publishState() => playbackState.add(_transformState());

  /// Writes the measured length back onto the track everywhere it is held.
  ///
  /// The listing is not an authority on how long anything is, and for a video
  /// or a mix it does not say at all. Until this, the answer lived only in the
  /// media item of the track playing right now, so closing the app threw it
  /// away: the resume point serialises the queue, and the queue still held the
  /// track as it was listed. The next launch then had a position to show and no
  /// length to show it against.
  void _rememberDuration(Song song, Duration duration) {
    if (song.duration == duration) return;
    final measured = song.withDuration(duration);

    // Both lists: the shuffled order is what plays, and the unshuffled one is
    // what a queue put back in order is rebuilt from.
    for (final list in [_songs, _unshuffled]) {
      final at = list.indexWhere((each) => each.videoId == song.videoId);
      if (at >= 0) list[at] = measured;
    }
    _publishQueue();
  }

  void _publishQueue() {
    queue.add(_songs.map(_toMediaItem).toList());
    playbackState.add(playbackState.value.copyWith(queueIndex: _index));
  }

  /// Loads [index] and starts it, answering whether the track could be played
  /// at all.
  ///
  /// A refusal is an ordinary outcome rather than an error to throw past the
  /// caller: YouTube does not serve every track to every client, and the
  /// caller here is usually the end of the previous song — it has to be told
  /// "not this one" so it can decide what plays instead. Thrown, the refusal
  /// became an unhandled async error and the music simply stopped at the tail
  /// of the track that had just finished.
  ///
  /// Answers false only when YouTube refused the track. A track that could not
  /// be fetched because the network is gone is waited for and retried — that
  /// is what stopped a queue from burning through every remaining track in
  /// seconds the moment a phone lost signal, and then sitting silent. A call
  /// overtaken by a newer one answers true: someone else owns the queue now.
  Future<bool> _playIndex(int index, {Duration? from}) async {
    final ticket = ++_ticket;
    _watchtime?.cancel();
    _prefetchTimer?.cancel();
    _lateReport = null;
    _endWait();
    if (index < 0 || index >= _songs.length) {
      await stop();
      return false;
    }
    _index = index;
    final song = _songs[index];
    mediaItem.add(_toMediaItem(song));
    _forgetPrefetched();

    if (casting) return _castIndex(song, from: from);

    AudioStream? stream;
    while (true) {
      try {
        stream = await _resolve(song);
        break;
      } catch (error) {
        if (ticket != _ticket) return true;
        debugPrint('PlayerService: ${song.videoId} did not open: $error');
        if (await _network.check()) {
          // The queue will move past this one. Republish so nothing
          // downstream — the car especially — is left believing a track is
          // playing when no audio ever arrived for it.
          _loaded = false;
          _publishState();
          return false;
        }
        if (ticket != _ticket) return true;
        if (!await _waitForNetwork(ticket)) return true;
      }
    }
    if (ticket != _ticket) return true;

    _loaded = true;
    _pending = null;
    // Both halves of the same answer, so this track's own picture pairs with
    // this track's own sound.
    _videoAudio = _videoStreams.isEmpty ? null : stream;

    // The picture, when one was asked for and this track has one. Opened
    // instead of the audio engine rather than beside it: two engines sounding
    // at once is two copies of the same song.
    if (_videoWanted && hasVideo) {
      await _player.pause();
      await _video.open(
        video: _videoStreams.first,
        audio: _videoAudio!,
        from: from ?? Duration.zero,
      );
      _publishState();
      unawaited(_history.record(song));
      unawaited(_saveResumePoint());
      unawaited(_scrobbler.nowPlaying(song));
      _startWatchtime(song, stream);
      return true;
    }

    // A picture left over from the previous track: this one plays as audio.
    if (_video.isOpen) await _video.close();

    if (from != null && from > Duration.zero) await _player.seek(from);

    // The player knows the real duration once the stream is open; the search
    // listing's value is only an estimate.
    final actual = _player.duration;
    if (actual != null) {
      mediaItem.add(_toMediaItem(song).copyWith(duration: actual));
      _rememberDuration(song, actual);
    }

    unawaited(_fadeIn());

    // Deliberately not awaited: just_audio's play() completes when playback
    // *stops*, not when it starts, so waiting on it would hold everything below
    // — and the caller — until the track ended.
    unawaited(_player.play());

    // Recorded once the stream is open rather than on tap, so a track that
    // never resolved does not appear in a history of things that played. The
    // account is told too — and confirmed a while later, once enough of the
    // track has been heard to call it a listen.
    unawaited(_history.record(song));
    unawaited(_saveResumePoint());
    unawaited(_scrobbler.nowPlaying(song));

    _startWatchtime(song, stream);

    if (stream case final playing?) {
      unawaited(_innertube.reportPlayback(playing));
    }
    _schedulePrefetch();
    return true;
  }

  /// Holds the current track until the network is back. Answers false when
  /// the wait was abandoned — paused, stopped, or overtaken by another track.
  Future<bool> _waitForNetwork(int ticket) async {
    final abandon = _abandonWait = Completer<void>();
    waitingForNetwork.value = true;
    _loaded = false;
    // What is left of the previous track is not this one: its title has
    // already gone from the screen and the shade.
    await _player.stop();
    _publishState();
    _syncPlaybackLocks();
    await Future.any([_network.untilOnline(), abandon.future]);
    final wanted = !abandon.isCompleted && ticket == _ticket;
    if (identical(_abandonWait, abandon)) _abandonWait = null;
    if (wanted) _endWait();
    return wanted;
  }

  void _endWait() {
    final abandon = _abandonWait;
    _abandonWait = null;
    if (abandon != null && !abandon.isCompleted) abandon.complete();
    if (!waitingForNetwork.value) return;
    waitingForNetwork.value = false;
    _publishState();
    _syncPlaybackLocks();
  }

  /// Keeps the CPU and Wi-Fi up while local playback needs them; see
  /// [_playbackLocked].
  void _syncPlaybackLocks() {
    final busy = !casting &&
        (_player.playing || waitingForNetwork.value || _prefetching);
    if (busy) {
      _playbackIdleTimer?.cancel();
      _playbackIdleTimer = null;
      _setPlaybackLocks(true);
    } else if (_playbackLocked && _playbackIdleTimer == null) {
      _playbackIdleTimer = Timer(_playbackIdleGrace, () {
        _playbackIdleTimer = null;
        final stillIdle = casting ||
            !(_player.playing || waitingForNetwork.value || _prefetching);
        if (stillIdle) _setPlaybackLocks(false);
      });
    }
  }

  void _setPlaybackLocks(bool on) {
    if (_playbackLocked == on) return;
    _playbackLocked = on;
    unawaited(CastLocks.hold(on, holder: CastLocks.playbackHolder));
  }

  /// Fetches the next tracks to disk a little after this one starts, so moving
  /// on needs no network at all. This is what a phone that cuts the app's data
  /// with the screen off — and every tunnel — actually needs: the moment one
  /// track ends is the worst moment to have to ask YouTube for the next.
  void _schedulePrefetch() {
    _prefetchTimer?.cancel();
    if (!supportsStreamCaching || casting) return;
    _prefetchTimer = Timer(_prefetchDelay, () => unawaited(_prefetchAhead()));
  }

  Future<void> _prefetchAhead() async {
    if (_prefetching || casting) return;
    _prefetching = true;
    _syncPlaybackLocks();
    try {
      for (var step = 1; step <= _prefetchDepth; step++) {
        // Only what is already queued. Asking for the radio early would put
        // its tracks ahead of anything the listener adds in the meantime, and
        // a queue coming round on repeat is reshuffled at the wrap.
        final at = _index + step;
        if (at >= _songs.length) return;
        if (!await _prefetch(_songs[at])) return;
      }
    } finally {
      _prefetching = false;
      _syncPlaybackLocks();
    }
  }

  /// Writes [song]'s audio to its cache file. Answers false when it could
  /// not, which ends the run: the next one would fail for the same reason.
  Future<bool> _prefetch(Song song) async {
    if (DeviceSongs.isLocal(song.videoId) || _downloads.has(song.videoId)) {
      return true;
    }
    final file = _cache.fileFor(song.videoId);
    if (file.existsSync()) return true;
    // Not `.part`: that is the name LockCachingAudioSource writes under, and
    // the same track may be streaming into it right now.
    final partial = File('${file.path}.ahead');
    final client = HttpClient();
    try {
      final stream = await _innertube.resolveStream(song.videoId);
      await _proxy.start();
      final request = await client.getUrl(
        _proxy.wrap(stream.url, userAgent: stream.userAgent),
      );
      final response = await request.close();
      if (response.statusCode >= 400) {
        throw HttpException('${response.statusCode}', uri: Uri.tryParse(stream.url));
      }
      var written = 0;
      final sink = partial.openWrite();
      try {
        await response.forEach((chunk) {
          sink.add(chunk);
          written += chunk.length;
        });
      } finally {
        await sink.close();
      }
      // A relay that ends early still ends cleanly; a short file renamed into
      // place would be served as the whole track for as long as it lives.
      final expected = response.contentLength;
      if (expected > 0 && written != expected) {
        throw HttpException('short read: $written of $expected', uri: Uri.tryParse(stream.url));
      }
      if (file.existsSync()) {
        await partial.delete();
      } else {
        await partial.rename(file.path);
        if (_settings.cacheEnabled) {
          unawaited(_cache.prune(_settings.cacheLimitMb * 1024 * 1024));
        } else {
          _prefetchedOnly.add(song.videoId);
        }
      }
      return true;
    } catch (error) {
      debugPrint('PlayerService: prefetch of ${song.videoId} failed: $error');
      if (partial.existsSync()) await partial.delete();
      return false;
    } finally {
      client.close();
    }
  }

  /// Deletes what was fetched ahead with the cache off once it is no longer
  /// the current track or one of the next few.
  void _forgetPrefetched() {
    if (_prefetchedOnly.isEmpty) return;
    if (_settings.cacheEnabled) {
      _prefetchedOnly.clear();
      return;
    }
    final keep = {
      for (var i = _index; i <= _index + _prefetchDepth && i < _songs.length; i++)
        _songs[i].videoId,
    };
    for (final id in _prefetchedOnly.toList()) {
      if (keep.contains(id)) continue;
      _prefetchedOnly.remove(id);
      final file = _cache.fileFor(id);
      if (file.existsSync()) unawaited(file.delete());
    }
  }

  /// Resolves a track that is playing from disk, only to report the listen.
  /// The audio does not wait for it and a failure costs nothing but the
  /// report.
  Future<void> _reportFromDisk(Song song) async {
    try {
      final stream = await _innertube.resolveStream(song.videoId);
      if (currentSong != song) return;
      _lateReport = (videoId: song.videoId, stream: stream);
      await _innertube.reportPlayback(stream);
    } catch (_) {}
  }

  void _wireCast() {
    if (!CastEngine.supported) return;
    _cast.changes.listen((_) {
      if (!casting) return;
      if (!_ticks.isClosed) _ticks.add(_cast.livePosition);
      // The receiver knows the real length once it has opened the stream.
      final length = _cast.duration;
      final item = mediaItem.value;
      if (length != null && item != null && item.duration != length) {
        mediaItem.add(item.copyWith(duration: length));
      }
      _publishState();
      _syncCastLocks();
    });
    _cast.finished.listen((_) {
      if (!casting) return;
      if (_repeat == AudioServiceRepeatMode.one) {
        unawaited(_playIndex(_index));
      } else {
        unawaited(_advance());
      }
    });
    // A format the receiver cannot open is the same event as a track YouTube
    // refuses: step over it rather than sit in silence.
    _cast.failed.listen((_) {
      if (casting) unawaited(_advance());
    });
    _cast.sessions.listen((open) => unawaited(_onCastSession(open)));
    // "Hey Google, next song" on the speaker: the receiver claims the queue
    // commands so the Assistant keeps the request, then hands it back here.
    _cast.commands.listen((command) {
      if (!casting) return;
      unawaited(switch (command) {
        CastRemoteCommand.next => skipToNext(),
        CastRemoteCommand.previous => skipToPrevious(),
      });
    });
    _cast.volume.addListener(_publishVolume);
  }

  /// Steps of the speaker's volume as the phone's keys see it. Cast devices
  /// take any level from 0 to 1; twenty steps is what Android's own Cast
  /// volume dialog offers, and a press should feel the same as there.
  static const _castVolumeSteps = 20;

  /// While casting the media session is a remote one, so the phone's volume
  /// keys move the speaker rather than the phone's silent music stream.
  /// Without this they turned the phone down and the Nest never heard.
  void _publishVolume() {
    final level = _cast.volume.value;
    final AndroidPlaybackInfo info = casting && level != null
        ? RemoteAndroidPlaybackInfo(
            volumeControlType: AndroidVolumeControlType.absolute,
            maxVolume: _castVolumeSteps,
            volume: (level * _castVolumeSteps).round(),
          )
        : LocalAndroidPlaybackInfo();
    if (androidPlaybackInfo.valueOrNull == info) return;
    androidPlaybackInfo.add(info);
  }

  @override
  Future<void> androidSetRemoteVolume(int volumeIndex) async {
    if (!casting) return;
    await _cast.setVolume(volumeIndex / _castVolumeSteps);
  }

  @override
  Future<void> androidAdjustRemoteVolume(
    AndroidVolumeDirection direction,
  ) async {
    final level = _cast.volume.value;
    if (!casting || level == null) return;
    final step = (level * _castVolumeSteps).round() + direction.index;
    await _cast.setVolume(step / _castVolumeSteps);
  }

  /// Hands the track across when a session opens or closes.
  ///
  /// Opening carries on from the second the phone had reached, playing or
  /// paused as it was. Closing comes back to the phone **paused** at the
  /// second the receiver reached: the speaker going quiet is the listener's
  /// doing, and the phone bursting into sound in their pocket is not what
  /// they asked for.
  Future<void> _onCastSession(bool open) async {
    _castTicker?.cancel();
    _castTicker = null;
    // Held from the start of the session, before the first track loads: the
    // receiver's first request for it comes right after.
    _castIdleTimer?.cancel();
    _castIdleTimer = null;
    unawaited(CastLocks.session(open));
    _setCastLocks(open);
    _publishVolume();
    // Starts the grace period right away: a session opened over a restored
    // queue loads nothing, so no status change would ever come to start it.
    if (open) _syncCastLocks();

    if (open) {
      _castTicker = Timer.periodic(const Duration(milliseconds: 250), (_) {
        if (casting && _cast.playing && !_ticks.isClosed) {
          _ticks.add(_cast.livePosition);
        }
      });
      final song = currentSong;
      if (song == null) return;
      final at = _loaded ? _localPosition : (_pending ?? Duration.zero);
      final wasPlaying = _loaded && _localPlaying;
      if (!_loaded) {
        // Nothing loaded yet (a restored queue): leave it for the first press
        // of play, which now goes to the receiver.
        _publishState();
        return;
      }
      if (!await _castIndex(song, from: at, autoplay: wasPlaying)) {
        await _advance();
      }
      return;
    }

    final at = _cast.lastPosition;
    _watchtime?.cancel();
    await _player.stop();
    _loaded = false;
    _pending = at;
    playbackState.add(_transformState().copyWith(
      processingState: AudioProcessingState.ready,
      playing: false,
      updatePosition: at,
    ));
    if (!_ticks.isClosed) _ticks.add(at);
    unawaited(_saveResumePoint());
    unawaited(_castServer.stop());
  }

  /// Keeps the locks while the receiver plays or loads, and lets them go
  /// [_castIdleGrace] after it stops.
  void _syncCastLocks() {
    if (!casting) return;
    final busy = _cast.playing || _cast.state == CastPlayerState.loading;
    if (busy) {
      _castIdleTimer?.cancel();
      _castIdleTimer = null;
      _setCastLocks(true);
    } else if (_castLocked && _castIdleTimer == null) {
      _castIdleTimer = Timer(_castIdleGrace, () {
        _castIdleTimer = null;
        if (casting && !_cast.playing) _setCastLocks(false);
      });
    }
  }

  void _setCastLocks(bool on) {
    if (_castLocked == on) return;
    _castLocked = on;
    unawaited(CastLocks.hold(on));
  }

  /// How a Cast receiver with a screen should dress [artwork]'s track: the
  /// app's colours and labels. Supplied from above because the theme and the
  /// translations live outside `core`; null leaves the receiver's defaults.
  Future<Map<String, Object?>> Function(String? artwork)? castLook;

  /// What a receiver's screen is told besides the track itself.
  Future<Map<String, Object?>> _castScreen(Song song) async {
    // The track after this one, as the phone's own player names it.
    final next = identical(currentSong, song) && _index + 1 < _songs.length
        ? _songs[_index + 1].title
        : null;
    Map<String, Object?> look = const {};
    try {
      // A cover that is slow to decode must not hold the music back.
      look = await castLook?.call(song.highResThumbnailUrl).timeout(
                const Duration(seconds: 2),
              ) ??
          const {};
    } catch (_) {}
    return {...look, 'next': next};
  }

  /// [_playIndex] for a Cast receiver: the phone resolves and serves, the
  /// receiver plays.
  Future<bool> _castIndex(
    Song song, {
    Duration? from,
    bool autoplay = true,
  }) async {
    if (_video.isOpen) await _video.close();
    await _player.stop();

    final AudioStream? stream;
    try {
      final CastMedia media;
      (media, stream) = await _publishForCast(song);
      await _cast.load(
        url: media.url,
        contentType: media.contentType,
        title: song.title,
        artist: song.artist ?? (song.subtitle.isEmpty ? null : song.subtitle),
        artwork: song.highResThumbnailUrl == null
            ? null
            : Uri.tryParse(song.highResThumbnailUrl!),
        from: from ?? Duration.zero,
        autoplay: autoplay,
        screen: await _castScreen(song),
      );
    } catch (_) {
      _loaded = false;
      _publishState();
      return false;
    }

    _loaded = true;
    _pending = null;
    _publishState();
    unawaited(_history.record(song));
    unawaited(_saveResumePoint());
    unawaited(_scrobbler.nowPlaying(song));
    _startWatchtime(song, stream);
    if (stream case final playing?) {
      unawaited(_innertube.reportPlayback(playing));
    }
    return true;
  }

  /// Where the receiver should fetch [song] from, in the same order the phone
  /// itself prefers: a file on this phone, a download, then the stream.
  Future<(CastMedia, AudioStream?)> _publishForCast(Song song) async {
    _videoStreams = const [];
    _videoAudio = null;

    if (DeviceSongs.isLocal(song.videoId)) {
      return (
        await _castServer.publishFile(File(DeviceSongs.pathOf(song.videoId))),
        null,
      );
    }
    if (_downloads.has(song.videoId)) {
      return (
        await _castServer.publishFile(_downloads.fileFor(song.videoId)),
        null,
      );
    }

    final tracks = await _innertube.resolveTracks(
      song.videoId,
      maxHeight: _maxVideoHeight,
    );
    if (tracks.audio.isEmpty) {
      throw InnertubeException('Ningún formato se pudo abrir');
    }
    // AAC in mp4 first: every Cast receiver decodes it, while Opus in WebM
    // depends on the device generation.
    final candidate = tracks.audio.firstWhere(
      (stream) => stream.mimeType.startsWith('audio/mp4'),
      orElse: () => tracks.audio.first,
    );
    final media = await _castServer.publishStream(
      candidate.url,
      mimeType: candidate.mimeType,
      userAgent: candidate.userAgent,
    );
    return (media, candidate);
  }

  /// Arms the timer that decides a track was actually listened to.
  ///
  /// Half the track, or two minutes, whichever comes first — the rule the
  /// scrobbling services ask for, and a fair definition of "listened to".
  ///
  /// Its own method because both engines need it and neither should own it:
  /// what counts as a listen is a property of the listening, not of whichever
  /// decoder happened to be playing.
  void _startWatchtime(Song song, AudioStream? stream) {
    final startedAt = DateTime.now();
    final duration = shownDuration;
    final counts = duration == null
        ? const Duration(seconds: 30)
        : Duration(
            milliseconds: (duration.inMilliseconds ~/ 2).clamp(
              30 * 1000,
              120 * 1000,
            ),
          );

    _watchtime = Timer(counts, () {
      unawaited(_scrobbler.scrobble(song, startedAt));
      final late = _lateReport;
      final reported = stream ??
          (late != null && late.videoId == song.videoId ? late.stream : null);
      if (reported case final playing?) {
        unawaited(_innertube.reportWatchtime(playing, _enginePosition));
      }
    });
  }

  /// Points the player at [song]'s audio, returning the stream it opened — or
  /// null when the track came off this phone and no stream was involved.
  ///
  /// Throws when YouTube will not serve the track, which is the one failure
  /// [_playIndex] has to survive.
  Future<AudioStream?> _resolve(Song song) async {
    // Cleared up front rather than per branch: a track off this phone has no
    // picture to offer, and leaving the last one's formats standing would
    // offer the previous song's video for this one.
    _videoStreams = const [];
    _videoAudio = null;

    // A downloaded track never touches the network — not to resolve it, not to
    // report it. That is the whole promise of a download.
    if (DeviceSongs.isLocal(song.videoId)) {
      // Already a file on this phone: nothing to resolve, nothing to report.
      await _player.setFilePath(DeviceSongs.pathOf(song.videoId));
    } else if (_downloads.has(song.videoId)) {
      await _player.setFilePath(_downloads.fileFor(song.videoId).path);
    } else if (await _openFromDisk(song)) {
      // Fetched ahead or heard before: no network needed to start it. The
      // listen is still reported, once the network answers.
      unawaited(_reportFromDisk(song));
    } else {
      // Every format the answering client offered, best first. Walked rather
      // than trusted: which containers a player can open is a property of the
      // platform, not of the answer, and losing a track because the best
      // stream happens to be one this device cannot decode is a bug the queue
      // used to hide as a skip.
      // Both halves from one answer: see [InnertubeClient.resolveTracks]. The
      // video list is usually empty, which is the ordinary case — an art track
      // is a still image and has nothing worth showing.
      final tracks = await _innertube.resolveTracks(
        song.videoId,
        maxHeight: _maxVideoHeight,
      );
      final candidates = tracks.audio;
      _videoStreams = tracks.video;
      await _proxy.start();

      Object? refusal;
      for (final candidate in candidates) {
        // Routed through the proxy so the request carries a Range header, which
        // googlevideo requires and ExoPlayer omits on its first request. The
        // user agent travels along because the URL was issued to one particular
        // client and is fetched wearing that same identity.
        final source = _proxy.wrap(candidate.url, userAgent: candidate.userAgent);
        try {
          if (_settings.cacheEnabled && supportsStreamCaching) {
            // The same bytes are written to disk as they play, so hearing a
            // track twice costs one download. Keyed by video id rather than by
            // URL: the URL is signed and different every time, the track is
            // not. just_audio marks this experimental; it has been in every
            // release for years and there is no other way to cache while
            // streaming.
            // ignore: experimental_member_use
            await _player.setAudioSource(LockCachingAudioSource(
              source,
              cacheFile: _cache.fileFor(song.videoId),
            ));
            unawaited(_cache.prune(_settings.cacheLimitMb * 1024 * 1024));
          } else if (candidate.duration case final length?) {
            // Clipped to the length the server declared, because the platform
            // player is not a reliable authority on it: AVFoundation reads
            // YouTube's fragmented mp4 audio as exactly twice its length — see
            // [AudioStream.duration]. Left alone, the music stops halfway along
            // the bar and the counter runs on through silence for as long again
            // before the queue moves.
            //
            // One clip settles both halves of that, which is why it is done
            // here rather than by correcting the number downstream: the
            // platform reports the clip as the duration, so every surface —
            // the player, the notification, the car — reads it without knowing
            // any of this; and it ends the item at that point, so the queue
            // advances on the player's own completion instead of on a watchdog
            // racing it.
            //
            // Not available on the cached path above: clipping takes a
            // `UriAudioSource` and `LockCachingAudioSource` is a
            // `StreamAudioSource`. That costs nothing today — caching only runs
            // where the player reads these files correctly — but the two cannot
            // both be had for one track.
            await _player.setAudioSource(ClippingAudioSource(
              child: AudioSource.uri(source),
              end: length,
            ));
          } else {
            await _player.setUrl(source.toString());
          }
          return candidate;
        } catch (error) {
          refusal = error;
          // Whatever the refused format managed to write is not this track in
          // any container the next attempt will use, and the cache is keyed by
          // track: left behind it would be served as the real thing forever.
          final partial = _cache.fileFor(song.videoId);
          if (partial.existsSync()) await partial.delete();
        }
      }
      throw refusal ?? InnertubeException('Ningún formato se pudo abrir');
    }
    // A file on this device: nothing to resolve, nothing to report.
    return null;
  }

  /// Opens [song]'s complete cache file, if there is one. LockCachingAudioSource
  /// only renames its file into place once the whole track is in it, and the
  /// prefetch does the same, so a file under that name is always whole.
  ///
  /// Not when a picture was asked for: that needs the streams, which only a
  /// fresh resolve has.
  Future<bool> _openFromDisk(Song song) async {
    if (!supportsStreamCaching || _videoWanted) return false;
    final file = _cache.fileFor(song.videoId);
    if (!file.existsSync()) return false;
    try {
      await _player.setFilePath(file.path);
      return true;
    } catch (error) {
      // Not a file this player can open after all: drop it and stream.
      debugPrint('PlayerService: cached ${song.videoId} did not open: $error');
      if (file.existsSync()) await file.delete();
      return false;
    }
  }

  /// The browsing tree a car stereo asks for.
  ///
  /// Android Auto talks to the same media session the phone does, but it draws
  /// nothing of the app's own interface: everything a driver can reach has to
  /// be answered here. So this is the whole library — the account's likes,
  /// playlists, albums and artists as well as what is already on the phone —
  /// rather than the two device-only shelves it used to be. A car with no
  /// signal falls back to downloads and history, which need no network.
  ///
  /// Ids carry the shelf they came from (`likes/dQw4w9WgXcQ`), because tapping
  /// a track in a car means "play this list starting here" and the media id is
  /// the only thing that comes back.
  static const _likesId = 'likes';
  static const _playlistsId = 'playlists';
  static const _albumsId = 'albums';
  static const _artistsId = 'artists';
  static const _downloadsId = 'downloads';
  static const _historyId = 'history';

  /// What each shelf last answered with, so tapping a row plays the list the
  /// driver is looking at without fetching it a second time.
  final _browsed = <String, List<Song>>{};

  /// How a shelf lays its contents out. Declared per item rather than once at
  /// the root: covers belong in a grid, tracks belong in a list, and a car
  /// shows both under the same tree.
  static Map<String, dynamic> _style({required int browsable, required int playable}) => {
        AndroidContentStyle.supportedKey: true,
        AndroidContentStyle.browsableHintKey: browsable,
        AndroidContentStyle.playableHintKey: playable,
      };

  /// A shelf: a row with an icon that opens onto something else.
  MediaItem _shelf(String id, String title, String icon, {bool grid = false}) =>
      MediaItem(
        id: id,
        title: title,
        playable: false,
        // Resolved by the car as a resource of this app, which is why these
        // drawables are pinned in res/raw/keep.xml against the shrinker.
        artUri: Uri.parse('android.resource://com.tunebox.tunebox/drawable/$icon'),
        extras: _style(
          browsable: grid
              ? AndroidContentStyle.gridItemHintValue
              : AndroidContentStyle.listItemHintValue,
          playable: AndroidContentStyle.listItemHintValue,
        ),
      );

  /// A collection — a playlist, an album, an artist — as a cover the driver can
  /// open.
  MediaItem _collection(Playlist collection, String prefix) => MediaItem(
        id: '$prefix/${collection.browseId}',
        title: collection.title,
        artist: collection.subtitle.isEmpty ? null : collection.subtitle,
        playable: false,
        artUri: collection.thumbnailUrl == null
            ? null
            : Uri.parse(collection.thumbnailUrl!),
        extras: _style(
          browsable: AndroidContentStyle.gridItemHintValue,
          playable: AndroidContentStyle.listItemHintValue,
        ),
      );

  /// A track as a car row. Remembers which shelf it was listed under so that
  /// playing it can queue up its neighbours.
  MediaItem _track(Song song, String shelf) =>
      _toMediaItem(song).copyWith(id: '$shelf/${song.videoId}');

  /// Answers a shelf of tracks, remembering it for [playFromMediaId].
  List<MediaItem> _tracks(String shelf, List<Song> songs) {
    _browsed[shelf] = songs;
    return songs.map((song) => _track(song, shelf)).toList();
  }

  /// Whatever the account holds, or an empty shelf when it cannot be reached.
  /// A car is exactly where the signal drops, and an error there is a dialog
  /// the driver has to dismiss; an empty list is not.
  Future<List<T>> _fromAccount<T>(Future<List<T>> Function() fetch) async {
    try {
      return await fetch();
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<List<MediaItem>> getChildren(
    String parentMediaId, [
    Map<String, dynamic>? options,
  ]) async {
    switch (parentMediaId) {
      case AudioService.browsableRootId:
        return [
          // Only offered when there is an account behind them; a car showing
          // four shelves that all open onto nothing is worse than showing two
          // that work.
          if (_likes.canLike) ...[
            _shelf(_likesId, _browseLabels.likes, 'ic_favorite'),
            _shelf(_playlistsId, _browseLabels.playlists, 'ic_auto_playlist',
                grid: true),
            _shelf(_albumsId, _browseLabels.albums, 'ic_auto_album', grid: true),
            _shelf(_artistsId, _browseLabels.artists, 'ic_auto_artist',
                grid: true),
          ],
          _shelf(_downloadsId, _browseLabels.downloads, 'ic_auto_download'),
          _shelf(_historyId, _browseLabels.history, 'ic_auto_history'),
        ];

      case AudioService.recentRootId:
        // What a car asks for the moment it connects, to offer "resume": the
        // last thing played, and nothing else — this is a resume hint, not a
        // shelf to browse.
        final last = currentSong ?? _history.songs.firstOrNull;
        return [if (last != null) _toMediaItem(last)];

      case _likesId:
        return _tracks(_likesId, await _fromAccount(_innertube.likedSongs));
      case _downloadsId:
        return _tracks(_downloadsId, _downloads.songs);
      case _historyId:
        return _tracks(_historyId, _history.songs.take(100).toList());

      case _playlistsId:
        final saved = await _fromAccount(_innertube.savedPlaylists);
        return saved.map((p) => _collection(p, _playlistsId)).toList();
      case _albumsId:
        final saved = await _fromAccount(_innertube.savedAlbums);
        return saved.map((p) => _collection(p, _albumsId)).toList();
      case _artistsId:
        final saved = await _fromAccount(_innertube.savedArtists);
        return saved.map((p) => _collection(p, _artistsId)).toList();

      default:
        final slash = parentMediaId.indexOf('/');
        if (slash < 0) return const [];
        final shelf = parentMediaId.substring(0, slash);
        final id = parentMediaId.substring(slash + 1);
        final songs = switch (shelf) {
          _playlistsId =>
            await _fromAccount(() => _innertube.playlistSongs(id)),
          _albumsId => (await _innertube.albumPage(id)).songs,
          _artistsId => (await _innertube.artistPage(id)).songs,
          _ => const <Song>[],
        };
        return _tracks(parentMediaId, songs);
    }
  }

  /// Playing something the car chose means making it the queue, since a car has
  /// no way to say "this and then those".
  @override
  Future<void> playFromMediaId(
    String mediaId, [
    Map<String, dynamic>? extras,
  ]) async {
    // The last segment is the track; everything before it names the shelf,
    // which for a playlist is itself two segments (`playlists/PL123`).
    final slash = mediaId.lastIndexOf('/');
    final shelf = slash < 0 ? null : mediaId.substring(0, slash);
    final videoId = slash < 0 ? mediaId : mediaId.substring(slash + 1);

    // The car's "resume" offer is the track that was already loaded: play it
    // where it was left rather than starting its queue over.
    if (currentSong?.videoId == videoId) {
      await play();
      return;
    }

    // The shelf the driver was looking at becomes the queue, so a car behaves
    // like the app does: tapping the fourth song plays it and then the fifth.
    //
    // The car keeps the tree it was shown even after Android has killed this
    // app, so a tap routinely arrives for a shelf this run never listed. Asking
    // for it again is the difference between playing the playlist the driver is
    // looking at and playing whatever the fallback happened to hold — or, when
    // the track is in neither, doing nothing at all to a tap.
    var source = _browsed[shelf];
    if (source == null && shelf != null) {
      await getChildren(shelf);
      source = _browsed[shelf];
    }
    source ??= [..._downloads.songs, ..._history.songs];
    final index = source.indexWhere((song) => song.videoId == videoId);
    if (index < 0) return;
    await setQueue(source, startIndex: index);
  }

  /// What the Assistant sends for "play X on TuneBox", spoken to the phone or
  /// to a car.
  ///
  /// The query is whatever the listener said after "play", already stripped of
  /// the app's name. The Assistant sometimes adds a `focus` telling what kind
  /// of thing it heard — an artist, an album, a playlist — and that decides
  /// which row of the search is meant; without one, YouTube's own top result
  /// is the best guess there is, since it is what the same words typed into
  /// the app would put first.
  ///
  /// Nothing here throws: a spoken request that finds nothing, or no network,
  /// is the same as a car shelf that comes back empty — the Assistant already
  /// answered the listener, and an error has nobody to show itself to.
  @override
  Future<void> playFromSearch(
    String query, [
    Map<String, dynamic>? extras,
  ]) async {
    final spoken = query.trim();
    final focus = extras?[_focusKey] as String?;

    // "Play some music on TuneBox" arrives empty: carry on with what was
    // playing, or with the most recent thing when the app has just started.
    if (spoken.isEmpty) {
      if (currentSong != null) return play();
      final recent = _history.songs.take(100).toList();
      if (recent.isNotEmpty) await setQueue(recent);
      return;
    }

    final own = _ownShelf(spoken);
    if (own != null) {
      final songs = switch (own) {
        _likesId => await _fromAccount(_innertube.likedSongs),
        _downloadsId => _downloads.songs,
        _ => const <Song>[],
      };
      if (songs.isNotEmpty) await setQueue(songs);
      return;
    }

    final SearchResults results;
    try {
      results = await _innertube.search(spoken);
    } catch (_) {
      return;
    }

    final wanted = switch (focus) {
      _artistFocus => CollectionKind.artist,
      _albumFocus => CollectionKind.album,
      _playlistFocus => CollectionKind.playlist,
      _ => null,
    };
    final tracks = results.results.where((r) => r.song != null);
    final pick = wanted != null
        ? results.results.where((r) => r.kind == wanted).firstOrNull
        // A track was asked for: the first track, even when an artist card
        // sits above it.
        : focus == _songFocus
            ? tracks.firstOrNull
            : results.results.firstOrNull;
    final chosen = pick ?? tracks.firstOrNull;
    if (chosen == null) return;

    final song = chosen.song;
    if (song != null) {
      // One track asked for by voice is a radio, not a queue of one that ends
      // three minutes later in silence.
      return startRadio(song);
    }

    final id = chosen.collection!.browseId;
    final List<Song> songs;
    try {
      songs = (await switch (chosen.kind) {
        CollectionKind.album => _innertube.albumPage(id),
        CollectionKind.artist ||
        CollectionKind.profile =>
          _innertube.artistPage(id),
        _ => _innertube.playlistPage(id),
      })
          .songs;
    } catch (_) {
      return;
    }
    if (songs.isNotEmpty) await setQueue(songs);
  }

  // MediaStore's content types, which is how the Assistant names what it
  // heard (`MediaStore.EXTRA_MEDIA_FOCUS`).
  static const _focusKey = 'android.intent.extra.focus';
  static const _artistFocus = 'vnd.android.cursor.item/artist';
  static const _albumFocus = 'vnd.android.cursor.item/album';
  static const _playlistFocus = 'vnd.android.cursor.item/playlist';
  static const _songFocus = 'vnd.android.cursor.item/audio';

  /// Whether the words name one of the listener's own shelves rather than
  /// something to look up. Only the possessive forms count: "Me gusta" alone is
  /// also a song, and the listener who says it may well mean the song.
  String? _ownShelf(String spoken) {
    final said = spoken.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    bool names(String label, List<String> also) {
      final shelf = label.toLowerCase();
      return also.contains(said) || said == 'mis $shelf' || said == 'my $shelf';
    }

    if (names(_browseLabels.likes, const [
      'mis me gusta',
      'mis favoritas',
      'mis canciones favoritas',
      'canciones que me gustan',
      'my likes',
      'my liked songs',
      'liked songs',
      'my favorites',
      'my favourites',
    ])) {
      return _likesId;
    }
    if (names(_browseLabels.downloads,
        const ['mis descargas', 'my downloads', 'downloaded songs'])) {
      return _downloadsId;
    }
    return null;
  }

  @override
  Future<void> customAction(
    String name, [
    Map<String, dynamic>? extras,
  ]) async {
    final song = currentSong;
    switch (name) {
      case _likeAction:
        if (song == null) return;
        await _likes.toggle(song);
        // The icon is drawn from the state, so the shade only changes once the
        // account has actually taken the like.
        _publishState();
      case _shuffleAction:
        await setShuffleMode(
          _shuffled
              ? AudioServiceShuffleMode.none
              : AudioServiceShuffleMode.all,
        );
      case _repeatAction:
        // Round the same three the player screen cycles, so a driver who has
        // used the app already knows what the button does.
        await setRepeatMode(switch (_repeat) {
          AudioServiceRepeatMode.none => AudioServiceRepeatMode.all,
          AudioServiceRepeatMode.all => AudioServiceRepeatMode.one,
          _ => AudioServiceRepeatMode.none,
        });
        // The icon says which of the three it is now.
        _publishState();
      case _radioAction:
        if (song == null) return;
        await startRadio(song);
    }
  }

  @override
  Future<void> play() async {
    // After a restore there is a track and a position but no audio yet; the
    // first press is what goes and gets it.
    if (!_loaded && currentSong != null) {
      if (!await _playIndex(_index, from: _pending)) await _advance();
      return;
    }
    if (casting) return _cast.play();
    if (showingVideo) return _video.play();
    await _player.play();
  }

  @override
  Future<void> pause() async {
    if (waitingForNetwork.value) {
      // "Not now": the track stays put and play() loads it again.
      _ticket++;
      _endWait();
      return;
    }
    if (casting) return _cast.pause();
    if (showingVideo) return _video.pause();
    await _player.pause();
  }

  @override
  Future<void> seek(Duration position) {
    // Before the track has loaded there is nothing to move; remember where it
    // should start instead, so the bar answers the drag.
    if (!_loaded) {
      _pending = position;
      _ticks.add(position);
      return Future.value();
    }
    return casting
        ? _cast.seek(position)
        : showingVideo
            ? _video.seek(position)
            : _player.seek(position);
  }

  /// Shows the picture for the track playing now, keeping its place.
  ///
  /// The swap is what makes this feel like one player rather than two: the
  /// audio engine is paused where it stands and libmpv opens at that same
  /// second, so the music carries on across the change instead of restarting.
  ///
  /// Answers false when there is nothing to show, which is most tracks: an art
  /// track is a still image and YouTube offers no video formats for it.
  Future<bool> showVideo() async {
    // The receivers this phase targets have no screen, and a picture on the
    // phone would be a second copy of the sound.
    if (casting) return false;
    _videoWanted = true;
    if (showingVideo) return true;

    // Nothing served with this track: go and look for it. Most songs are art
    // tracks — a still image with a soundtrack — and their video, when it
    // exists at all, is a separate upload that has to be matched by name.
    if (!hasVideo) {
      final song = currentSong;
      if (song == null) return false;
      searchingVideo.value = true;
      try {
        final found = await _innertube.findVideoCounterpart(
          song,
          maxHeight: _maxVideoHeight,
        );
        if (found == null) return false;
        _videoStreams = found.video;
        _videoAudio = found.audio.first;
      } catch (_) {
        return false;
      } finally {
        searchingVideo.value = false;
      }
    }

    final at = _player.position;
    final wasPlaying = _player.playing;
    await _player.pause();
    await _video.open(
      video: _videoStreams.first,
      audio: _videoAudio!,
      from: at,
      play: wasPlaying,
    );
    _publishState();
    return true;
  }

  /// Puts the picture away and hands the track back to the audio engine at the
  /// second the video reached.
  Future<void> hideVideo() async {
    _videoWanted = false;
    if (!showingVideo) return;

    final at = _video.position;
    final wasPlaying = _video.playing;
    await _video.close();
    await _player.seek(at);
    if (wasPlaying) unawaited(_player.play());
    _publishState();
  }

  @override
  Future<void> skipToNext() => _advance();

  /// Moves to the track after the current one, stepping over any the servers
  /// refuse.
  ///
  /// A liked-songs playlist of any size holds a few videos that no client is
  /// served — taken down, region-locked, or simply not offered. Stopping on
  /// the first of them is what left the music dead at the end of the previous
  /// track; walking the whole queue hammering a network that is plainly not
  /// answering would be just as wrong, so the stepping is bounded.
  Future<void> _advance() async {
    var refused = 0;
    while (refused < _refusalsBeforeGivingUp) {
      final int next;
      if (_index + 1 < _songs.length) {
        next = _index + 1;
      } else if (_repeat == AudioServiceRepeatMode.all && _songs.isNotEmpty) {
        // A shuffled queue coming round again is a new draw. Without this the
        // shuffle was one permutation played on a loop for as long as repeat
        // was on, which is an order, not a shuffle.
        if (_shuffled && _songs.length > 1) {
          _songs = List.of(_songs)..shuffle();
          _publishQueue();
        }
        next = 0;
      } else if (await _extendWithRadio()) {
        // Nothing queued and nothing to repeat: rather than fall silent, ask
        // YouTube what goes with this and keep going. Silence at the end of a
        // queue is a playlist's behaviour, not a radio's.
        next = _index + 1;
      } else if (autoplay && currentSong != null && !await _network.check()) {
        // The radio could not be asked for, which is not the same as there
        // being no radio: wait for the network and ask again.
        final ticket = ++_ticket;
        if (!await _waitForNetwork(ticket)) return;
        continue;
      } else {
        // The end of the queue. Paused rather than left as it was: the
        // engine still says playing after its last track completes, and the
        // shade and the car showed a playing track that made no sound.
        await _player.pause();
        _publishState();
        return;
      }
      if (await _playIndex(next)) return;
      refused++;
    }
    await stop();
  }

  /// Appends the current track's radio to the queue. False when there was
  /// nothing to add, which is also what happens with no network — and then the
  /// music simply stops, as it did before.
  Future<bool> _extendWithRadio() async {
    final seed = currentSong;
    if (seed == null || !autoplay) return false;
    try {
      final related = await _innertube.radio(seed.videoId);
      final fresh = related.where((song) => !_songs.contains(song)).toList();
      if (fresh.isEmpty) return false;
      // The order it arrives in is YouTube's ranking of what goes with the
      // seed, which is an order — so shuffled, it gets shuffled too, or the
      // queue turns back into a list the moment it has to feed itself.
      _rememberOrder(fresh);
      _songs.addAll(_shuffled ? (List.of(fresh)..shuffle()) : fresh);
      _publishQueue();
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Resolves a track and hands the local proxy's URL to [Downloads], which is
  /// the only way to fetch a whole file from googlevideo — it refuses anything
  /// but bounded ranges, and the proxy is what turns one request into many.
  Future<void> download(Song song) async {
    _downloads.enqueue(song, (queued) async {
      final stream = await _innertube.resolveStream(queued.videoId);
      await _proxy.start();
      await _downloads.add(
        queued,
        _proxy.wrap(stream.url, userAgent: stream.userAgent),
        userAgent: stream.userAgent,
      );
    });
  }

  /// Plays a whole collection shuffled, the way YouTube Music's own button does.
  ///
  /// Shuffling what the screen holds shuffles its first hundred rows, because
  /// that is all a library surface answers at once — so pressing shuffle on a
  /// long list drew, again and again, from the same first hundred. YouTube
  /// shuffles it server-side over the whole thing instead, and answers with the
  /// first fifty of that draw straight away; the rest is read behind the music.
  ///
  /// [inOrder] is the list as the screen shows it, kept as what turning shuffle
  /// off goes back to.
  ///
  /// Answers false when there was nothing to play — signed out, no network, or
  /// an id YouTube will not shuffle — and then the caller shuffles what it has,
  /// which is the behaviour this replaces rather than an error.
  Future<bool> shuffleCollection(
    String playlistId, {
    List<Song> inOrder = const [],
  }) async {
    final ({List<Song> songs, String? continuation}) page;
    try {
      page = await _innertube.shuffledCollection(playlistId);
    } catch (_) {
      return false;
    }
    if (page.songs.isEmpty) return false;

    _shuffled = true;
    await setQueue(page.songs, inOrder: inOrder);
    playbackState.add(playbackState.value
        .copyWith(shuffleMode: AudioServiceShuffleMode.all));

    final more = page.continuation;
    if (more != null) unawaited(_growQueue(more, _generation));
    return true;
  }

  /// Reads the rest of a shuffled collection behind the music.
  ///
  /// Fifty tracks are three hours and enough to start on, so nothing waits for
  /// this. A queue replaced while it runs is a different queue, and the
  /// generation is what tells the two apart.
  Future<void> _growQueue(String continuation, int generation) async {
    var token = continuation;
    while (_generation == generation) {
      final ({List<Song> songs, String? continuation}) page;
      try {
        page = await _innertube.watchQueueAfter(token);
      } catch (_) {
        return;
      }
      if (_generation != generation) return;

      final fresh = page.songs.where((song) => !_songs.contains(song)).toList();
      if (fresh.isEmpty) return;
      _songs.addAll(fresh);
      _rememberOrder(fresh);
      _publishQueue();

      final next = page.continuation;
      if (next == null) return;
      token = next;
    }
  }

  /// Starts a radio from one track: it plays, and what YouTube says goes with
  /// it queues up behind.
  Future<void> startRadio(Song seed) async {
    await setQueue([seed]);
    await _extendWithRadio();
  }

  @override
  Future<void> skipToPrevious() async {
    // Matches the convention every music player uses: rewind first, and only
    // change track when already near the start.
    if (_enginePosition > const Duration(seconds: 3)) {
      // [seek], not the local player's: while casting or showing video the
      // track is not in just_audio, and rewinding it did nothing audible.
      await seek(Duration.zero);
      return;
    }
    await previousTrack();
  }

  /// Always the track before, with no rewind-first rule.
  ///
  /// That rule is right for a button pressed twice in a row and wrong for a
  /// swipe: dragging a cover aside says "the other one", never "start this one
  /// again".
  Future<void> previousTrack() async {
    if (_index > 0) await _playIndex(_index - 1);
  }

  @override
  Future<void> skipToQueueItem(int index) async {
    await _playIndex(index);
  }

  @override
  Future<void> stop() async {
    _ticket++;
    _endWait();
    _prefetchTimer?.cancel();
    _watchtime?.cancel();
    sleepAfter(null);
    if (casting) await _cast.stop();
    await _video.close();
    await _player.stop();
    playbackState.add(playbackState.value.copyWith(
      processingState: AudioProcessingState.idle,
      playing: false,
    ));
  }
}
