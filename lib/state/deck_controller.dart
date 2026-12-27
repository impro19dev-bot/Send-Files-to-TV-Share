import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../model/media_deck.dart';
import '../net/address_probe.dart';
import '../net/media_deck_host.dart';

const _kPlaylistsKey = 'screendeck_playlists_v1';
const _kHistoryKey = 'screendeck_history_v1';
const _kDefaultsKey = 'screendeck_defaults_v1';

/// App-wide controller managing the active media queue, slideshow config,
/// live TV streaming server, saved playlists, and recent session history.
class DeckController extends ChangeNotifier {
  DeckController._();

  static final DeckController instance = DeckController._();

  final List<DeckItem> _queue = [];
  DeckSessionConfig _config = const DeckSessionConfig();
  List<SavedPlaylist> _playlists = [];
  List<SessionHistoryEntry> _history = [];

  MediaDeckHost? _host;
  String? _lanIp;
  String? _error;
  bool _starting = false;
  DateTime? _sessionStartedAt;
  bool _loaded = false;

  List<DeckItem> get queue => List.unmodifiable(_queue);
  DeckSessionConfig get config => _config;
  List<SavedPlaylist> get playlists => List.unmodifiable(_playlists);
  List<SessionHistoryEntry> get history => List.unmodifiable(_history);

  bool get isLive => _host?.live ?? false;
  bool get isStarting => _starting;
  String? get error => _error;
  String? get lanIp => _lanIp;

  String? get tvUrl {
    final host = _host;
    final ip = _lanIp;
    if (host == null || !host.live || ip == null) return null;
    return host.playerUrl(ip);
  }

  RemotePlaybackSnapshot? get playback => _host?.snapshot;

  DeckItem? get currentItem {
    final snap = playback;
    if (snap == null || _queue.isEmpty) return null;
    final idx = snap.currentIndex.clamp(0, _queue.length - 1);
    return _queue[idx];
  }

  Future<void> loadPersisted() async {
    if (_loaded) return;
    _loaded = true;
    final prefs = await SharedPreferences.getInstance();

    final defaultsRaw = prefs.getString(_kDefaultsKey);
    if (defaultsRaw != null && defaultsRaw.isNotEmpty) {
      try {
        final map = jsonDecode(defaultsRaw);
        if (map is Map<String, dynamic>) {
          _config = DeckSessionConfig.fromJson(map);
        }
      } catch (_) {}
    }

    final playlistsRaw = prefs.getString(_kPlaylistsKey);
    if (playlistsRaw != null && playlistsRaw.isNotEmpty) {
      try {
        final list = jsonDecode(playlistsRaw) as List<dynamic>;
        _playlists = list
            .whereType<Map<String, dynamic>>()
            .map(SavedPlaylist.fromJson)
            .toList();
      } catch (_) {}
    }

    final historyRaw = prefs.getString(_kHistoryKey);
    if (historyRaw != null && historyRaw.isNotEmpty) {
      try {
        final list = jsonDecode(historyRaw) as List<dynamic>;
        _history = list
            .whereType<Map<String, dynamic>>()
            .map(SessionHistoryEntry.fromJson)
            .toList();
      } catch (_) {}
    }

    notifyListeners();
  }

  Future<void> _saveDefaults() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kDefaultsKey, jsonEncode(_config.toJson()));
  }

  Future<void> _savePlaylists() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kPlaylistsKey,
      jsonEncode(_playlists.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> _saveHistory() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kHistoryKey,
      jsonEncode(_history.map((e) => e.toJson()).toList()),
    );
  }

  // ---- Queue management ----

  void addPaths(Iterable<String> paths) {
    final existing = _queue.map((e) => e.path).toSet();
    var added = false;
    for (final path in paths) {
      if (path.isEmpty || existing.contains(path)) continue;
      final item = DeckItem.fromPath(path);
      if (!item.exists) continue;
      _queue.add(item);
      existing.add(path);
      added = true;
    }
    if (added) {
      _error = null;
      _host?.updateQueue(_queue);
      notifyListeners();
    }
  }

  void attachSubtitle(String itemId, String subtitlePath) {
    final idx = _queue.indexWhere((e) => e.id == itemId);
    if (idx < 0) return;
    _queue[idx] = _queue[idx].copyWith(subtitlePath: subtitlePath);
    _host?.updateQueue(_queue);
    notifyListeners();
  }

  void removeSubtitle(String itemId) {
    final idx = _queue.indexWhere((e) => e.id == itemId);
    if (idx < 0) return;
    _queue[idx] = _queue[idx].copyWith(clearSub: true);
    _host?.updateQueue(_queue);
    notifyListeners();
  }

  void removeItemAt(int index) {
    if (index < 0 || index >= _queue.length) return;
    _queue.removeAt(index);
    _host?.updateQueue(_queue);
    if (_queue.isEmpty && isLive) {
      unawaited(stopSession());
    } else {
      notifyListeners();
    }
  }

  void reorderItem(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _queue.length) return;
    if (newIndex > oldIndex) newIndex--;
    final moved = _queue.removeAt(oldIndex);
    _queue.insert(newIndex.clamp(0, _queue.length), moved);
    _host?.updateQueue(_queue);
    notifyListeners();
  }

  void clearQueue() {
    _queue.clear();
    _error = null;
    if (isLive) {
      unawaited(stopSession());
    } else {
      notifyListeners();
    }
  }

  // ---- Config updates ----

  void updateConfig(DeckSessionConfig next) {
    _config = next;
    _host?.updateConfig(next);
    unawaited(_saveDefaults());
    notifyListeners();
  }

  void regeneratePin() {
    updateConfig(_config.copyWith(pinCode: MediaDeckHost.generatePin()));
  }

  // ---- Live session lifecycle ----

  Future<bool> startSession() async {
    if (_starting || isLive) return isLive;
    final readable = _queue.where((e) => e.exists).toList();
    if (readable.isEmpty) {
      _error = 'Pick at least one photo, video, or audio track first.';
      notifyListeners();
      return false;
    }

    _starting = true;
    _error = null;
    notifyListeners();

    try {
      final ip = await findLanHost();
      if (ip == null) {
        _starting = false;
        _error =
            'No local Wi-Fi address found. Connect your iPhone and TV to the same Wi-Fi (and pause any VPN), then try again.';
        notifyListeners();
        return false;
      }

      final host = MediaDeckHost(
        items: readable,
        config: _config,
        onStateChanged: notifyListeners,
        onExpired: () {
          _recordSessionEnd();
          _host = null;
          _lanIp = null;
          notifyListeners();
        },
      );
      await host.listen();

      _host = host;
      _lanIp = ip;
      _starting = false;
      _sessionStartedAt = DateTime.now();
      notifyListeners();
      return true;
    } catch (e) {
      _starting = false;
      _error = 'Could not start the TV viewer session ($e).';
      notifyListeners();
      return false;
    }
  }

  Future<void> stopSession() async {
    final host = _host;
    if (host != null) {
      _recordSessionEnd();
      await host.close();
    }
    _host = null;
    _lanIp = null;
    _sessionStartedAt = null;
    notifyListeners();
  }

  void _recordSessionEnd() {
    final started = _sessionStartedAt;
    if (started == null || _queue.isEmpty) return;
    final elapsed = DateTime.now().difference(started).inSeconds;
    final photos = _queue.where((e) => e.kind == DeckMediaKind.photo).length;
    final videos = _queue.where((e) => e.kind == DeckMediaKind.video).length;
    final audios = _queue.where((e) => e.kind == DeckMediaKind.audio).length;
    final parts = <String>[
      if (photos > 0) '$photos photo${photos == 1 ? '' : 's'}',
      if (videos > 0) '$videos video${videos == 1 ? '' : 's'}',
      if (audios > 0) '$audios track${audios == 1 ? '' : 's'}',
    ];
    final entry = SessionHistoryEntry(
      startedAtMs: started.millisecondsSinceEpoch,
      itemCount: _queue.length,
      summary: parts.isEmpty ? '${_queue.length} items' : parts.join(' · '),
      durationSeconds: elapsed < 1 ? 1 : elapsed,
    );
    _history.insert(0, entry);
    if (_history.length > 20) _history = _history.sublist(0, 20);
    unawaited(_saveHistory());
  }

  // ---- Remote commands ----

  void togglePlayPause() => _host?.togglePlayPause();
  void nextItem() => _host?.nextItem();
  void previousItem() => _host?.previousItem();
  void jumpTo(int index) => _host?.jumpTo(index);
  void seekBy(double deltaSec) => _host?.seekBy(deltaSec);
  void seekTo(double targetSec) => _host?.seekTo(targetSec);
  void toggleMute() => _host?.toggleMute();
  void setVolume(double volume) => _host?.setVolume(volume);

  // ---- Playlists ----

  Future<SavedPlaylist?> saveCurrentAsPlaylist(String name) async {
    final clean = name.trim();
    if (clean.isEmpty || _queue.isEmpty) return null;
    final playlist = SavedPlaylist(
      id: '${DateTime.now().millisecondsSinceEpoch}',
      name: clean,
      createdAtMs: DateTime.now().millisecondsSinceEpoch,
      items: List<DeckItem>.from(_queue),
      config: _config,
    );
    _playlists.insert(0, playlist);
    await _savePlaylists();
    notifyListeners();
    return playlist;
  }

  Future<void> renamePlaylist(String id, String newName) async {
    final clean = newName.trim();
    if (clean.isEmpty) return;
    final idx = _playlists.indexWhere((e) => e.id == id);
    if (idx < 0) return;
    _playlists[idx] = _playlists[idx].copyWith(name: clean);
    await _savePlaylists();
    notifyListeners();
  }

  Future<void> deletePlaylist(String id) async {
    _playlists.removeWhere((e) => e.id == id);
    await _savePlaylists();
    notifyListeners();
  }

  /// Loads a saved playlist into the Studio queue. Returns how many items still exist.
  int loadPlaylist(SavedPlaylist playlist) {
    final valid = playlist.items.where((e) => e.exists).toList();
    _queue
      ..clear()
      ..addAll(valid);
    _config = playlist.config;
    _error = valid.isEmpty
        ? 'The files in "${playlist.name}" are no longer cached on disk. Pick them again to refresh.'
        : null;
    _host?.updateConfig(_config);
    _host?.updateQueue(_queue, jumpToIndex: 0);
    notifyListeners();
    return valid.length;
  }

  Future<void> clearHistory() async {
    _history.clear();
    await _saveHistory();
    notifyListeners();
  }
}
