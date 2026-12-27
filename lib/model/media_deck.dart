import 'dart:io';

import 'package:mime/mime.dart';
import 'package:path/path.dart' as p;

enum DeckMediaKind { photo, video, audio }

enum SlideTransitionStyle {
  fade('Fade', 'fade'),
  zoom('Ken Burns', 'zoom'),
  slide('Slide', 'slide'),
  cut('Instant', 'cut');

  const SlideTransitionStyle(this.label, this.wireName);

  final String label;
  final String wireName;

  static SlideTransitionStyle fromWire(String? raw) {
    return SlideTransitionStyle.values.firstWhere(
      (s) => s.wireName == raw,
      orElse: () => SlideTransitionStyle.fade,
    );
  }
}

DeckMediaKind detectMediaKind(String filePath) {
  final mime = lookupMimeType(filePath)?.toLowerCase() ?? '';
  if (mime.startsWith('image/')) return DeckMediaKind.photo;
  if (mime.startsWith('video/')) return DeckMediaKind.video;
  if (mime.startsWith('audio/')) return DeckMediaKind.audio;

  final ext = p.extension(filePath).toLowerCase();
  const photoExts = {
    '.jpg',
    '.jpeg',
    '.png',
    '.gif',
    '.webp',
    '.heic',
    '.heif',
    '.bmp',
    '.avif',
  };
  const audioExts = {'.mp3', '.m4a', '.aac', '.wav', '.flac', '.ogg', '.opus'};
  if (photoExts.contains(ext)) return DeckMediaKind.photo;
  if (audioExts.contains(ext)) return DeckMediaKind.audio;
  return DeckMediaKind.video;
}

class DeckItem {
  const DeckItem({
    required this.id,
    required this.path,
    required this.title,
    required this.kind,
    required this.sizeBytes,
    this.subtitlePath,
  });

  factory DeckItem.fromPath(String filePath, {String? subtitlePath}) {
    final file = File(filePath);
    final size = file.existsSync() ? file.lengthSync() : 0;
    final name = p.basenameWithoutExtension(filePath);
    return DeckItem(
      id: '${filePath.hashCode}_${DateTime.now().microsecondsSinceEpoch}',
      path: filePath,
      title: name.isEmpty ? p.basename(filePath) : name,
      kind: detectMediaKind(filePath),
      sizeBytes: size,
      subtitlePath: subtitlePath,
    );
  }

  factory DeckItem.fromJson(Map<String, dynamic> json) {
    final path = (json['path'] as String?) ?? '';
    return DeckItem(
      id: (json['id'] as String?) ?? '${path.hashCode}',
      path: path,
      title: (json['title'] as String?) ?? p.basenameWithoutExtension(path),
      kind: DeckMediaKind.values.firstWhere(
        (k) => k.name == json['kind'],
        orElse: () => detectMediaKind(path),
      ),
      sizeBytes: (json['sizeBytes'] as int?) ?? 0,
      subtitlePath: json['subtitlePath'] as String?,
    );
  }

  final String id;
  final String path;
  final String title;
  final DeckMediaKind kind;
  final int sizeBytes;
  final String? subtitlePath;

  bool get exists => File(path).existsSync();
  bool get hasSubtitle =>
      subtitlePath != null &&
      subtitlePath!.isNotEmpty &&
      File(subtitlePath!).existsSync();

  DeckItem copyWith({String? title, String? subtitlePath, bool clearSub = false}) {
    return DeckItem(
      id: id,
      path: path,
      title: title ?? this.title,
      kind: kind,
      sizeBytes: sizeBytes,
      subtitlePath: clearSub ? null : (subtitlePath ?? this.subtitlePath),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'path': path,
        'title': title,
        'kind': kind.name,
        'sizeBytes': sizeBytes,
        'subtitlePath': subtitlePath,
      };
}

class DeckSessionConfig {
  const DeckSessionConfig({
    this.slideSeconds = 7,
    this.transition = SlideTransitionStyle.fade,
    this.loop = true,
    this.showCaptions = true,
    this.pinEnabled = false,
    this.pinCode = '4829',
    this.expiryMinutes = 60,
  });

  factory DeckSessionConfig.fromJson(Map<String, dynamic> json) {
    return DeckSessionConfig(
      slideSeconds: ((json['slideSeconds'] as int?) ?? 7).clamp(3, 30),
      transition: SlideTransitionStyle.fromWire(json['transition'] as String?),
      loop: (json['loop'] as bool?) ?? true,
      showCaptions: (json['showCaptions'] as bool?) ?? true,
      pinEnabled: (json['pinEnabled'] as bool?) ?? false,
      pinCode: (json['pinCode'] as String?) ?? '4829',
      expiryMinutes: (json['expiryMinutes'] as int?) ?? 60,
    );
  }

  final int slideSeconds;
  final SlideTransitionStyle transition;
  final bool loop;
  final bool showCaptions;
  final bool pinEnabled;
  final String pinCode;

  /// 0 means no automatic expiry.
  final int expiryMinutes;

  DeckSessionConfig copyWith({
    int? slideSeconds,
    SlideTransitionStyle? transition,
    bool? loop,
    bool? showCaptions,
    bool? pinEnabled,
    String? pinCode,
    int? expiryMinutes,
  }) {
    return DeckSessionConfig(
      slideSeconds: slideSeconds ?? this.slideSeconds,
      transition: transition ?? this.transition,
      loop: loop ?? this.loop,
      showCaptions: showCaptions ?? this.showCaptions,
      pinEnabled: pinEnabled ?? this.pinEnabled,
      pinCode: pinCode ?? this.pinCode,
      expiryMinutes: expiryMinutes ?? this.expiryMinutes,
    );
  }

  Map<String, dynamic> toJson() => {
        'slideSeconds': slideSeconds,
        'transition': transition.wireName,
        'loop': loop,
        'showCaptions': showCaptions,
        'pinEnabled': pinEnabled,
        'pinCode': pinCode,
        'expiryMinutes': expiryMinutes,
      };
}

class SavedPlaylist {
  const SavedPlaylist({
    required this.id,
    required this.name,
    required this.createdAtMs,
    required this.items,
    required this.config,
  });

  factory SavedPlaylist.fromJson(Map<String, dynamic> json) {
    final rawItems = (json['items'] as List<dynamic>?) ?? const [];
    return SavedPlaylist(
      id: (json['id'] as String?) ?? '${DateTime.now().millisecondsSinceEpoch}',
      name: (json['name'] as String?) ?? 'Untitled Deck',
      createdAtMs:
          (json['createdAtMs'] as int?) ?? DateTime.now().millisecondsSinceEpoch,
      items: rawItems
          .whereType<Map<String, dynamic>>()
          .map(DeckItem.fromJson)
          .toList(),
      config: json['config'] is Map<String, dynamic>
          ? DeckSessionConfig.fromJson(json['config'] as Map<String, dynamic>)
          : const DeckSessionConfig(),
    );
  }

  final String id;
  final String name;
  final int createdAtMs;
  final List<DeckItem> items;
  final DeckSessionConfig config;

  int get photoCount =>
      items.where((e) => e.kind == DeckMediaKind.photo).length;
  int get videoCount =>
      items.where((e) => e.kind == DeckMediaKind.video).length;
  int get audioCount =>
      items.where((e) => e.kind == DeckMediaKind.audio).length;

  SavedPlaylist copyWith({
    String? name,
    List<DeckItem>? items,
    DeckSessionConfig? config,
  }) {
    return SavedPlaylist(
      id: id,
      name: name ?? this.name,
      createdAtMs: createdAtMs,
      items: items ?? this.items,
      config: config ?? this.config,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'createdAtMs': createdAtMs,
        'items': items.map((e) => e.toJson()).toList(),
        'config': config.toJson(),
      };
}

class SessionHistoryEntry {
  const SessionHistoryEntry({
    required this.startedAtMs,
    required this.itemCount,
    required this.summary,
    required this.durationSeconds,
  });

  factory SessionHistoryEntry.fromJson(Map<String, dynamic> json) {
    return SessionHistoryEntry(
      startedAtMs: (json['startedAtMs'] as int?) ?? 0,
      itemCount: (json['itemCount'] as int?) ?? 0,
      summary: (json['summary'] as String?) ?? '',
      durationSeconds: (json['durationSeconds'] as int?) ?? 0,
    );
  }

  final int startedAtMs;
  final int itemCount;
  final String summary;
  final int durationSeconds;

  Map<String, dynamic> toJson() => {
        'startedAtMs': startedAtMs,
        'itemCount': itemCount,
        'summary': summary,
        'durationSeconds': durationSeconds,
      };
}

String formatBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB'];
  double value = bytes.toDouble();
  var i = 0;
  while (value >= 1024 && i < units.length - 1) {
    value /= 1024;
    i++;
  }
  return i == 0
      ? '${value.toInt()} ${units[i]}'
      : '${value.toStringAsFixed(1)} ${units[i]}';
}

String formatClock(double seconds) {
  if (!seconds.isFinite || seconds < 0) return '0:00';
  final total = seconds.floor();
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  final ss = s.toString().padLeft(2, '0');
  if (h > 0) {
    return '$h:${m.toString().padLeft(2, '0')}:$ss';
  }
  return '$m:$ss';
}
