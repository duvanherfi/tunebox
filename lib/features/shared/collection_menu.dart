import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme/app_theme.dart';
import '../../data/models/playlist.dart';
import '../../data/models/song.dart';
import '../../l10n/app_localizations.dart';
import '../../main.dart';
import 'sheet_body.dart';
import 'song_menu.dart';

/// Keeps a collection, and says so.
///
/// The mark is the listener's and stands even when the account cannot be told;
/// the snackbar reports which of the two happened rather than pretending the
/// write succeeded or undoing the mark.
///
/// [artist] only changes the words: keeping an artist is subscribing to them,
/// and "saved to your library" is not what anyone would call it.
Future<void> toggleCollectionSaved(
  BuildContext context,
  Playlist collection, {
  bool artist = false,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final l10n = AppLocalizations.of(context)!;
  final saving = !savedCollections.isSaved(collection.browseId);
  try {
    await savedCollections.toggle(collection);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          artist
              ? (saving ? l10n.artistSubscribed : l10n.artistUnsubscribed)
              : (saving ? l10n.collectionSaved : l10n.collectionRemoved),
        ),
      ),
    );
  } catch (error) {
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.collectionSyncFailed('$error'))),
    );
  }
}

/// Shuffles a collection, on YouTube's servers wherever it can be.
///
/// Shuffling the tracks a screen holds shuffles its first page, because a
/// hundred rows is all a library surface answers at once — which is how
/// pressing shuffle on a long list kept drawing from the same first hundred.
/// YouTube shuffles the whole list itself, so that is asked for first and what
/// is on screen is the fallback: an album arrives whole and an artist is not a
/// list, and for those the two are the same thing anyway.
Future<void> playShuffled(
  Playlist? collection,
  List<Song> songs, {
  bool artist = false,
}) =>
    playShuffledList(artist ? null : collection?.browseId, songs);

/// The same, for a list that is not a collection but has an id YouTube knows.
///
/// The library's own surfaces are the case: their rows are pages of a much
/// longer list, and each has an id that is not the one the screen browsed —
/// `LM` for the likes, `MLCT` for the songs. Measured against a real account on
/// 22 August 2026: `LM` gave its 183 in four pages and `MLCT` pages 24 at a
/// time and keeps going, with a fresh draw each press — two in a row shared 3
/// of 25. A null [serverId] is a list that only exists here, and is shuffled
/// here.
Future<void> playShuffledList(String? serverId, List<Song> songs) async {
  if (serverId != null &&
      _shuffledOnTheServer(serverId) &&
      await playerService.shuffleCollection(serverId, inOrder: songs)) {
    return;
  }

  // Shuffle first, so the queue arrives already scrambled rather than starting
  // on track one and jumping.
  await playerService.setShuffleMode(AudioServiceShuffleMode.all);
  await playerService.setQueue(songs);
}

/// Whether YouTube will shuffle this id itself.
///
/// A playlist it will, its own and the account's alike, and the two library
/// surfaces that have an id of their own: `LM`, the likes, and `MLCT`, which is
/// what the songs tab's page hands out — its browse id, `FEmusic_liked_videos`,
/// answers nothing. An album's browse id (`MPREb…`) and a channel (`UC…`) name
/// pages rather than queues and `next` answers nothing for them either, so
/// those are left where they are.
bool _shuffledOnTheServer(String browseId) {
  final id = browseId.startsWith('VL') ? browseId.substring(2) : browseId;
  return id == 'LM' ||
      id == 'MLCT' ||
      id.startsWith('PL') ||
      id.startsWith('OLAK') ||
      id.startsWith('RDCLAK');
}

/// Plays what YouTube says goes with this whole list.
///
/// The radio is a network call, so it can arrive late or not at all: the
/// failure is reported where the listener is looking rather than thrown into
/// the void.
///
/// [radioId] is for the collections whose mix is not derived from their own id:
/// an artist's radio is an `RDEM` id their page hands out, and their browse id
/// names a channel, which seeds nothing.
Future<void> startCollectionRadio(
  BuildContext context,
  Playlist collection, {
  String? radioId,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final l10n = AppLocalizations.of(context)!;
  try {
    final songs = await innertube.collectionRadio(
      radioId ?? collection.browseId,
    );
    if (songs.isEmpty) {
      messenger.showSnackBar(SnackBar(content: Text(l10n.libraryPlaylistEmpty)));
      return;
    }
    await playerService.setShuffleMode(AudioServiceShuffleMode.none);
    await playerService.setQueue(songs);
    messenger.showSnackBar(SnackBar(content: Text(l10n.menuRadioStarted)));
  } catch (error) {
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.menuFailed('$error'))),
    );
  }
}

/// Everything you can do to a playlist or album that is not "play it now".
///
/// The collection-level twin of the song menu, and deliberately the same shape:
/// the same verbs in the same order, applied to every track at once.
/// [pending] is for the surfaces that name a collection without holding it — a
/// search row is one — and it is awaited with the sheet already open: the menu
/// appears on the press that asked for it and the verbs that need a track list
/// arrive a moment later, which is the opposite way round from making someone
/// wait on a long press for a sheet that may not be what they wanted.
///
/// [radio] is false where the response says there is no mix to start. Measured
/// on 11 September 2026: every album, playlist and artist row carries a
/// `watchPlaylistEndpoint` for its radio and no profile or podcast row carries
/// one, so offering it there would be offering a button that answers nothing.
Future<void> showCollectionMenu(
  BuildContext context, {
  required Playlist collection,
  List<Song> songs = const [],
  Future<List<Song>>? pending,
  bool artist = false,
  bool radio = true,
  String? radioId,
  VoidCallback? onRename,
  VoidCallback? onDelete,
}) {
  return showModalBottomSheet<void>(
    context: context,
    // Above the shell, or it opens under the player bar.
    useRootNavigator: true,
    showDragHandle: true,
    isScrollControlled: true,
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * 0.8,
    ),
    builder: (_) {
      if (pending == null) {
        return _CollectionMenu(
          collection: collection,
          songs: songs,
          artist: artist,
          radio: radio,
          radioId: radioId,
          onRename: onRename,
          onDelete: onDelete,
        );
      }
      return FutureBuilder<List<Song>>(
        future: pending,
        builder: (context, snapshot) => _CollectionMenu(
          collection: collection,
          // A page that will not load leaves the verbs that need it disabled
          // rather than putting an error over the ones that still work: the
          // radio, the share and the link never needed the track list.
          songs: snapshot.data ?? songs,
          artist: artist,
          radio: radio,
          radioId: radioId,
          loading: snapshot.connectionState != ConnectionState.done,
          onRename: onRename,
          onDelete: onDelete,
        ),
      );
    },
  );
}

class _CollectionMenu extends StatelessWidget {
  const _CollectionMenu({
    required this.collection,
    required this.songs,
    this.artist = false,
    this.radio = true,
    this.radioId,
    this.loading = false,
    this.onRename,
    this.onDelete,
  });

  final Playlist collection;
  final List<Song> songs;

  /// An artist is kept by subscribing, and their mix has an id of its own.
  final bool artist;
  final bool radio;
  final String? radioId;

  /// Whether the track list is still on its way. Only the difference between a
  /// verb that is waiting and a verb that has nothing to act on, which is worth
  /// drawing: the first comes back by itself.
  final bool loading;

  /// The two edits only the owner of a list can make. Null on everything that
  /// is not a playlist the account made, which is what keeps the sheet from
  /// offering an action that would always be refused.
  final VoidCallback? onRename;
  final VoidCallback? onDelete;

  /// Runs an action after the sheet is gone, reporting on the surface that is
  /// still on screen rather than on the sheet's own dead context.
  Future<void> _run(
    BuildContext context,
    Future<void> Function() action,
    String success,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final l10n = AppLocalizations.of(context)!;
    Navigator.of(context).pop();
    try {
      await action();
      messenger.showSnackBar(SnackBar(content: Text(success)));
    } catch (error) {
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.menuFailed('$error'))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final empty = songs.isEmpty;

    return SheetBody(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: Artwork(url: collection.thumbnailUrl, size: 48),
            title: Text(
              collection.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            subtitle: collection.subtitle.isEmpty
                ? null
                : Text(
                    collection.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
          ),
          const Divider(height: 1),
          ListTile(
            leading: _Leading(Icons.play_arrow_rounded, waiting: loading),
            enabled: !empty,
            title: Text(l10n.play),
            onTap: () {
              Navigator.of(context).pop();
              playerService
                  .setShuffleMode(AudioServiceShuffleMode.none)
                  .then((_) => playerService.setQueue(songs));
            },
          ),
          ListTile(
            leading: _Leading(Icons.shuffle_rounded, waiting: loading),
            enabled: !empty,
            title: Text(l10n.shuffle),
            onTap: () {
              Navigator.of(context).pop();
              playShuffled(collection, songs, artist: artist);
            },
          ),
          if (radio)
            ListTile(
              leading: const Icon(Icons.radio_rounded),
              title: Text(l10n.menuRadio),
              onTap: () {
                Navigator.of(context).pop();
                startCollectionRadio(context, collection, radioId: radioId);
              },
            ),
          ListTile(
            leading: const Icon(Icons.playlist_play_rounded),
            enabled: !empty,
            title: Text(l10n.menuPlayNext),
            onTap: () => _run(
              context,
              // Backwards, so the list keeps its running order: each track is
              // inserted immediately after the current one, pushing the last
              // one inserted further down.
              () async {
                for (final song in songs.reversed) {
                  await playerService.playNext(song);
                }
              },
              l10n.menuQueued,
            ),
          ),
          ListTile(
            leading: const Icon(Icons.queue_music_rounded),
            enabled: !empty,
            title: Text(l10n.menuAddToQueue),
            onTap: () => _run(
              context,
              () async {
                for (final song in songs) {
                  await playerService.addToQueue(song);
                }
              },
              l10n.menuQueued,
            ),
          ),
          ListTile(
            leading: const Icon(Icons.playlist_add_rounded),
            enabled: !empty,
            title: Text(l10n.menuAddToPlaylist),
            onTap: () {
              Navigator.of(context).pop();
              showPlaylistPicker(context, songs);
            },
          ),
          ListenableBuilder(
            listenable: savedCollections,
            builder: (context, _) {
              final saved = savedCollections.isSaved(collection.browseId);
              return ListTile(
                leading: Icon(_keepIcon(saved: saved, artist: artist)),
                title: Text(
                  artist
                      ? (saved ? l10n.artistUnsubscribe : l10n.artistSubscribe)
                      : (saved ? l10n.collectionRemove : l10n.collectionSave),
                ),
                onTap: () {
                  Navigator.of(context).pop();
                  toggleCollectionSaved(context, collection, artist: artist);
                },
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.download_outlined),
            enabled: !empty,
            title: Text(l10n.collectionDownloadAll),
            onTap: () => _run(
              context,
              () async {
                for (final song in songs) {
                  if (!downloads.has(song.videoId)) {
                    await playerService.download(song);
                  }
                }
              },
              l10n.collectionDownloading(songs.length),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.ios_share_rounded),
            title: Text(l10n.menuShare),
            onTap: () {
              Navigator.of(context).pop();
              SharePlus.instance.share(
                ShareParams(
                  // The title alongside the address, because a bare
                  // music.youtube.com link says nothing about what it opens.
                  text: '${collection.title}\n'
                      '${collectionLink(collection.browseId)}',
                ),
              );
            },
          ),
          if (onRename != null)
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: Text(l10n.playlistRename),
              onTap: () {
                Navigator.of(context).pop();
                onRename!();
              },
            ),
          if (onDelete != null)
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded),
              title: Text(l10n.playlistDelete),
              onTap: () {
                Navigator.of(context).pop();
                onDelete!();
              },
            ),
          ListTile(
            leading: const Icon(Icons.link_rounded),
            title: Text(l10n.menuCopyLink),
            onTap: () => _run(
              context,
              () => Clipboard.setData(
                ClipboardData(text: collectionLink(collection.browseId)),
              ),
              l10n.menuLinkCopied,
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

/// The mark that keeps something: a heart for a list, a person for an artist.
IconData _keepIcon({required bool saved, required bool artist}) {
  if (artist) {
    return saved ? Icons.how_to_reg_rounded : Icons.person_add_alt_1_rounded;
  }
  return saved ? Icons.favorite_rounded : Icons.favorite_border_rounded;
}

/// The web address of a collection.
///
/// Albums are browse ids, artists are channels and everything else is a
/// playlist — three different paths on music.youtube.com, and a link to the
/// wrong one opens nothing.
String collectionLink(String browseId) {
  if (browseId.startsWith('MPRE')) {
    return 'https://music.youtube.com/browse/$browseId';
  }
  if (browseId.startsWith('UC')) {
    return 'https://music.youtube.com/channel/$browseId';
  }
  final id = browseId.startsWith('VL') ? browseId.substring(2) : browseId;
  return 'https://music.youtube.com/playlist?list=$id';
}

/// A menu icon that says the list it acts on has not arrived yet.
///
/// The same size either way, so nothing on the sheet moves when it does.
class _Leading extends StatelessWidget {
  const _Leading(this.icon, {required this.waiting});

  final IconData icon;
  final bool waiting;

  @override
  Widget build(BuildContext context) {
    if (!waiting) return Icon(icon);
    return SizedBox(
      width: 24,
      height: 24,
      child: Center(
        child: SizedBox(
          width: 16,
          height: 16,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
