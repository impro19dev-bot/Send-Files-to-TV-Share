import 'package:flutter/material.dart';

import '../ads/ads_actions.dart';
import '../brand/ink.dart';
import '../model/media_deck.dart';
import '../state/deck_controller.dart';

class PlaylistsTab extends StatelessWidget {
  const PlaylistsTab({
    super.key,
    required this.onLoadedToStudio,
  });

  final VoidCallback onLoadedToStudio;

  Future<void> _rename(BuildContext context, SavedPlaylist playlist) async {
    final ctrl = TextEditingController(text: playlist.name);
    final nextName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Pigment.card,
        title: const Text('Rename Playlist'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (nextName != null && nextName.isNotEmpty) {
      await DeckController.instance.renamePlaylist(playlist.id, nextName);
    }
  }

  void _openPlaylist(BuildContext context, SavedPlaylist playlist) {
    AdsActions.showRewardedThen(() {
      final count = DeckController.instance.loadPlaylist(playlist);
      if (!context.mounted) return;
      if (count > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Loaded "${playlist.name}" ($count items)')),
        );
      }
      onLoadedToStudio();
    });
  }

  String _formatDate(int epochMs) {
    if (epochMs <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(epochMs);
    final mm = dt.month.toString().padLeft(2, '0');
    final dd = dt.day.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '${dt.year}-$mm-$dd · $hh:$min';
  }

  @override
  Widget build(BuildContext context) {
    final deck = DeckController.instance;
    return ListenableBuilder(
      listenable: deck,
      builder: (context, _) {
        final playlists = deck.playlists;
        final history = deck.history;

        return ListView(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 28),
          children: [
            const Text(
              'Saved Slideshows & Queues',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            if (playlists.isEmpty)
              Container(
                padding: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  color: Pigment.card,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: Pigment.mist),
                ),
                child: const Column(
                  children: [
                    Icon(
                      Icons.bookmarks_outlined,
                      size: 36,
                      color: Pigment.mute,
                    ),
                    SizedBox(height: 10),
                    Text(
                      'No saved playlists yet',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    SizedBox(height: 6),
                    Text(
                      'Build a photo slideshow or video queue in Studio, then tap Save to reuse its order and transition settings anytime.',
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
              for (final pl in playlists)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Pigment.card,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Pigment.mist),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                pl.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15.5,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Rename',
                              onPressed: () => _rename(context, pl),
                              icon: const Icon(
                                Icons.edit_outlined,
                                size: 19,
                                color: Pigment.mute,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Delete',
                              onPressed: () => deck.deletePlaylist(pl.id),
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                size: 20,
                                color: Pigment.danger,
                              ),
                            ),
                          ],
                        ),
                        Text(
                          '${pl.items.length} items · ${pl.config.transition.label} · ${pl.config.slideSeconds}s slide',
                          style: const TextStyle(
                            color: Pigment.mute,
                            fontSize: 12.5,
                          ),
                        ),
                        const SizedBox(height: 10),
                        FilledButton.icon(
                          onPressed: () => _openPlaylist(context, pl),
                          icon: const Icon(Icons.play_arrow_rounded, size: 18),
                          label: const Text('Load into Studio'),
                        ),
                      ],
                    ),
                  ),
                ),

            const SizedBox(height: 24),
            Row(
              children: [
                const Text(
                  'Recent TV Sessions',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                ),
                const Spacer(),
                if (history.isNotEmpty)
                  TextButton(
                    onPressed: deck.clearHistory,
                    child: const Text('Clear'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (history.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'Finished TV playback sessions will appear here.',
                  style: TextStyle(color: Pigment.mute, fontSize: 13.5),
                ),
              )
            else
              for (final entry in history)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    tileColor: Pigment.card,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: const BorderSide(color: Pigment.mist),
                    ),
                    leading: const Icon(
                      Icons.history_rounded,
                      color: Pigment.clay,
                    ),
                    title: Text(entry.summary),
                    subtitle: Text(
                      '${_formatDate(entry.startedAtMs)} · ${formatClock(entry.durationSeconds.toDouble())}',
                      style: const TextStyle(
                        color: Pigment.mute,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
          ],
        );
      },
    );
  }
}
