import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../brand/ink.dart';
import '../orchard_app.dart';
import '../state/deck_controller.dart';

class Preferences extends StatelessWidget {
  const Preferences({super.key});

  @override
  Widget build(BuildContext context) {
    final deck = DeckController.instance;
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListenableBuilder(
        listenable: deck,
        builder: (context, _) {
          final cfg = deck.config;
          return ListView(
            children: [
              const _Label('About ScreenDeck'),
              FutureBuilder<PackageInfo>(
                future: PackageInfo.fromPlatform(),
                builder: (context, snapshot) {
                  final info = snapshot.data;
                  final line = info == null
                      ? 'Reading…'
                      : '${info.version} · build ${info.buildNumber}';
                  return ListTile(
                    title: const Text('Version'),
                    subtitle: Text(line),
                  );
                },
              ),
              const ListTile(
                title: Text('ScreenDeck: TV Slideshow & Remote'),
                subtitle: Text(
                  'Local Wi-Fi photo slideshows, seekable browser media playback with subtitles, and a live phone remote.',
                ),
              ),
              const _Label('Default Session Security'),
              SwitchListTile(
                title: const Text('PIN lock by default'),
                subtitle: Text(
                  cfg.pinEnabled
                      ? 'TV viewers must enter PIN ${cfg.pinCode}'
                      : 'Anyone on your Wi-Fi with the link can view',
                ),
                value: cfg.pinEnabled,
                onChanged: (v) => deck.updateConfig(cfg.copyWith(pinEnabled: v)),
              ),
              ListTile(
                title: const Text('Generate new 4-digit PIN'),
                subtitle: Text('Current PIN: ${cfg.pinCode}'),
                trailing: const Icon(Icons.refresh_rounded),
                onTap: () {
                  deck.regeneratePin();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('New PIN: ${deck.config.pinCode}'),
                    ),
                  );
                },
              ),
              const _Label('Intro'),
              ListTile(
                title: const Text('Replay welcome intro'),
                subtitle: const Text(
                  'Show the three ScreenDeck intro slides the next time the app launches.',
                ),
                onTap: () => _confirmPrimerReset(context),
              ),
            ],
          );
        },
      ),
    );
  }
}

Future<void> _confirmPrimerReset(BuildContext context) async {
  final yes = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: Pigment.card,
      title: const Text('Replay welcome intro?'),
      content: const Text(
        'The next cold start will show the three ScreenDeck intro pages.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Replay'),
        ),
      ],
    ),
  );
  if (yes != true || !context.mounted) return;
  final prefs = await SharedPreferences.getInstance();
  await prefs.remove(primerDoneKey);
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    const SnackBar(
      content: Text('Intro reset. Quit and reopen the app to view it.'),
    ),
  );
}

class _Label extends StatelessWidget {
  const _Label(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 4),
      child: Text(
        text,
        style: const TextStyle(
          color: Pigment.olive,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
