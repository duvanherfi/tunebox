// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get navSearch => 'Search';

  @override
  String get navHome => 'Home';

  @override
  String get navLibrary => 'Library';

  @override
  String get themeTooltip => 'Theme';

  @override
  String get themeTitle => 'Theme';

  @override
  String get themeLight => 'Light';

  @override
  String get themeDark => 'Dark';

  @override
  String get themeSystem => 'Follow the system';

  @override
  String get signIn => 'Sign in';

  @override
  String get signOut => 'Sign out';

  @override
  String get signOutBody =>
      'The cookies stored on this device will be deleted.';

  @override
  String get cancel => 'Cancel';

  @override
  String get retry => 'Try again';

  @override
  String get searchHint => 'Search songs or artists';

  @override
  String get filterAll => 'All';

  @override
  String get searchStartTitle => 'Search for something to begin';

  @override
  String get searchStartBody => 'Songs, artists or albums from YouTube Music.';

  @override
  String get searchEmptyTitle => 'No results';

  @override
  String get searchEmptyBody => 'Try another term, or clear the filter.';

  @override
  String get searchErrorTitle => 'Search failed';

  @override
  String playbackFailed(String error) {
    return 'Could not play: $error';
  }

  @override
  String get nothingPlaying => 'Nothing playing';

  @override
  String get libraryLikes => 'Liked';

  @override
  String get libraryPlaylists => 'Playlists';

  @override
  String get libraryHistory => 'History';

  @override
  String get libraryEmptyLikes => 'You haven\'t liked any songs yet';

  @override
  String get librarySongs => 'Songs';

  @override
  String get libraryEmptySongs => 'Nothing saved to your library yet';

  @override
  String get libraryEmptyPlaylists => 'You have no saved playlists';

  @override
  String get libraryEmptyHistory => 'You haven\'t listened to anything yet';

  @override
  String get libraryPlaylistEmpty => 'This playlist is empty';

  @override
  String get librarySignedOutTitle => 'Sign in to see your library';

  @override
  String get librarySignedOutBody =>
      'Your likes, playlists and history from YouTube Music.';

  @override
  String get loginTitle => 'Sign in';

  @override
  String get loginPasteTitle => 'Paste your session cookie';

  @override
  String get loginStep1 =>
      'Open music.youtube.com in a desktop browser, already signed in.';

  @override
  String get loginStep2 => 'Press F12 and go to the Network tab.';

  @override
  String get loginStep3 => 'Reload the page and click any request in the list.';

  @override
  String get loginStep4 =>
      'Under Request Headers, copy the whole Cookie value.';

  @override
  String get loginStep5 => 'Paste it below.';

  @override
  String get loginSave => 'Save session';

  @override
  String get loginNoSapisid =>
      'I can\'t find the session cookie (SAPISID) in what you pasted. Make sure you copied the whole Cookie header.';

  @override
  String get loginStorageNote =>
      'Stored encrypted on this device and sent nowhere but YouTube. To revoke it, sign out of your Google account from any browser.';

  @override
  String get homeErrorTitle => 'Couldn\'t load the home feed';

  @override
  String get homeEmptyTitle => 'Nothing here yet';

  @override
  String get homeEmptyBody =>
      'YouTube Music has nothing to show for this device right now.';

  @override
  String get loginUseDeviceAccount => 'Use an account from this device';

  @override
  String get loginOr => 'or paste it by hand';

  @override
  String loginDeviceAccountFailed(String reason) {
    return 'That account could not be used ($reason). Paste the cookie instead.';
  }

  @override
  String get accountTooltip => 'Account';

  @override
  String get accountAppearance => 'Appearance';

  @override
  String get accountSignedOut => 'Not signed in';

  @override
  String get accountSignedIn => 'Signed in';

  @override
  String get queueTitle => 'Up next';

  @override
  String get queueEmpty => 'Nothing queued';

  @override
  String get queueTooltip => 'Queue';

  @override
  String get shuffleOn => 'Shuffle on';

  @override
  String get shuffleOff => 'Shuffle off';

  @override
  String get repeatOff => 'Repeat off';

  @override
  String get repeatAll => 'Repeat queue';

  @override
  String get repeatOne => 'Repeat track';

  @override
  String get queueRemoved => 'Removed from the queue';

  @override
  String get undo => 'Undo';

  @override
  String get menuPlayNext => 'Play next';

  @override
  String get menuAddToQueue => 'Add to queue';

  @override
  String get menuLike => 'Add to liked songs';

  @override
  String get menuAddToPlaylist => 'Add to playlist';

  @override
  String get menuShare => 'Share';

  @override
  String get artistSubscribe => 'Subscribe';

  @override
  String get artistUnsubscribe => 'Unsubscribe';

  @override
  String get artistSubscribed => 'Subscribed';

  @override
  String get artistUnsubscribed => 'Subscription cancelled';

  @override
  String get menuCopyLink => 'Copy link';

  @override
  String get menuLinkCopied => 'Link copied';

  @override
  String get menuLiked => 'Added to liked songs';

  @override
  String get menuQueued => 'Added to the queue';

  @override
  String menuAddedTo(String playlist) {
    return 'Added to $playlist';
  }

  @override
  String menuFailed(String reason) {
    return 'That did not work: $reason';
  }

  @override
  String get playlistNew => 'New playlist';

  @override
  String get playlistNameHint => 'Playlist name';

  @override
  String get create => 'Create';

  @override
  String get playlistPickTitle => 'Add to playlist';

  @override
  String get play => 'Play';

  @override
  String get repeat => 'Repeat';

  @override
  String get shuffle => 'Shuffle';

  @override
  String get artistSongs => 'Songs';

  @override
  String get menuGoArtist => 'Go to artist';

  @override
  String get menuGoAlbum => 'Go to album';

  @override
  String get menuRadio => 'Start radio';

  @override
  String get menuRadioStarted => 'Radio started';

  @override
  String get collectionSave => 'Save to library';

  @override
  String get collectionRemove => 'Remove from library';

  @override
  String get collectionSaved => 'Saved to your library';

  @override
  String get collectionRemoved => 'Removed from your library';

  @override
  String collectionSyncFailed(String reason) {
    return 'Saved here. YouTube was not told: $reason';
  }

  @override
  String get collectionMore => 'More options';

  @override
  String get collectionDownloadAll => 'Download every track';

  @override
  String collectionDownloading(int count) {
    return 'Downloading $count tracks';
  }

  @override
  String get librarySaved => 'Saved';

  @override
  String get libraryEmptySaved =>
      'Nothing saved yet. The heart on a playlist keeps it here.';

  @override
  String get lyricsTitle => 'Lyrics';

  @override
  String get lyricsNone => 'No lyrics found for this track.';

  @override
  String get videoShowVideo => 'Video';

  @override
  String get videoShowSong => 'Song';

  @override
  String get videoNone => 'No video for this track.';

  @override
  String get videoNotWhileCasting =>
      'While casting only the sound is sent; video isn\'t cast yet.';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsSound => 'Playback and sound';

  @override
  String get settingsSoundBody => 'Autoplay, speed, fade, equalizer';

  @override
  String get settingsStorageBody => 'Downloads, cache and what they take up';

  @override
  String get settingsBackupBody => 'Daily copy, write one now, restore';

  @override
  String get settingsAppearanceBody => 'Theme, colours and the bars';

  @override
  String get settingsSystem => 'System';

  @override
  String get settingsSystemBody => 'The home screen widget and updates';

  @override
  String get settingsPlayback => 'Playback';

  @override
  String get settingsAutoplay => 'Keep playing';

  @override
  String get settingsAutoplayBody =>
      'When the queue ends, continue with a radio of what you were listening to.';

  @override
  String get settingsSkipSilence => 'Skip silence';

  @override
  String get settingsSkipSilenceBody =>
      'Jump over silent stretches inside a track.';

  @override
  String get settingsNormalize => 'Even out the volume';

  @override
  String get settingsNormalizeBody =>
      'Lift quiet masters so one track does not arrive much louder than the last.';

  @override
  String settingsSpeed(String value) {
    return 'Speed: $value×';
  }

  @override
  String get settingsEqualizer => 'Equalizer';

  @override
  String get settingsEqualizerOn => 'Use the equalizer';

  @override
  String get settingsSleep => 'Sleep timer';

  @override
  String settingsSleepMinutes(int minutes) {
    return '$minutes min';
  }

  @override
  String settingsSleepPending(int minutes) {
    return 'Stopping in $minutes min';
  }

  @override
  String get settingsEqualizerIdle =>
      'Play something to adjust the bands: Android only opens the equalizer once there is sound.';

  @override
  String get themeDynamic => 'Colours from the cover';

  @override
  String get appearanceBars => 'Player and navigation bars';

  @override
  String get barSolid => 'Solid';

  @override
  String get barSolidBody => 'Opaque, as it has always been.';

  @override
  String get barGlass => 'Frosted glass';

  @override
  String get barGlassBody =>
      'See-through with the content blurred behind, so labels stay readable over any cover.';

  @override
  String get barTranslucent => 'Translucent';

  @override
  String get barTranslucentBody =>
      'See-through with nothing blurred. Cheaper, and muddier over a busy cover.';

  @override
  String get barClear => 'Transparent';

  @override
  String get barClearBody =>
      'No background at all. Over a bright cover the labels can disappear.';

  @override
  String get themeDynamicBody =>
      'Repaint the app around the artwork that is playing.';

  @override
  String get statsTitle => 'Your listening';

  @override
  String get statsWeek => 'Week';

  @override
  String get statsMonth => 'Month';

  @override
  String get statsYear => 'Year';

  @override
  String statsPlays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count plays',
      one: '1 play',
      zero: 'No plays yet',
    );
    return '$_temp0';
  }

  @override
  String get statsEmpty => 'Play something and it will show up here.';

  @override
  String get statsArtists => 'Most played artists';

  @override
  String get statsSongs => 'Most played songs';

  @override
  String get accountStats => 'Your listening';

  @override
  String get navExplore => 'Explore';

  @override
  String get exploreNew => 'New';

  @override
  String get exploreCharts => 'Charts';

  @override
  String get exploreMoods => 'Moods';

  @override
  String get exploreTrending => 'Trending';

  @override
  String get chartsCountry => 'Country';

  @override
  String get libraryDownloads => 'Downloads';

  @override
  String get libraryEmptyDownloads =>
      'Nothing downloaded yet. Use a track\'s menu to keep it on this device.';

  @override
  String get menuDownload => 'Download';

  @override
  String get menuRemoveDownload => 'Remove download';

  @override
  String get menuDownloading => 'Downloading…';

  @override
  String get menuDownloaded => 'Saved to this device';

  @override
  String get menuDownloadRemoved => 'Removed from this device';

  @override
  String get settingsStorage => 'Storage';

  @override
  String get settingsCache => 'Keep what you play';

  @override
  String get settingsCacheBody =>
      'Hearing a track again costs no data. Downloads are never touched by this.';

  @override
  String settingsCacheLimit(int mb) {
    return 'Cache limit: $mb MB';
  }

  @override
  String settingsCacheClear(String size) {
    return 'Clear the cache ($size)';
  }

  @override
  String get scrobbleTitle => 'Listening history';

  @override
  String get scrobbleBody =>
      'YouTube will not accept what this app reports about what you play. These services will, and have been keeping listening histories for twenty years.';

  @override
  String get scrobbleConnect => 'Connect';

  @override
  String get scrobbleConnected => 'Connected';

  @override
  String get scrobbleDisconnect => 'Disconnect';

  @override
  String get scrobbleTokenHint => 'User token';

  @override
  String get scrobbleLastFmBody =>
      'Last.fm issues its keys per application, so this build needs your own — create one at last.fm/api, then approve the connection.';

  @override
  String get scrobbleApproved => 'I approved it';

  @override
  String get accountScrobble => 'Listening history';

  @override
  String get settingsBackup => 'Backups';

  @override
  String get settingsBackupAuto => 'Daily copy';

  @override
  String get settingsBackupAutoBody =>
      'Write a copy of your listening log and settings once a day, keeping the last five.';

  @override
  String get settingsBackupNow => 'Write a copy now';

  @override
  String settingsBackupWritten(String path) {
    return 'Saved to $path';
  }

  @override
  String get settingsBackupRestore => 'Restore a copy';

  @override
  String get settingsBackupRestored =>
      'Restored. Reopen the app to see everything.';

  @override
  String get settingsBackupNone => 'There are no copies on this device yet.';

  @override
  String get menuUnlike => 'Remove from liked songs';

  @override
  String get menuUnliked => 'Removed from liked songs';

  @override
  String get menuRemoveFromLibrary => 'Remove from library';

  @override
  String get menuRemovedFromLibrary => 'Removed from library';

  @override
  String get menuRemoveFromHistory => 'Remove from history';

  @override
  String get menuRemovedFromHistory => 'Removed from history';

  @override
  String get menuPinToRecap => 'Pin to Speed dial';

  @override
  String get menuUnpinFromRecap => 'Unpin from Speed dial';

  @override
  String get menuPinned => 'Pinned to Speed dial';

  @override
  String get menuUnpinned => 'Unpinned from Speed dial';

  @override
  String get menuMarkPlayed => 'Mark as played';

  @override
  String get menuMarkUnplayed => 'Mark as unplayed';

  @override
  String get menuMarkedPlayed => 'Marked as played';

  @override
  String get menuMarkedUnplayed => 'Marked as unplayed';

  @override
  String get menuQueueForLater => 'Queue to Episodes for Later';

  @override
  String get menuUnqueueForLater => 'Remove from Episodes for Later';

  @override
  String get menuQueuedForLater => 'Queued to Episodes for Later';

  @override
  String get menuUnqueuedForLater => 'Removed from Episodes for Later';

  @override
  String get menuRemoveFromPlaylist => 'Remove from playlist';

  @override
  String get menuRemovedFromPlaylist => 'Removed from the playlist';

  @override
  String get menuCredits => 'View song credits';

  @override
  String get creditsTitle => 'Song credits';

  @override
  String get creditsEmpty => 'YouTube lists no credits for this track';

  @override
  String get playlistRenamed => 'Renamed';

  @override
  String get playlistDeleted => 'Playlist deleted';

  @override
  String playlistDeleteConfirm(String name) {
    return 'Delete “$name”? This cannot be undone.';
  }

  @override
  String get searchRecent => 'Recent searches';

  @override
  String get searchRecentClear => 'Clear';

  @override
  String get settingsStorageRefresh => 'Recalculate';

  @override
  String get settingsStorageCache => 'Cache';

  @override
  String get playbackControls => 'Playback controls';

  @override
  String get sleepCustom => 'Custom';

  @override
  String get sleepRunning => 'The music will pause';

  @override
  String get sleepStart => 'Start';

  @override
  String get unitSeconds => 'sec';

  @override
  String get unitMinutes => 'min';

  @override
  String get unitHours => 'hours';

  @override
  String get tipMore => 'More';

  @override
  String get tipClear => 'Clear';

  @override
  String get tipPrevious => 'Previous track';

  @override
  String get tipNext => 'Next track';

  @override
  String get tipPlay => 'Play';

  @override
  String get tipPause => 'Pause';

  @override
  String get tipRemove => 'Remove';

  @override
  String get tipReorder => 'Drag to reorder';

  @override
  String get sortNatural => 'Default order';

  @override
  String get sortTitle => 'Title';

  @override
  String get sortArtist => 'Artist';

  @override
  String get sortPlays => 'Most played';

  @override
  String get sortAscending => 'Ascending';

  @override
  String get sortDescending => 'Descending';

  @override
  String sortCount(int count) {
    return '$count tracks';
  }

  @override
  String get libraryAuto => 'Made for you';

  @override
  String get autoTop => 'Your top 100';

  @override
  String get autoDownloads => 'Downloaded';

  @override
  String get autoCached => 'Ready offline';

  @override
  String get playlistRename => 'Rename';

  @override
  String get playlistDelete => 'Delete';

  @override
  String get playlistEmptyLocal =>
      'Nothing in this playlist yet. Add tracks from any song\'s menu.';

  @override
  String get playlistLocalNew => 'New playlist';

  @override
  String get playlistOnDevice => 'On this device';

  @override
  String get playlistInAccount => 'In your account';

  @override
  String get downloadQueued => 'Waiting';

  @override
  String get settingsFade => 'Fade between tracks';

  @override
  String get settingsFadeBody =>
      'Ease each track in and out instead of cutting. Zero is off.';

  @override
  String settingsFadeValue(int seconds) {
    return '$seconds s';
  }

  @override
  String get libraryArtists => 'Artists';

  @override
  String get libraryAlbums => 'Albums';

  @override
  String get libraryEmptyArtists => 'No artists saved yet.';

  @override
  String get libraryEmptyAlbums => 'No albums saved yet.';

  @override
  String get playlistSuggestions => 'You might also like';

  @override
  String get themePalette => 'Base colour';

  @override
  String get lyricsShare => 'Share the lyrics';

  @override
  String get lyricsPickLines => 'Pick up to four lines.';

  @override
  String get lyricsCardReady => 'Ready to share.';

  @override
  String get settingsKeepAwake => 'Keep the screen on';

  @override
  String get settingsKeepAwakeBody =>
      'While the full player is open, for a phone left propped up.';

  @override
  String get paletteBaseColour => 'Base colour';

  @override
  String get paletteBackground => 'Background';

  @override
  String get paletteSecondColour => 'Second colour';

  @override
  String get paletteAngle => 'Angle';

  @override
  String get paletteFlat => 'Flat';

  @override
  String get paletteLinear => 'Linear';

  @override
  String get paletteRadial => 'Circular';

  @override
  String get paletteCustom => 'Custom';

  @override
  String get paletteHue => 'Hue';

  @override
  String get paletteSaturation => 'Saturation';

  @override
  String get paletteBrightness => 'Brightness';

  @override
  String get paletteReset => 'Back to the app\'s own colour';

  @override
  String get themeCustomise => 'Customise';

  @override
  String get paletteGradientColours => 'Gradient colours';

  @override
  String get paletteHoldToRemove => 'Tap to change, hold to remove';

  @override
  String get libraryDevice => 'On this device';

  @override
  String get libraryDeviceEmpty => 'Music stored on this device shows up here.';

  @override
  String get libraryDeviceScan => 'Look for music';

  @override
  String get libraryDeviceDenied =>
      'Without access to your audio there is nothing to look through.';

  @override
  String get libraryDeviceFolders => 'Choose folders…';

  @override
  String get settingsMusicFolders => 'Music folders';

  @override
  String get settingsMusicFoldersBody =>
      'Where to look for music besides the usual folders.';

  @override
  String get musicFoldersBody =>
      'Music and Downloads are read already. Anything else — Documents, the desktop, an external disk — is picked here once and remembered.';

  @override
  String get musicFoldersAdd => 'Add folder…';

  @override
  String get musicFoldersEmpty => 'No folders added yet.';

  @override
  String get musicFoldersRemove => 'Remove';

  @override
  String get musicFoldersUnavailable => 'Not reachable right now';

  @override
  String get settingsWidget => 'Add the home screen widget';

  @override
  String get settingsWidgetBody =>
      'What is playing, with its controls, without opening the app.';

  @override
  String get settingsWidgetManual =>
      'This launcher cannot be asked; add it by holding the home screen and choosing Widgets.';

  @override
  String get nightstandExit => 'Leave the nightstand';

  @override
  String get nightstandNothing => 'Nothing playing';

  @override
  String get settingsNightstand => 'Nightstand';

  @override
  String get settingsNightstandBody =>
      'A clock and the cover while the phone rests by the bed';

  @override
  String get nightstandShows => 'What it shows';

  @override
  String get nightstandClock => 'Clock';

  @override
  String get nightstandArt => 'Cover';

  @override
  String get nightstandTrack => 'Title and artist';

  @override
  String get nightstandProgress => 'Progress';

  @override
  String get nightstandControlsLabel => 'Controls';

  @override
  String get nightstandControlsAlways => 'Always';

  @override
  String get nightstandControlsOnTouch => 'On touch';

  @override
  String get nightstandControlsNever => 'Hidden';

  @override
  String get nightstandControlsBody =>
      'Hidden means any touch leaves for the player.';

  @override
  String get nightstandScreenLabel => 'Screen';

  @override
  String nightstandDim(int percent) {
    return 'Brightness: $percent%';
  }

  @override
  String get nightstandBurnIn => 'Move the content';

  @override
  String get nightstandBurnInBody =>
      'Shifts everything a few pixels every minute, so a still screen does not mark an OLED.';

  @override
  String get nightstandEnters => 'Coming up on its own';

  @override
  String get nightstandIdle => 'After doing nothing';

  @override
  String get nightstandIdleNever => 'Never';

  @override
  String nightstandIdleSeconds(int seconds) {
    return '$seconds s';
  }

  @override
  String nightstandIdleMinutes(int minutes) {
    return '$minutes min';
  }

  @override
  String get nightstandIdleBody =>
      'With the player open and something playing.';

  @override
  String get nightstandOnCharge => 'When it starts charging';

  @override
  String get nightstandOnChargeBody =>
      'With something playing and the phone plugged in.';

  @override
  String get nightstandOpen => 'Nightstand mode';

  @override
  String get settingsUpdateNow => 'Check now';

  @override
  String get settingsUpdates => 'Updates';

  @override
  String settingsUpdatesInstalled(String version) {
    return 'Version $version installed';
  }

  @override
  String get settingsUpdateCheck => 'Look for updates on their own';

  @override
  String get settingsUpdateCheckBody =>
      'Once a day. It only says something when there is a new version.';

  @override
  String get updateTitle => 'There is a new version';

  @override
  String updateSubtitle(String version, String size) {
    return 'Version $version · $size MB';
  }

  @override
  String get updateNotes => 'What is new';

  @override
  String get updateDownload => 'Download';

  @override
  String get updateInstall => 'Install';

  @override
  String get updateDownloading => 'Downloading…';

  @override
  String get updateChecking => 'Looking…';

  @override
  String get updateUpToDate => 'You are on the latest version.';

  @override
  String get updateFailed => 'GitHub could not be reached. Try again later.';

  @override
  String get updatePermission =>
      'Android has to be told that Tunebox may install apps.';

  @override
  String get updatePermissionOpen => 'Open settings';

  @override
  String get updateSignature =>
      'The file that arrived is not signed by Tunebox. It has been discarded and nothing was installed.';

  @override
  String get castTip => 'Cast';

  @override
  String get castTitle => 'Play on';

  @override
  String get castSearching => 'Looking for speakers and TVs…';

  @override
  String get castSameWifi => 'They have to be on the same Wi-Fi as this phone.';

  @override
  String get castPlayingOn => 'Playing here';

  @override
  String get castStop => 'Play on this phone';

  @override
  String get castVolume => 'Speaker volume';

  @override
  String get networkOffline =>
      'No connection. Downloads and songs already heard still play.';

  @override
  String get networkOfflineWaiting =>
      'No connection. The music will carry on when it\'s back.';

  @override
  String get networkBackOnline => 'Back online';
}
