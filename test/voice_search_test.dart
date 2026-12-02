import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio_platform_interface/just_audio_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tunebox/core/audio/player_service.dart';
import 'package:tunebox/core/innertube/innertube_client.dart';
import 'package:tunebox/core/scrobble/scrobbler.dart';
import 'package:tunebox/data/audio_cache.dart';
import 'package:tunebox/data/downloads.dart';
import 'package:tunebox/data/likes.dart';
import 'package:tunebox/data/models/playlist.dart';
import 'package:tunebox/data/models/search.dart';
import 'package:tunebox/data/models/song.dart';
import 'package:tunebox/data/play_history.dart';
import 'package:tunebox/data/resume_point.dart';
import 'package:tunebox/data/settings.dart';

import 'fake_audio_platform.dart';
import 'temp_directory.dart';

/// A search that answers the way YouTube Music ranks: an artist card on top,
/// then a track, then an album and a playlist.
class _VoiceInnertube extends InnertubeClient {
  _VoiceInnertube({this.offline = false});

  final bool offline;
  final searched = <String>[];

  @override
  Future<SearchResults> search(String query, {String? params}) async {
    searched.add(query);
    if (offline) throw InnertubeException('no route to host');
    return SearchResults(results: [
      SearchResult.collection(
        const Playlist(browseId: 'UCartist', title: 'Artist'),
        CollectionKind.artist,
        top: true,
      ),
      SearchResult.song(_song('track')),
      SearchResult.collection(
        const Playlist(browseId: 'MPREalbum', title: 'Album'),
        CollectionKind.album,
      ),
      SearchResult.collection(
        const Playlist(browseId: 'VLPLlist', title: 'List'),
        CollectionKind.playlist,
      ),
    ]);
  }

  @override
  Future<MusicPage> artistPage(String browseId) async => MusicPage(
        title: browseId,
        songs: [_song('artist-a'), _song('artist-b')],
      );

  @override
  Future<MusicPage> albumPage(String browseId) async => MusicPage(
        title: browseId,
        songs: [_song('album-a'), _song('album-b')],
      );

  @override
  Future<MusicPage> playlistPage(String playlistId) async => MusicPage(
        title: playlistId,
        songs: [_song('list-a'), _song('list-b')],
      );

  @override
  Future<List<Song>> likedSongs() async => [_song('like-a'), _song('like-b')];

  @override
  Future<List<Song>> radio(String videoId) async =>
      [_song(videoId), _song('$videoId-radio')];

  @override
  Future<({List<AudioStream> audio, List<VideoStream> video})> resolveTracks(
    String videoId, {
    int passes = 2,
    int? maxHeight,
  }) async =>
      (audio: [await resolveStream(videoId)], video: const <VideoStream>[]);

  @override
  Future<List<AudioStream>> resolveStreams(
    String videoId, {
    int passes = 2,
  }) async =>
      [await resolveStream(videoId)];

  @override
  Future<AudioStream> resolveStream(String videoId, {int passes = 2}) async =>
      AudioStream(
        url: 'https://example.invalid/$videoId',
        bitrate: 128000,
        mimeType: 'audio/mp4',
        userAgent: 'test',
        cpn: 'cpn',
      );

  @override
  Future<void> reportPlayback(AudioStream stream) async {}
}

class _SignedIn extends Likes {
  _SignedIn(super.innertube);

  @override
  bool get canLike => true;
}

Song _song(String id) => Song(
      videoId: id,
      title: id.toUpperCase(),
      subtitle: 'test',
      duration: const Duration(minutes: 3),
    );

void main() {
  late Directory temp;
  late PlayerService player;
  late _VoiceInnertube innertube;

  PlayerService build({bool offline = false}) {
    innertube = _VoiceInnertube(offline: offline);
    return player = PlayerService(
      innertube,
      PlayHistory(file: File('${temp.path}/history.json')),
      Settings()..cacheEnabled = false,
      Downloads(directory: Directory('${temp.path}/downloads')),
      AudioCache(directory: Directory('${temp.path}/cache')),
      Scrobbler(),
      _SignedIn(innertube),
      ResumePoint(file: File('${temp.path}/resume.json')),
      (
        likes: 'Me gusta',
        playlists: 'Playlists',
        albums: 'Albums',
        artists: 'Artists',
        downloads: 'Descargas',
        history: 'History',
        shuffle: 'Shuffle',
        repeat: 'Repeat',
        radio: 'Radio',
      ),
    );
  }

  List<String> queued() => player.songs.map((s) => s.videoId).toList();

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    temp = await Directory.systemTemp.createTemp('tunebox_voice');
    JustAudioPlatform.instance = FakeJustAudio();
  });

  tearDown(() async {
    await player.stop();
    await removeWhenSettled(temp);
  });

  test('with no focus, YouTube\'s top result is what plays', () async {
    build();
    await player.playFromSearch('some artist');

    expect(innertube.searched, ['some artist']);
    expect(queued(), ['artist-a', 'artist-b']);
  });

  test('a song heard as a song plays the track, with its radio behind', () async {
    build();
    await player.playFromSearch('some song', {
      'android.intent.extra.focus': 'vnd.android.cursor.item/audio',
    });

    expect(queued(), ['track', 'track-radio']);
  });

  test('the focus picks the album or the playlist out of the results', () async {
    build();
    await player.playFromSearch('x', {
      'android.intent.extra.focus': 'vnd.android.cursor.item/album',
    });
    expect(queued(), ['album-a', 'album-b']);

    await player.playFromSearch('x', {
      'android.intent.extra.focus': 'vnd.android.cursor.item/playlist',
    });
    expect(queued(), ['list-a', 'list-b']);
  });

  test('"mis me gusta" plays the likes without searching', () async {
    build();
    await player.playFromSearch('Mis  me gusta');

    expect(innertube.searched, isEmpty);
    expect(queued(), ['like-a', 'like-b']);
  });

  test('"me gusta" alone is a search, since it is also a song', () async {
    build();
    await player.playFromSearch('me gusta');

    expect(innertube.searched, ['me gusta']);
  });

  test('no network leaves the queue as it was instead of throwing', () async {
    build(offline: true);
    await player.playFromSearch('anything');

    expect(queued(), isEmpty);
  });
}
