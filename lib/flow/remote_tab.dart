import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../brand/ink.dart';
import '../model/media_deck.dart';
import '../state/deck_controller.dart';

class RemoteTab extends StatefulWidget {
  const RemoteTab({super.key, required this.onGoToStudio});

  final VoidCallback onGoToStudio;

  @override
  State<RemoteTab> createState() => _RemoteTabState();
}

class _RemoteTabState extends State<RemoteTab> {
  final DeckController _deck = DeckController.instance;
  Timer? _clockTicker;

  @override
  void initState() {
    super.initState();
    _clockTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && _deck.isLive && _deck.playback?.expiresAt != null) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _clockTicker?.cancel();
    super.dispose();
  }

  Future<void> _copyUrl(String url) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('TV viewer link copied')),
    );
  }

  String _expiryText(DateTime? expiresAt) {
    if (expiresAt == null) return 'No timer';
    final left = expiresAt.difference(DateTime.now());
    if (left.isNegative) return 'Expiring…';
    final mins = left.inMinutes;
    final secs = left.inSeconds % 60;
    return '${mins}m ${secs.toString().padLeft(2, '0')}s left';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _deck,
      builder: (context, _) {
        final live = _deck.isLive;
        final snap = _deck.playback;
        final current = _deck.currentItem;
        final url = _deck.tvUrl;

        if (!live || snap == null || url == null) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      color: Pigment.card,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: Pigment.mist),
                    ),
                    child: const Icon(
                      Icons.settings_remote_rounded,
                      size: 36,
                      color: Pigment.olive,
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'No active TV session',
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Pick photos, videos, or music in Studio and tap Start TV Slideshow & Player to activate your live remote.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Pigment.mute, height: 1.45),
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: widget.onGoToStudio,
                    icon: const Icon(Icons.slideshow_rounded),
                    label: const Text('Go to Studio'),
                  ),
                ],
              ),
            ),
          );
        }

        final isTimedMedia =
            current != null && current.kind != DeckMediaKind.photo;
        final duration = snap.reportedDurationSec;
        final position =
            duration > 0 ? snap.reportedPositionSec.clamp(0.0, duration) : 0.0;

        return ListView(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 28),
          children: [
            // Live status strip
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: Pigment.card,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: snap.connectedTvCount > 0
                      ? Pigment.live.withValues(alpha: 0.5)
                      : Pigment.mist,
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.circle,
                    size: 10,
                    color: snap.connectedTvCount > 0
                        ? Pigment.live
                        : Pigment.clay,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      snap.connectedTvCount > 0
                          ? '${snap.connectedTvCount} TV viewer${snap.connectedTvCount == 1 ? '' : 's'} connected'
                          : 'Waiting for TV browser to open the link…',
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  Text(
                    _expiryText(snap.expiresAt),
                    style: const TextStyle(color: Pigment.mute, fontSize: 12),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 14),

            // Now Playing & Transport Deck
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Pigment.card,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: Pigment.mist),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        'NOW ON TV · ${snap.currentIndex + 1} OF ${_deck.queue.length}',
                        style: const TextStyle(
                          color: Pigment.olive,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.9,
                        ),
                      ),
                      const Spacer(),
                      if (current != null)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Pigment.cardElevated,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            current.kind.name.toUpperCase(),
                            style: const TextStyle(
                              fontSize: 11,
                              color: Pigment.clay,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    current?.title ?? 'Empty queue',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),

                  if (isTimedMedia) ...[
                    const SizedBox(height: 12),
                    Slider(
                      value: position,
                      min: 0,
                      max: duration > 0 ? duration : 1,
                      onChanged: duration > 0
                          ? (v) => _deck.seekTo(v)
                          : null,
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          formatClock(position),
                          style: const TextStyle(
                            color: Pigment.mute,
                            fontSize: 12,
                          ),
                        ),
                        Text(
                          formatClock(duration),
                          style: const TextStyle(
                            color: Pigment.mute,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ] else ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Text(
                          'Slide pace:',
                          style: TextStyle(color: Pigment.mute, fontSize: 13),
                        ),
                        const SizedBox(width: 8),
                        for (final sec in const [4, 7, 12, 20])
                          Padding(
                            padding: const EdgeInsets.only(right: 6),
                            child: ChoiceChip(
                              label: Text('${sec}s'),
                              selected: _deck.config.slideSeconds == sec,
                              onSelected: (_) => _deck.updateConfig(
                                _deck.config.copyWith(slideSeconds: sec),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],

                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      if (isTimedMedia)
                        IconButton.filledTonal(
                          tooltip: 'Back 10s',
                          onPressed: () => _deck.seekBy(-10),
                          icon: const Icon(Icons.replay_10_rounded),
                        ),
                      IconButton.filledTonal(
                        tooltip: 'Previous',
                        onPressed: _deck.previousItem,
                        icon: const Icon(Icons.skip_previous_rounded, size: 28),
                      ),
                      SizedBox(
                        width: 64,
                        height: 64,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            shape: const CircleBorder(),
                            padding: EdgeInsets.zero,
                          ),
                          onPressed: _deck.togglePlayPause,
                          child: Icon(
                            snap.isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            size: 34,
                          ),
                        ),
                      ),
                      IconButton.filledTonal(
                        tooltip: 'Next',
                        onPressed: _deck.nextItem,
                        icon: const Icon(Icons.skip_next_rounded, size: 28),
                      ),
                      if (isTimedMedia)
                        IconButton.filledTonal(
                          tooltip: 'Forward 10s',
                          onPressed: () => _deck.seekBy(10),
                          icon: const Icon(Icons.forward_10_rounded),
                        ),
                    ],
                  ),

                  if (isTimedMedia) ...[
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        IconButton(
                          tooltip: snap.muted ? 'Unmute' : 'Mute',
                          onPressed: _deck.toggleMute,
                          icon: Icon(
                            snap.muted
                                ? Icons.volume_off_rounded
                                : Icons.volume_up_rounded,
                            color: snap.muted ? Pigment.danger : Pigment.ink,
                          ),
                        ),
                        Expanded(
                          child: Slider(
                            value: snap.muted ? 0 : snap.volume,
                            min: 0,
                            max: 1,
                            onChanged: _deck.setVolume,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),

            const SizedBox(height: 16),

            // TV Pairing / QR Card
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Pigment.card,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Pigment.mist),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text(
                        'Connect Your TV Browser',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                      const Spacer(),
                      if (_deck.config.pinEnabled)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Pigment.clay.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            'PIN ${_deck.config.pinCode}',
                            style: const TextStyle(
                              color: Pigment.clay,
                              fontWeight: FontWeight.w800,
                              fontSize: 12,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Open your TV browser on the same Wi-Fi and enter this address or scan the QR code.',
                    style: TextStyle(color: Pigment.mute, fontSize: 13),
                  ),
                  const SizedBox(height: 14),
                  Center(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: QrImageView(
                          data: url,
                          size: 168,
                          backgroundColor: Colors.white,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SelectableText(
                    url,
                    style: const TextStyle(
                      color: Pigment.clayDeep,
                      fontWeight: FontWeight.w600,
                      fontSize: 13.5,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () => _copyUrl(url),
                          icon: const Icon(Icons.copy_rounded, size: 18),
                          label: const Text('Copy Link'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _deck.stopSession,
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Pigment.danger,
                            side: BorderSide(
                              color: Pigment.danger.withValues(alpha: 0.5),
                            ),
                          ),
                          icon: const Icon(Icons.stop_circle_outlined, size: 18),
                          label: const Text('End Session'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            if (_deck.queue.length > 1) ...[
              const SizedBox(height: 18),
              const Text(
                'Jump to Item',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              for (var i = 0; i < _deck.queue.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: ListTile(
                    tileColor: i == snap.currentIndex
                        ? Pigment.cardElevated
                        : Pigment.card,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                        color: i == snap.currentIndex
                            ? Pigment.olive
                            : Pigment.mist,
                      ),
                    ),
                    leading: Icon(
                      switch (_deck.queue[i].kind) {
                        DeckMediaKind.photo => Icons.image_rounded,
                        DeckMediaKind.video => Icons.videocam_rounded,
                        DeckMediaKind.audio => Icons.music_note_rounded,
                      },
                      color: i == snap.currentIndex
                          ? Pigment.olive
                          : Pigment.mute,
                    ),
                    title: Text(
                      _deck.queue[i].title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: i == snap.currentIndex
                        ? const Text(
                            'LIVE',
                            style: TextStyle(
                              color: Pigment.live,
                              fontWeight: FontWeight.w800,
                              fontSize: 11,
                            ),
                          )
                        : null,
                    onTap: () => _deck.jumpTo(i),
                  ),
                ),
            ],
          ],
        );
      },
    );
  }
}
