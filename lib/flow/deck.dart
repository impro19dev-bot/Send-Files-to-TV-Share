import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ads/ads_actions.dart';
import '../brand/ink.dart';
import '../state/deck_controller.dart';
import 'playlists_tab.dart';
import 'preferences.dart';
import 'remote_tab.dart';
import 'studio_tab.dart';

class Deck extends StatefulWidget {
  const Deck({super.key});

  @override
  State<Deck> createState() => _DeckState();
}

class _DeckState extends State<Deck> {
  int _tab = 0;

  static const _titles = ['ScreenDeck Studio', 'TV Remote', 'Playlists'];

  @override
  void initState() {
    super.initState();
    DeckController.instance.loadPersisted();
  }

  void _select(int index, {bool skipAd = false}) {
    if (index == _tab) return;

    void go() {
      if (!mounted) return;
      setState(() => _tab = index);
    }

    if (skipAd) {
      go();
      return;
    }

    // Studio + Playlists → rewarded; Remote → interstitial.
    if (index == 1) {
      AdsActions.showInterstitialThen(go);
    } else {
      AdsActions.showRewardedThen(go);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: ListenableBuilder(
        listenable: DeckController.instance,
        builder: (context, _) {
          final live = DeckController.instance.isLive;
          return Scaffold(
            appBar: AppBar(
              title: Row(
                children: [
                  Flexible(
                    child: Text(
                      _titles[_tab],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 18,
                      ),
                    ),
                  ),
                  if (live) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Pigment.live.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: const Text(
                        'LIVE',
                        style: TextStyle(
                          color: Pigment.live,
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              actions: [
                IconButton(
                  tooltip: 'Settings',
                  onPressed: () {
                    AdsActions.pushInterstitial(context, const Preferences());
                  },
                  icon: const Icon(Icons.tune_rounded),
                ),
              ],
            ),
            body: IndexedStack(
              index: _tab,
              children: [
                StudioTab(onOpenRemote: () => _select(1, skipAd: true)),
                RemoteTab(onGoToStudio: () => _select(0, skipAd: true)),
                PlaylistsTab(onLoadedToStudio: () => _select(0, skipAd: true)),
              ],
            ),
            bottomNavigationBar: NavigationBar(
              selectedIndex: _tab,
              onDestinationSelected: (i) => _select(i),
              destinations: [
                const NavigationDestination(
                  icon: Icon(Icons.slideshow_outlined),
                  selectedIcon: Icon(Icons.slideshow_rounded),
                  label: 'Studio',
                ),
                NavigationDestination(
                  icon: Badge(
                    isLabelVisible: live,
                    backgroundColor: Pigment.live,
                    child: const Icon(Icons.settings_remote_outlined),
                  ),
                  selectedIcon: Badge(
                    isLabelVisible: live,
                    backgroundColor: Pigment.live,
                    child: const Icon(Icons.settings_remote_rounded),
                  ),
                  label: 'Remote',
                ),
                const NavigationDestination(
                  icon: Icon(Icons.bookmarks_outlined),
                  selectedIcon: Icon(Icons.bookmarks_rounded),
                  label: 'Playlists',
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
