import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../ads/ads_actions.dart';
import '../brand/ink.dart';
import '../model/media_deck.dart';
import '../state/deck_controller.dart';

class StudioTab extends StatefulWidget {
  const StudioTab({super.key, required this.onOpenRemote});

  final VoidCallback onOpenRemote;

  @override
  State<StudioTab> createState() => _StudioTabState();
}

class _StudioTabState extends State<StudioTab> {
  final DeckController _deck = DeckController.instance;

  Future<void> _pickMedia(FileType type) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        allowMultiple: true,
        type: type,
      );
      if (!mounted || result == null) return;
      final paths = result.files
          .map((f) => f.path)
          .whereType<String>()
          .where((s) => s.isNotEmpty)
          .toList();
      _deck.addPaths(paths);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not pick media ($e)')),
      );
    }
  }

  Future<void> _pickSubtitle(DeckItem item) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        allowMultiple: false,
        type: FileType.custom,
        allowedExtensions: const ['srt', 'vtt'],
      );
      if (!mounted || result == null) return;
      final path = result.files.single.path;
      if (path != null && path.isNotEmpty) {
        _deck.attachSubtitle(item.id, path);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Attached ${p.basename(path)}')),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not load subtitle ($e)')),
      );
    }
  }

  void _startOrOpenRemote() {
    if (_deck.isLive) {
      widget.onOpenRemote();
      return;
    }
    AdsActions.showRewardedThen(() async {
      final started = await _deck.startSession();
      if (!mounted) return;
      if (started) {
        widget.onOpenRemote();
      }
    });
  }

  Future<void> _promptSavePlaylist() async {
    final nameCtrl = TextEditingController(
      text: _defaultPlaylistName(),
    );
    final savedName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Pigment.card,
        title: const Text('Save as Playlist'),
        content: TextField(
          controller: nameCtrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Playlist name',
            hintText: 'e.g. Weekend Photos',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, nameCtrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    if (savedName == null || savedName.isEmpty || !mounted) return;
    await _deck.saveCurrentAsPlaylist(savedName);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Saved "$savedName" to Playlists')),
    );
  }

  String _defaultPlaylistName() {
    final photos =
        _deck.queue.where((e) => e.kind == DeckMediaKind.photo).length;
    final videos =
        _deck.queue.where((e) => e.kind == DeckMediaKind.video).length;
    if (photos > 0 && videos == 0) return 'Photo Slideshow ($photos)';
    if (videos > 0 && photos == 0) return 'Movie Queue ($videos)';
    return 'TV Mix (${_deck.queue.length})';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _deck,
      builder: (context, _) {
        final queue = _deck.queue;
        final cfg = _deck.config;
        final live = _deck.isLive;
        final snap = _deck.playback;

        return ListView(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 28),
          children: [
            _HeroCard(
              isLive: live,
              connectedTvs: snap?.connectedTvCount ?? 0,
              queueCount: queue.length,
              onOpenRemote: widget.onOpenRemote,
            ),
            const SizedBox(height: 16),

            // Quick-add studio buttons
            Row(
              children: [
                Expanded(
                  child: _QuickAddTile(
                    icon: Icons.photo_library_rounded,
                    accent: Pigment.olive,
                    title: 'Add Photos',
                    subtitle: 'Slideshow album',
                    onTap: () => _pickMedia(FileType.image),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _QuickAddTile(
                    icon: Icons.movie_creation_rounded,
                    accent: Pigment.clay,
                    title: 'Video & Audio',
                    subtitle: 'Seekable stream',
                    onTap: () => _pickMedia(FileType.media),
                  ),
                ),
              ],
            ),

            if (_deck.error != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Pigment.danger.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: Pigment.danger.withValues(alpha: 0.4),
                  ),
                ),
                child: Text(
                  _deck.error!,
                  style: const TextStyle(color: Pigment.ink, height: 1.35),
                ),
              ),
            ],

            const SizedBox(height: 20),
            Row(
              children: [
                Text(
                  'Media Queue (${queue.length})',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                if (queue.isNotEmpty) ...[
                  TextButton.icon(
                    onPressed: _promptSavePlaylist,
                    icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                    label: const Text('Save'),
                  ),
                  TextButton(
                    onPressed: _deck.clearQueue,
                    child: const Text('Clear'),
                  ),
                ],
              ],
            ),

            if (queue.isEmpty)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 28,
                ),
                decoration: BoxDecoration(
                  color: Pigment.card,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: Pigment.mist),
                ),
                child: const Column(
                  children: [
                    Icon(
                      Icons.slideshow_rounded,
                      size: 40,
                      color: Pigment.mute,
                    ),
                    SizedBox(height: 10),
                    Text(
                      'Build your TV slideshow or media queue',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 15,
                      ),
                    ),
                    SizedBox(height: 6),
                    Text(
                      'Pick photos for a fullscreen slideshow or add videos and music to stream directly to your TV browser.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Pigment.mute,
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              )
            else
              ReorderableListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                itemCount: queue.length,
                onReorder: _deck.reorderItem,
                itemBuilder: (context, index) {
                  final item = queue[index];
                  final isCurrent = live && snap?.currentIndex == index;
                  return _QueueRow(
                    key: ValueKey(item.id),
                    index: index,
                    item: item,
                    isCurrent: isCurrent,
                    onTap: live ? () => _deck.jumpTo(index) : null,
                    onSubtitleTap: item.kind == DeckMediaKind.video
                        ? () => item.hasSubtitle
                            ? _deck.removeSubtitle(item.id)
                            : _pickSubtitle(item)
                        : null,
                    onDelete: () => _deck.removeItemAt(index),
                  );
                },
              ),

            const SizedBox(height: 20),
            const Text(
              'Slideshow & Session Controls',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            _ControlsCard(
              config: cfg,
              onChanged: _deck.updateConfig,
              onRegeneratePin: _deck.regeneratePin,
            ),

            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: (_deck.isStarting || (!live && queue.isEmpty))
                    ? null
                    : _startOrOpenRemote,
                icon: Icon(
                  live
                      ? Icons.settings_remote_rounded
                      : Icons.play_circle_fill_rounded,
                ),
                label: Text(
                  _deck.isStarting
                      ? 'Starting TV Viewer…'
                      : live
                          ? 'Open Live TV Remote'
                          : 'Start TV Slideshow & Player',
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _HeroCard extends StatelessWidget {
  const _HeroCard({
    required this.isLive,
    required this.connectedTvs,
    required this.queueCount,
    required this.onOpenRemote,
  });

  final bool isLive;
  final int connectedTvs;
  final int queueCount;
  final VoidCallback onOpenRemote;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isLive
              ? [const Color(0xFF10312B), const Color(0xFF14243D)]
              : [Pigment.moss, const Color(0xFF281F3D)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: isLive
              ? Pigment.live.withValues(alpha: 0.45)
              : Pigment.mist,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: (isLive ? Pigment.live : Pigment.olive)
                      .withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isLive ? Icons.sensors_rounded : Icons.tv_rounded,
                      size: 14,
                      color: isLive ? Pigment.live : Pigment.olive,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      isLive
                          ? (connectedTvs > 0
                              ? 'LIVE · $connectedTvs TV CONNECTED'
                              : 'LIVE · WAITING FOR TV')
                          : 'TV SLIDESHOW STUDIO',
                      style: TextStyle(
                        color: isLive ? Pigment.live : Pigment.olive,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.7,
                      ),
                    ),
                  ],
                ),
              ),
              const Spacer(),
              if (isLive)
                TextButton(
                  onPressed: onOpenRemote,
                  style: TextButton.styleFrom(
                    foregroundColor: Pigment.live,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  child: const Text('Remote →'),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            isLive
                ? 'Your TV player is live on Wi-Fi'
                : 'Stream slideshows & media to any TV',
            style: const TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w700,
              height: 1.18,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            isLive
                ? '$queueCount item${queueCount == 1 ? '' : 's'} queued. Use the Remote tab to play, pause, seek, or switch slides in real time.'
                : 'Create fullscreen photo slideshows, stream seekable video with .srt subtitles, and control playback from your iPhone.',
            style: const TextStyle(
              color: Color(0xFFCBD5E1),
              fontSize: 13.5,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickAddTile extends StatelessWidget {
  const _QuickAddTile({
    required this.icon,
    required this.accent,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color accent;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Pigment.card,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Pigment.mist),
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: accent, size: 22),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Pigment.mute,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _QueueRow extends StatelessWidget {
  const _QueueRow({
    super.key,
    required this.index,
    required this.item,
    required this.isCurrent,
    required this.onTap,
    required this.onSubtitleTap,
    required this.onDelete,
  });

  final int index;
  final DeckItem item;
  final bool isCurrent;
  final VoidCallback? onTap;
  final VoidCallback? onSubtitleTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final (icon, badgeColor, label) = switch (item.kind) {
      DeckMediaKind.photo => (Icons.image_rounded, Pigment.olive, 'PHOTO'),
      DeckMediaKind.video => (Icons.videocam_rounded, Pigment.clay, 'VIDEO'),
      DeckMediaKind.audio => (Icons.music_note_rounded, Pigment.live, 'AUDIO'),
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: isCurrent ? Pigment.cardElevated : Pigment.card,
        borderRadius: BorderRadius.circular(15),
        child: InkWell(
          borderRadius: BorderRadius.circular(15),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(15),
              border: Border.all(
                color: isCurrent ? Pigment.olive : Pigment.mist,
              ),
            ),
            child: Row(
              children: [
                ReorderableDragStartListener(
                  index: index,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4),
                    child: Icon(
                      Icons.drag_indicator_rounded,
                      color: Pigment.mute,
                      size: 20,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: badgeColor.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, color: badgeColor, size: 19),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$label · ${formatBytes(item.sizeBytes)}${item.hasSubtitle ? ' · CC' : ''}',
                        style: const TextStyle(
                          color: Pigment.mute,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                if (onSubtitleTap != null)
                  IconButton(
                    tooltip: item.hasSubtitle
                        ? 'Remove subtitle'
                        : 'Attach .srt / .vtt subtitle',
                    onPressed: onSubtitleTap,
                    icon: Icon(
                      item.hasSubtitle
                          ? Icons.closed_caption_rounded
                          : Icons.closed_caption_off_rounded,
                      color: item.hasSubtitle ? Pigment.live : Pigment.mute,
                      size: 21,
                    ),
                  ),
                IconButton(
                  tooltip: 'Remove',
                  onPressed: onDelete,
                  icon: const Icon(
                    Icons.close_rounded,
                    color: Pigment.mute,
                    size: 19,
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

class _ControlsCard extends StatelessWidget {
  const _ControlsCard({
    required this.config,
    required this.onChanged,
    required this.onRegeneratePin,
  });

  final DeckSessionConfig config;
  final ValueChanged<DeckSessionConfig> onChanged;
  final VoidCallback onRegeneratePin;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Pigment.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Pigment.mist),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text(
                'Photo slide timer',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              Text(
                '${config.slideSeconds}s',
                style: const TextStyle(
                  color: Pigment.olive,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          Slider(
            value: config.slideSeconds.toDouble(),
            min: 3,
            max: 30,
            divisions: 27,
            onChanged: (v) =>
                onChanged(config.copyWith(slideSeconds: v.round())),
          ),
          const SizedBox(height: 4),
          const Text(
            'Transition effect',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final style in SlideTransitionStyle.values)
                ChoiceChip(
                  label: Text(style.label),
                  selected: config.transition == style,
                  onSelected: (_) =>
                      onChanged(config.copyWith(transition: style)),
                ),
            ],
          ),
          const Divider(height: 24),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Loop slideshow & queue',
                  style: TextStyle(fontWeight: FontWeight.w500),
                ),
              ),
              Switch(
                value: config.loop,
                onChanged: (v) => onChanged(config.copyWith(loop: v)),
              ),
            ],
          ),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Show title captions on TV',
                  style: TextStyle(fontWeight: FontWeight.w500),
                ),
              ),
              Switch(
                value: config.showCaptions,
                onChanged: (v) => onChanged(config.copyWith(showCaptions: v)),
              ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Require 4-digit PIN on TV',
                      style: TextStyle(fontWeight: FontWeight.w500),
                    ),
                    if (config.pinEnabled)
                      Text(
                        'Active PIN: ${config.pinCode}',
                        style: const TextStyle(
                          color: Pigment.clay,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                  ],
                ),
              ),
              if (config.pinEnabled)
                IconButton(
                  tooltip: 'New PIN',
                  onPressed: onRegeneratePin,
                  icon: const Icon(Icons.refresh_rounded, size: 20),
                ),
              Switch(
                value: config.pinEnabled,
                onChanged: (v) => onChanged(config.copyWith(pinEnabled: v)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Auto-expire session',
                  style: TextStyle(fontWeight: FontWeight.w500),
                ),
              ),
              DropdownButton<int>(
                value: config.expiryMinutes,
                dropdownColor: Pigment.cardElevated,
                underline: const SizedBox.shrink(),
                items: const [
                  DropdownMenuItem(value: 0, child: Text('Off')),
                  DropdownMenuItem(value: 15, child: Text('15 min')),
                  DropdownMenuItem(value: 30, child: Text('30 min')),
                  DropdownMenuItem(value: 60, child: Text('1 hour')),
                  DropdownMenuItem(value: 120, child: Text('2 hours')),
                ],
                onChanged: (v) {
                  if (v != null) onChanged(config.copyWith(expiryMinutes: v));
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}
