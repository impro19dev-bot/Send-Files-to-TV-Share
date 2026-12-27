import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:mime/mime.dart';
import 'package:path/path.dart' as p;

import '../model/media_deck.dart';

/// Snapshot of live playback & slideshow state shared between phone and TV.
class RemotePlaybackSnapshot {
  RemotePlaybackSnapshot({
    required this.revision,
    required this.currentIndex,
    required this.isPlaying,
    required this.muted,
    required this.volume,
    required this.seekVersion,
    required this.seekTargetSec,
    required this.seekDeltaSec,
    required this.reportedPositionSec,
    required this.reportedDurationSec,
    required this.connectedTvCount,
    required this.expiresAt,
  });

  final int revision;
  final int currentIndex;
  final bool isPlaying;
  final bool muted;
  final double volume;
  final int seekVersion;
  final double? seekTargetSec;
  final double? seekDeltaSec;
  final double reportedPositionSec;
  final double reportedDurationSec;
  final int connectedTvCount;
  final DateTime? expiresAt;
}

/// Local Wi-Fi media streaming & live TV remote server.
///
/// Streams photos, seekable video/audio (HTTP 206 Range), and WebVTT subtitles
/// directly into a fullscreen TV web player synchronized with the iPhone remote.
class MediaDeckHost {
  MediaDeckHost({
    required List<DeckItem> items,
    required DeckSessionConfig config,
    this.onStateChanged,
    this.onExpired,
  })  : _items = List<DeckItem>.from(items),
        _config = config,
        pass = _generatePassphrase();

  static const _lane = 'deck';

  final String pass;
  final void Function()? onStateChanged;
  final void Function()? onExpired;

  List<DeckItem> _items;
  DeckSessionConfig _config;

  HttpServer? _server;
  StreamSubscription<HttpRequest>? _traffic;
  Timer? _expiryTimer;
  Timer? _pruneClientsTimer;
  DateTime? _expiresAt;

  // Remote control state
  int _revision = 1;
  int _currentIndex = 0;
  bool _isPlaying = true;
  bool _muted = false;
  double _volume = 1.0;
  int _seekVersion = 0;
  double? _seekTargetSec;
  double? _seekDeltaSec;

  // TV feedback state
  double _reportedPositionSec = 0;
  double _reportedDurationSec = 0;
  final Map<String, DateTime> _clients = {};
  final Set<String> _authorizedTokens = {};

  int? get port => _server?.port;
  bool get live => _server != null;
  int get itemCount => _items.length;
  DateTime? get expiresAt => _expiresAt;
  DeckSessionConfig get config => _config;
  List<DeckItem> get items => List.unmodifiable(_items);

  RemotePlaybackSnapshot get snapshot => RemotePlaybackSnapshot(
        revision: _revision,
        currentIndex: _currentIndex,
        isPlaying: _isPlaying,
        muted: _muted,
        volume: _volume,
        seekVersion: _seekVersion,
        seekTargetSec: _seekTargetSec,
        seekDeltaSec: _seekDeltaSec,
        reportedPositionSec: _reportedPositionSec,
        reportedDurationSec: _reportedDurationSec,
        connectedTvCount: _activeClientCount(),
        expiresAt: _expiresAt,
      );

  String playerUrl(String host) {
    final bound = port;
    if (bound == null) return '';
    return 'http://$host:$bound/$_lane/$pass/';
  }

  static String _generatePassphrase() {
    const alphabet = 'abcdefghjkmnpqrstuvwxyz23456789';
    final rng = Random.secure();
    return List.generate(12, (_) => alphabet[rng.nextInt(alphabet.length)])
        .join();
  }

  static String generatePin() {
    final rng = Random.secure();
    return List.generate(4, (_) => rng.nextInt(10).toString()).join();
  }

  Future<void> listen() async {
    if (_server != null) return;
    _server = await HttpServer.bind(InternetAddress.anyIPv4, 0, shared: true);
    _traffic = _server!.listen(
      _handleRequest,
      onError: (_) {},
      cancelOnError: false,
    );

    _scheduleExpiry();
    _pruneClientsTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      final before = _clients.length;
      _pruneClients();
      if (_clients.length != before) onStateChanged?.call();
    });
  }

  void _scheduleExpiry() {
    _expiryTimer?.cancel();
    _expiryTimer = null;
    if (_config.expiryMinutes > 0) {
      _expiresAt = DateTime.now().add(Duration(minutes: _config.expiryMinutes));
      _expiryTimer = Timer(Duration(minutes: _config.expiryMinutes), () async {
        await close();
        onExpired?.call();
      });
    } else {
      _expiresAt = null;
    }
  }

  Future<void> close() async {
    _expiryTimer?.cancel();
    _expiryTimer = null;
    _pruneClientsTimer?.cancel();
    _pruneClientsTimer = null;
    await _traffic?.cancel();
    _traffic = null;
    await _server?.close(force: true);
    _server = null;
    _clients.clear();
    _authorizedTokens.clear();
    _expiresAt = null;
  }

  // ---- Phone remote control commands ----

  void updateQueue(List<DeckItem> nextItems, {int? jumpToIndex}) {
    _items = List<DeckItem>.from(nextItems);
    if (_items.isEmpty) {
      _currentIndex = 0;
      _isPlaying = false;
    } else if (jumpToIndex != null) {
      _currentIndex = jumpToIndex.clamp(0, _items.length - 1);
      _reportedPositionSec = 0;
      _reportedDurationSec = 0;
    } else if (_currentIndex >= _items.length) {
      _currentIndex = _items.length - 1;
    }
    _bump();
  }

  void updateConfig(DeckSessionConfig nextConfig) {
    final expiryChanged = nextConfig.expiryMinutes != _config.expiryMinutes;
    final pinChanged = nextConfig.pinEnabled != _config.pinEnabled ||
        nextConfig.pinCode != _config.pinCode;
    _config = nextConfig;
    if (pinChanged) _authorizedTokens.clear();
    if (expiryChanged && live) _scheduleExpiry();
    _bump();
  }

  void togglePlayPause() {
    _isPlaying = !_isPlaying;
    _bump();
  }

  void setPlaying(bool playing) {
    if (_isPlaying == playing) return;
    _isPlaying = playing;
    _bump();
  }

  void jumpTo(int index) {
    if (_items.isEmpty) return;
    _currentIndex = index.clamp(0, _items.length - 1);
    _reportedPositionSec = 0;
    _reportedDurationSec = 0;
    _seekTargetSec = null;
    _seekDeltaSec = null;
    _bump();
  }

  void nextItem() {
    if (_items.isEmpty) return;
    if (_currentIndex + 1 < _items.length) {
      _currentIndex++;
    } else if (_config.loop) {
      _currentIndex = 0;
    } else {
      _isPlaying = false;
    }
    _reportedPositionSec = 0;
    _reportedDurationSec = 0;
    _seekTargetSec = null;
    _seekDeltaSec = null;
    _bump();
  }

  void previousItem() {
    if (_items.isEmpty) return;
    if (_currentIndex > 0) {
      _currentIndex--;
    } else if (_config.loop) {
      _currentIndex = _items.length - 1;
    }
    _reportedPositionSec = 0;
    _reportedDurationSec = 0;
    _seekTargetSec = null;
    _seekDeltaSec = null;
    _bump();
  }

  void seekBy(double deltaSeconds) {
    _seekVersion++;
    _seekDeltaSec = deltaSeconds;
    _seekTargetSec = null;
    _bump();
  }

  void seekTo(double targetSeconds) {
    _seekVersion++;
    _seekTargetSec = targetSeconds.clamp(0, double.infinity);
    _seekDeltaSec = null;
    _reportedPositionSec = _seekTargetSec!;
    _bump();
  }

  void toggleMute() {
    _muted = !_muted;
    _bump();
  }

  void setVolume(double volume) {
    _volume = volume.clamp(0.0, 1.0);
    if (_volume > 0 && _muted) _muted = false;
    _bump();
  }

  void _bump() {
    _revision++;
    onStateChanged?.call();
  }

  void _pruneClients() {
    final cutoff = DateTime.now().subtract(const Duration(seconds: 10));
    _clients.removeWhere((_, seen) => seen.isBefore(cutoff));
  }

  int _activeClientCount() {
    _pruneClients();
    return _clients.length;
  }

  bool _isAuthorized(HttpRequest request) {
    if (!_config.pinEnabled) return true;
    final token = request.uri.queryParameters['t'] ??
        request.headers.value('x-deck-token') ??
        _cookieValue(request, 'deck_tok');
    return token != null && _authorizedTokens.contains(token);
  }

  String? _cookieValue(HttpRequest request, String name) {
    for (final c in request.cookies) {
      if (c.name == name) return c.value;
    }
    return null;
  }

  // ---- HTTP routing ----

  Future<void> _handleRequest(HttpRequest request) async {
    try {
      final method = request.method;
      if (method == 'OPTIONS') {
        request.response
          ..statusCode = HttpStatus.noContent
          ..headers.set('Access-Control-Allow-Origin', '*')
          ..headers.set('Access-Control-Allow-Methods', 'GET, HEAD, POST')
          ..headers.set('Access-Control-Allow-Headers', 'Content-Type, X-Deck-Token');
        await request.response.close();
        return;
      }

      final parts = request.uri.pathSegments;
      if (parts.isNotEmpty && parts.first == 'favicon.ico') {
        request.response.statusCode = HttpStatus.noContent;
        await request.response.close();
        return;
      }

      if (parts.length < 2 || parts[0] != _lane || parts[1] != pass) {
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
        return;
      }

      final tail = parts.sublist(2);

      // Unlock endpoint (no prior token required)
      if (tail.length == 1 && tail[0] == 'unlock' && method == 'POST') {
        await _handleUnlock(request);
        return;
      }

      // Main player HTML (serves PIN gate if locked)
      if (tail.isEmpty ||
          tail[0].isEmpty ||
          (tail.length == 1 && tail[0] == 'player')) {
        if (method != 'GET' && method != 'HEAD') {
          request.response.statusCode = HttpStatus.methodNotAllowed;
          await request.response.close();
          return;
        }
        if (!_isAuthorized(request)) {
          await _servePinGate(request);
        } else {
          await _servePlayerPage(request);
        }
        return;
      }

      // Protected API & media routes
      if (!_isAuthorized(request)) {
        request.response.statusCode = HttpStatus.unauthorized;
        await request.response.close();
        return;
      }

      if (tail.length == 1 && tail[0] == 'state' && method == 'GET') {
        await _serveState(request);
        return;
      }

      if (tail.length == 1 && tail[0] == 'report' && method == 'POST') {
        await _handleReport(request);
        return;
      }

      if (tail.length == 2 && tail[0] == 'media') {
        if (method != 'GET' && method != 'HEAD') {
          request.response.statusCode = HttpStatus.methodNotAllowed;
          await request.response.close();
          return;
        }
        final idx = int.tryParse(tail[1]);
        if (idx == null || idx < 0 || idx >= _items.length) {
          request.response.statusCode = HttpStatus.notFound;
          await request.response.close();
          return;
        }
        await _serveMediaRange(request, _items[idx]);
        return;
      }

      if (tail.length == 2 && tail[0] == 'sub') {
        final idx = int.tryParse(tail[1]);
        if (idx == null || idx < 0 || idx >= _items.length) {
          request.response.statusCode = HttpStatus.notFound;
          await request.response.close();
          return;
        }
        await _serveSubtitleVtt(request, _items[idx]);
        return;
      }

      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
    } catch (_) {
      try {
        request.response.statusCode = HttpStatus.internalServerError;
        await request.response.close();
      } catch (_) {}
    }
  }

  Future<void> _handleUnlock(HttpRequest request) async {
    final body = await utf8.decoder.bind(request).join();
    String? pin;
    try {
      final parsed = jsonDecode(body);
      if (parsed is Map<String, dynamic>) {
        pin = parsed['pin']?.toString().trim();
      }
    } catch (_) {}

    if (!_config.pinEnabled || pin == _config.pinCode) {
      final token = _generatePassphrase();
      _authorizedTokens.add(token);
      final payload = utf8.encode(jsonEncode({'ok': true, 'token': token}));
      request.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..headers.set('Set-Cookie', 'deck_tok=$token; Path=/$_lane/$pass/; SameSite=Lax')
        ..headers.contentLength = payload.length
        ..add(payload);
      await request.response.close();
      return;
    }

    final fail = utf8.encode(jsonEncode({'ok': false, 'error': 'Wrong PIN'}));
    request.response
      ..statusCode = HttpStatus.forbidden
      ..headers.contentType = ContentType.json
      ..headers.contentLength = fail.length
      ..add(fail);
    await request.response.close();
  }

  Future<void> _serveState(HttpRequest request) async {
    final cid = request.uri.queryParameters['cid'] ??
        request.connectionInfo?.remoteAddress.address ??
        'tv';
    final before = _activeClientCount();
    _clients[cid] = DateTime.now();
    if (_activeClientCount() != before) onStateChanged?.call();

    final data = {
      'revision': _revision,
      'currentIndex': _currentIndex,
      'isPlaying': _isPlaying,
      'muted': _muted,
      'volume': _volume,
      'seekVersion': _seekVersion,
      'seekTargetSec': _seekTargetSec,
      'seekDeltaSec': _seekDeltaSec,
      'slideSeconds': _config.slideSeconds,
      'transition': _config.transition.wireName,
      'loop': _config.loop,
      'showCaptions': _config.showCaptions,
      'expiresAtMs': _expiresAt?.millisecondsSinceEpoch,
      'items': [
        for (var i = 0; i < _items.length; i++)
          {
            'index': i,
            'id': _items[i].id,
            'title': _items[i].title,
            'kind': _items[i].kind.name,
            'hasSubtitle': _items[i].hasSubtitle,
            'mediaUrl': 'media/$i?v=${_items[i].id.hashCode}',
            'subUrl': _items[i].hasSubtitle ? 'sub/$i' : null,
          },
      ],
    };

    final bytes = utf8.encode(jsonEncode(data));
    request.response
      ..statusCode = HttpStatus.ok
      ..headers.contentType = ContentType.json
      ..headers.set('Cache-Control', 'no-store')
      ..headers.contentLength = bytes.length
      ..add(bytes);
    await request.response.close();
  }

  Future<void> _handleReport(HttpRequest request) async {
    final body = await utf8.decoder.bind(request).join();
    try {
      final json = jsonDecode(body);
      if (json is Map<String, dynamic>) {
        final cid = json['cid']?.toString() ??
            request.connectionInfo?.remoteAddress.address ??
            'tv';
        _clients[cid] = DateTime.now();

        final pos = (json['position'] as num?)?.toDouble();
        final dur = (json['duration'] as num?)?.toDouble();
        final ended = json['ended'] == true;
        final action = json['action']?.toString();

        var changed = false;
        if (pos != null && pos.isFinite) {
          if ((pos - _reportedPositionSec).abs() >= 0.4) {
            _reportedPositionSec = pos;
            changed = true;
          }
        }
        if (dur != null && dur.isFinite && dur >= 0) {
          if ((dur - _reportedDurationSec).abs() >= 0.4) {
            _reportedDurationSec = dur;
            changed = true;
          }
        }

        if (ended) {
          nextItem();
          changed = false;
        } else if (action == 'next') {
          nextItem();
          changed = false;
        } else if (action == 'prev') {
          previousItem();
          changed = false;
        } else if (action == 'toggle') {
          togglePlayPause();
          changed = false;
        } else if (action == 'jump') {
          final target = (json['index'] as num?)?.toInt();
          if (target != null) {
            jumpTo(target);
            changed = false;
          }
        }

        if (changed) onStateChanged?.call();
      }
    } catch (_) {}

    request.response.statusCode = HttpStatus.noContent;
    await request.response.close();
  }

  /// Streams media with full HTTP Range (`206 Partial Content`) support so
  /// TV browsers can smoothly play and scrub large videos and audio tracks.
  Future<void> _serveMediaRange(HttpRequest request, DeckItem item) async {
    final file = File(item.path);
    if (!await file.exists()) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }

    final totalLength = await file.length();
    final mime = lookupMimeType(file.path) ??
        switch (item.kind) {
          DeckMediaKind.photo => 'image/jpeg',
          DeckMediaKind.video => 'video/mp4',
          DeckMediaKind.audio => 'audio/mpeg',
        };

    final rangeHeader = request.headers.value(HttpHeaders.rangeHeader);
    int start = 0;
    int end = totalLength - 1;
    bool isPartial = false;

    if (rangeHeader != null && rangeHeader.startsWith('bytes=')) {
      final spec = rangeHeader.substring(6).split(',').first.trim();
      final bounds = spec.split('-');
      if (bounds.length == 2) {
        final rawStart = bounds[0].trim();
        final rawEnd = bounds[1].trim();
        if (rawStart.isEmpty && rawEnd.isNotEmpty) {
          final suffix = int.tryParse(rawEnd);
          if (suffix != null && suffix > 0) {
            start = (totalLength - suffix).clamp(0, totalLength - 1);
            isPartial = true;
          }
        } else {
          final parsedStart = int.tryParse(rawStart);
          final parsedEnd = rawEnd.isEmpty ? null : int.tryParse(rawEnd);
          if (parsedStart != null) {
            start = parsedStart;
            end = parsedEnd ?? (totalLength - 1);
            isPartial = true;
          }
        }
      }
    }

    if (totalLength == 0 || start < 0 || start >= totalLength || end < start) {
      request.response
        ..statusCode = HttpStatus.requestedRangeNotSatisfiable
        ..headers.set(HttpHeaders.contentRangeHeader, 'bytes */$totalLength');
      await request.response.close();
      return;
    }

    if (end >= totalLength) end = totalLength - 1;
    final contentLength = end - start + 1;

    request.response
      ..statusCode = isPartial ? HttpStatus.partialContent : HttpStatus.ok
      ..headers.contentType = ContentType.parse(mime)
      ..headers.set(HttpHeaders.acceptRangesHeader, 'bytes')
      ..headers.contentLength = contentLength
      ..headers.set('Cache-Control', 'no-cache');

    if (isPartial) {
      request.response.headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes $start-$end/$totalLength',
      );
    }

    if (request.method == 'HEAD') {
      await request.response.close();
      return;
    }

    try {
      await request.response.addStream(file.openRead(start, end + 1));
    } catch (_) {}
    await request.response.close();
  }

  /// Serves `.vtt` directly or converts `.srt` subtitles to WebVTT on the fly.
  Future<void> _serveSubtitleVtt(HttpRequest request, DeckItem item) async {
    final subPath = item.subtitlePath;
    if (subPath == null) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }
    final file = File(subPath);
    if (!await file.exists()) {
      request.response.statusCode = HttpStatus.notFound;
      await request.response.close();
      return;
    }

    final raw = await file.readAsString();
    final isVtt = p.extension(subPath).toLowerCase() == '.vtt' ||
        raw.trimLeft().startsWith('WEBVTT');
    final vtt = isVtt ? raw : _srtToWebVtt(raw);
    final bytes = utf8.encode(vtt);

    request.response
      ..statusCode = HttpStatus.ok
      ..headers.contentType = ContentType('text', 'vtt', charset: 'utf-8')
      ..headers.contentLength = bytes.length
      ..add(bytes);
    await request.response.close();
  }

  static String _srtToWebVtt(String srt) {
    final normalized = srt.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    // Convert SRT timestamps (00:01:23,456 --> 00:01:26,789) to WebVTT dots.
    final converted = normalized.replaceAllMapped(
      RegExp(r'(\d{2}:\d{2}:\d{2}),(\d{3})'),
      (m) => '${m.group(1)}.${m.group(2)}',
    );
    return 'WEBVTT\n\n$converted';
  }

  Future<void> _servePinGate(HttpRequest request) async {
    final html = '''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>ScreenDeck — Enter PIN</title>
<style>
  *{box-sizing:border-box}
  body{margin:0;min-height:100vh;display:flex;align-items:center;justify-content:center;
       background:#070B16;color:#F8FAFC;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif}
  .card{width:min(420px,92vw);background:#151D33;border:1px solid #273456;border-radius:24px;
        padding:36px 28px;text-align:center;box-shadow:0 24px 60px rgba(0,0,0,.5)}
  h1{margin:0 0 8px;font-size:1.8rem;letter-spacing:-.02em}
  p{margin:0 0 24px;color:#94A3B8;line-height:1.5}
  input{width:100%;font-size:2rem;letter-spacing:.5em;text-align:center;padding:14px 16px;
        border-radius:16px;border:2px solid #273456;background:#0B1020;color:#F8FAFC;outline:none}
  input:focus{border-color:#FF7A3D}
  button{margin-top:18px;width:100%;padding:15px;font-size:1.1rem;font-weight:700;border:none;
         border-radius:14px;background:#FF7A3D;color:#070B16;cursor:pointer}
  .err{margin-top:14px;color:#F87171;min-height:1.3em;font-weight:600}
</style>
</head>
<body>
  <div class="card">
    <h1>ScreenDeck</h1>
    <p>Enter the 4-digit PIN shown on your iPhone to start the TV viewer.</p>
    <form id="f">
      <input id="pin" type="tel" inputmode="numeric" maxlength="4" autocomplete="off" autofocus placeholder="••••">
      <button type="submit">Unlock TV Viewer</button>
    </form>
    <div id="err" class="err"></div>
  </div>
<script>
document.getElementById('f').addEventListener('submit', async (e) => {
  e.preventDefault();
  const pin = document.getElementById('pin').value.trim();
  const err = document.getElementById('err');
  err.textContent = '';
  try {
    const r = await fetch('unlock', {
      method: 'POST',
      headers: {'Content-Type': 'application/json'},
      body: JSON.stringify({pin})
    });
    const j = await r.json();
    if (j.ok) {
      window.location.href = '?t=' + encodeURIComponent(j.token);
    } else {
      err.textContent = j.error || 'Invalid PIN';
    }
  } catch (_) {
    err.textContent = 'Connection error. Try again.';
  }
});
</script>
</body>
</html>''';

    final bytes = utf8.encode(html);
    request.response
      ..statusCode = HttpStatus.ok
      ..headers.contentType = ContentType.html
      ..headers.contentLength = bytes.length;
    if (request.method == 'GET') request.response.add(bytes);
    await request.response.close();
  }

  Future<void> _servePlayerPage(HttpRequest request) async {
    final token = request.uri.queryParameters['t'] ?? '';
    final safeToken = jsonEncode(token);

    final html = '''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>ScreenDeck — TV Slideshow & Media Player</title>
<style>
  *{box-sizing:border-box}
  html,body{margin:0;height:100%;overflow:hidden;background:#070B16;color:#F8FAFC;
    font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",sans-serif}
  #stage{position:relative;width:100vw;height:100vh;display:flex;align-items:center;
    justify-content:center;background:#070B16;overflow:hidden}
  #photoWrap{position:absolute;inset:0;display:none;align-items:center;justify-content:center;overflow:hidden}
  #photoImg{max-width:100vw;max-height:100vh;object-fit:contain;opacity:0;
    transition:opacity .65s ease,transform .65s ease}
  #photoImg.show{opacity:1}
  #photoImg.fx-zoom{animation:kenburns 12s ease-in-out forwards}
  #photoImg.fx-slide{animation:slidein .55s ease-out forwards}
  @keyframes kenburns{from{transform:scale(1)}to{transform:scale(1.08)}}
  @keyframes slidein{from{transform:translateX(48px);opacity:0}to{transform:translateX(0);opacity:1}}
  #videoEl{display:none;width:100vw;height:100vh;background:#000;object-fit:contain}
  #audioStage{display:none;flex-direction:column;align-items:center;justify-content:center;
    gap:22px;padding:36px;text-align:center;max-width:720px}
  .eq{display:flex;align-items:flex-end;gap:10px;height:76px}
  .eq span{width:12px;border-radius:6px;background:linear-gradient(180deg,#FFB25E,#FF7A3D);
    animation:eq 1.1s ease-in-out infinite alternate}
  .eq span:nth-child(2){animation-delay:.18s}
  .eq span:nth-child(3){animation-delay:.36s}
  .eq span:nth-child(4){animation-delay:.54s}
  .eq span:nth-child(5){animation-delay:.72s}
  .eq.paused span{animation-play-state:paused;height:14px}
  @keyframes eq{from{height:14px}to{height:72px}}
  #audioTitle{font-size:2.1rem;font-weight:700;margin:0}
  #audioEl{width:min(520px,84vw)}
  .hud{position:fixed;left:0;right:0;z-index:20;padding:18px 28px;
    display:flex;align-items:center;justify-content:space-between;transition:opacity .35s ease}
  .hud.hidden{opacity:0;pointer-events:none}
  #topHud{top:0;background:linear-gradient(180deg,rgba(7,11,22,.85),transparent)}
  #bottomHud{bottom:0;background:linear-gradient(0deg,rgba(7,11,22,.9),transparent);gap:14px}
  .brand{display:flex;align-items:center;gap:10px;font-weight:700;letter-spacing:-.01em}
  .dot{width:10px;height:10px;border-radius:999px;background:#34D399;box-shadow:0 0 12px #34D399}
  .pill{background:rgba(21,29,51,.85);border:1px solid #273456;border-radius:999px;
    padding:7px 14px;font-size:.92rem;color:#CBD5E1}
  .controls{display:flex;align-items:center;gap:10px}
  .btn{background:#151D33;color:#F8FAFC;border:1px solid #273456;border-radius:12px;
    padding:10px 16px;font-size:.95rem;font-weight:600;cursor:pointer}
  .btn.primary{background:#FF7A3D;color:#070B16;border-color:#FF7A3D}
  #caption{font-size:1.25rem;font-weight:600;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;max-width:58vw}
  #slideBar{position:fixed;left:0;bottom:0;height:4px;background:#FF7A3D;width:0;z-index:30}
  #emptyMsg{color:#94A3B8;font-size:1.3rem;text-align:center;padding:24px}
  #tapOverlay{position:fixed;inset:0;z-index:40;display:none;align-items:center;justify-content:center;
    background:rgba(7,11,22,.78);backdrop-filter:blur(6px)}
</style>
</head>
<body>
<div id="stage">
  <div id="emptyMsg">Waiting for media from ScreenDeck on your iPhone…</div>
  <div id="photoWrap"><img id="photoImg" alt=""></div>
  <video id="videoEl" playsinline controls></video>
  <div id="audioStage">
    <div id="eq" class="eq"><span></span><span></span><span></span><span></span><span></span></div>
    <h2 id="audioTitle">Now Playing</h2>
    <audio id="audioEl" controls></audio>
  </div>
</div>

<div id="topHud" class="hud">
  <div class="brand"><span class="dot"></span> ScreenDeck TV</div>
  <div class="controls">
    <span id="counterPill" class="pill">0 / 0</span>
    <span id="statusPill" class="pill">Connecting…</span>
    <button class="btn" id="fsBtn">Fullscreen</button>
  </div>
</div>

<div id="bottomHud" class="hud">
  <div id="caption">Ready</div>
  <div class="controls">
    <button class="btn" id="prevBtn">Prev</button>
    <button class="btn primary" id="playBtn">Pause</button>
    <button class="btn" id="nextBtn">Next</button>
  </div>
</div>

<div id="slideBar"></div>

<div id="tapOverlay">
  <button class="btn primary" id="unlockPlayBtn" style="font-size:1.3rem;padding:18px 30px">
    Tap to Start TV Playback with Sound
  </button>
</div>

<script>
const TOKEN = $safeToken;
const CID = 'tv_' + Math.random().toString(36).slice(2, 10);
const qs = (extra) => {
  const p = new URLSearchParams(extra || {});
  if (TOKEN) p.set('t', TOKEN);
  return '?' + p.toString();
};

const photoWrap = document.getElementById('photoWrap');
const photoImg = document.getElementById('photoImg');
const videoEl = document.getElementById('videoEl');
const audioStage = document.getElementById('audioStage');
const audioEl = document.getElementById('audioEl');
const audioTitle = document.getElementById('audioTitle');
const eq = document.getElementById('eq');
const emptyMsg = document.getElementById('emptyMsg');
const counterPill = document.getElementById('counterPill');
const statusPill = document.getElementById('statusPill');
const caption = document.getElementById('caption');
const playBtn = document.getElementById('playBtn');
const slideBar = document.getElementById('slideBar');
const topHud = document.getElementById('topHud');
const bottomHud = document.getElementById('bottomHud');
const tapOverlay = document.getElementById('tapOverlay');

let state = null;
let loadedKey = '';
let lastSeekVersion = -1;
let slideTimer = null;
let slideStartMs = 0;
let slideRaf = null;
let hudTimer = null;

function wakeHud() {
  topHud.classList.remove('hidden');
  bottomHud.classList.remove('hidden');
  clearTimeout(hudTimer);
  hudTimer = setTimeout(() => {
    if (state && state.isPlaying) {
      topHud.classList.add('hidden');
      bottomHud.classList.add('hidden');
    }
  }, 4200);
}
window.addEventListener('mousemove', wakeHud);
window.addEventListener('click', wakeHud);
window.addEventListener('keydown', (e) => {
  wakeHud();
  if (e.key === 'ArrowRight') report({action:'next'});
  else if (e.key === 'ArrowLeft') report({action:'prev'});
  else if (e.key === ' ') { e.preventDefault(); report({action:'toggle'}); }
  else if (e.key === 'f' || e.key === 'F') toggleFs();
});

function toggleFs() {
  if (!document.fullscreenElement) {
    document.documentElement.requestFullscreen?.().catch(()=>{});
  } else {
    document.exitFullscreen?.().catch(()=>{});
  }
}
document.getElementById('fsBtn').onclick = toggleFs;
document.getElementById('prevBtn').onclick = () => report({action:'prev'});
document.getElementById('nextBtn').onclick = () => report({action:'next'});
document.getElementById('playBtn').onclick = () => report({action:'toggle'});
document.getElementById('unlockPlayBtn').onclick = () => {
  tapOverlay.style.display = 'none';
  tryPlayActive();
};

async function report(extra) {
  const active = activeMediaEl();
  const payload = Object.assign({
    cid: CID,
    position: active ? (active.currentTime || 0) : 0,
    duration: active && isFinite(active.duration) ? active.duration : 0
  }, extra || {});
  try {
    await fetch('report' + qs(), {
      method: 'POST',
      headers: {'Content-Type': 'application/json'},
      body: JSON.stringify(payload)
    });
  } catch (_) {}
}

function activeMediaEl() {
  if (!state || !state.items || !state.items.length) return null;
  const item = state.items[state.currentIndex];
  if (!item) return null;
  if (item.kind === 'video') return videoEl;
  if (item.kind === 'audio') return audioEl;
  return null;
}

function tryPlayActive() {
  const el = activeMediaEl();
  if (!el) return;
  const p = el.play();
  if (p && p.catch) {
    p.catch(() => { tapOverlay.style.display = 'flex'; });
  }
}

function clearSlideTimer() {
  clearTimeout(slideTimer);
  slideTimer = null;
  cancelAnimationFrame(slideRaf);
  slideRaf = null;
  slideBar.style.width = '0%';
}

function scheduleSlideAdvance() {
  clearSlideTimer();
  if (!state || !state.isPlaying) return;
  const item = state.items[state.currentIndex];
  if (!item || item.kind !== 'photo') return;
  const ms = Math.max(3, state.slideSeconds || 7) * 1000;
  slideStartMs = performance.now();
  const tick = (now) => {
    const pct = Math.min(100, ((now - slideStartMs) / ms) * 100);
    slideBar.style.width = pct + '%';
    if (pct < 100) slideRaf = requestAnimationFrame(tick);
  };
  slideRaf = requestAnimationFrame(tick);
  slideTimer = setTimeout(() => {
    report({ended: true});
  }, ms);
}

videoEl.addEventListener('ended', () => report({ended: true}));
audioEl.addEventListener('ended', () => report({ended: true}));

function applyState(next) {
  const prev = state;
  state = next;
  const items = state.items || [];
  if (!items.length) {
    clearSlideTimer();
    photoWrap.style.display = 'none';
    videoEl.style.display = 'none';
    videoEl.pause();
    audioStage.style.display = 'none';
    audioEl.pause();
    emptyMsg.style.display = 'block';
    counterPill.textContent = '0 / 0';
    caption.textContent = 'Add photos or videos on your iPhone';
    return;
  }

  emptyMsg.style.display = 'none';
  const item = items[state.currentIndex] || items[0];
  counterPill.textContent = (state.currentIndex + 1) + ' / ' + items.length;
  statusPill.textContent = state.isPlaying ? 'Playing' : 'Paused';
  playBtn.textContent = state.isPlaying ? 'Pause' : 'Play';
  caption.textContent = state.showCaptions ? item.title : '';

  const key = item.id + '|' + state.currentIndex + '|' + (item.subUrl || '');
  const itemChanged = key !== loadedKey;

  if (itemChanged) {
    loadedKey = key;
    clearSlideTimer();
    videoEl.pause();
    audioEl.pause();
    photoWrap.style.display = 'none';
    videoEl.style.display = 'none';
    audioStage.style.display = 'none';

    const mediaSrc = item.mediaUrl + (TOKEN ? '&t=' + encodeURIComponent(TOKEN) : '');

    if (item.kind === 'photo') {
      photoWrap.style.display = 'flex';
      photoImg.className = '';
      photoImg.onload = () => {
        photoImg.classList.add('show');
        if (state.transition === 'zoom') photoImg.classList.add('fx-zoom');
        else if (state.transition === 'slide') photoImg.classList.add('fx-slide');
      };
      photoImg.style.transition = state.transition === 'cut' ? 'none' : 'opacity .65s ease,transform .65s ease';
      photoImg.src = mediaSrc;
      scheduleSlideAdvance();
    } else if (item.kind === 'video') {
      videoEl.style.display = 'block';
      while (videoEl.firstChild) videoEl.removeChild(videoEl.firstChild);
      videoEl.src = mediaSrc;
      if (item.subUrl) {
        const track = document.createElement('track');
        track.kind = 'subtitles';
        track.label = 'Subtitles';
        track.srclang = 'en';
        track.default = true;
        track.src = item.subUrl + qs();
        videoEl.appendChild(track);
      }
      videoEl.muted = !!state.muted;
      videoEl.volume = typeof state.volume === 'number' ? state.volume : 1;
      if (state.isPlaying) tryPlayActive();
    } else {
      audioStage.style.display = 'flex';
      audioTitle.textContent = item.title;
      audioEl.src = mediaSrc;
      audioEl.muted = !!state.muted;
      audioEl.volume = typeof state.volume === 'number' ? state.volume : 1;
      eq.classList.toggle('paused', !state.isPlaying);
      if (state.isPlaying) tryPlayActive();
    }
    wakeHud();
  } else {
    // Same item: apply remote commands (play/pause, volume, mute, slide speed, seek)
    if (item.kind === 'photo') {
      const speedChanged = prev && prev.slideSeconds !== state.slideSeconds;
      const playChanged = prev && prev.isPlaying !== state.isPlaying;
      if (playChanged || speedChanged) {
        if (state.isPlaying) scheduleSlideAdvance();
        else clearSlideTimer();
      }
    } else {
      const el = activeMediaEl();
      if (el) {
        el.muted = !!state.muted;
        if (typeof state.volume === 'number') el.volume = state.volume;
        if (state.isPlaying && el.paused) tryPlayActive();
        else if (!state.isPlaying && !el.paused) el.pause();
        if (item.kind === 'audio') eq.classList.toggle('paused', !state.isPlaying);
      }
    }
  }

  // Handle explicit seek commands from phone remote
  if (state.seekVersion !== lastSeekVersion) {
    lastSeekVersion = state.seekVersion;
    const el = activeMediaEl();
    if (el && prev !== null) {
      if (typeof state.seekTargetSec === 'number') {
        el.currentTime = Math.max(0, state.seekTargetSec);
      } else if (typeof state.seekDeltaSec === 'number') {
        el.currentTime = Math.max(0, (el.currentTime || 0) + state.seekDeltaSec);
      }
    }
  }
}

async function poll() {
  try {
    const r = await fetch('state' + qs({cid: CID}), {cache: 'no-store'});
    if (r.status === 401) { window.location.reload(); return; }
    if (r.ok) {
      const data = await r.json();
      if (!state || data.revision !== state.revision) {
        applyState(data);
      }
    }
  } catch (_) {
    statusPill.textContent = 'Reconnecting…';
  }
}

setInterval(poll, 750);
setInterval(() => {
  const el = activeMediaEl();
  if (el && !el.paused) report({});
}, 1500);
poll();
wakeHud();
</script>
</body>
</html>''';

    final bytes = utf8.encode(html);
    request.response
      ..statusCode = HttpStatus.ok
      ..headers.contentType = ContentType.html
      ..headers.contentLength = bytes.length;
    if (request.method == 'GET') request.response.add(bytes);
    await request.response.close();
  }
}
