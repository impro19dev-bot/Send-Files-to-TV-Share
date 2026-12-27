import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../art/room_sketch.dart';
import '../brand/ink.dart';
import '../orchard_app.dart';
import 'deck.dart';

class Primer extends StatefulWidget {
  const Primer({super.key, required this.prefs});

  final SharedPreferences prefs;

  @override
  State<Primer> createState() => _PrimerState();
}

class _PrimerState extends State<Primer> {
  final _pager = PageController();
  int _page = 0;

  static const _slides = <_Slide>[
    _Slide(
      kicker: 'Slideshow Studio',
      title: 'Turn any TV into a photo frame',
      body:
          'Pick photos from your iPhone, choose a slide timer and transition '
          '(Fade, Ken Burns zoom, or Slide), and display them fullscreen in your '
          'TV browser over local Wi-Fi — no TV app needed.',
      sketch: true,
    ),
    _Slide(
      kicker: 'Live Remote',
      title: 'Control TV playback from your phone',
      body:
          'Stream videos with seekable playback and .srt subtitles, or queue '
          'music tracks. Play, pause, skip, scrub timelines, and adjust volume '
          'in real time straight from the Remote tab.',
    ),
    _Slide(
      kicker: 'Playlists & Privacy',
      title: 'Save decks & lock with a PIN',
      body:
          'Save your favorite slideshow playlists for reuse, add an optional '
          '4-digit PIN before the TV viewer unlocks, and set an automatic '
          'session timer so streaming stops when you are done.',
    ),
  ];

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    await widget.prefs.setBool(primerDoneKey, true);
    if (!mounted) return;
    Navigator.of(
      context,
    ).pushReplacement(MaterialPageRoute<void>(builder: (_) => const Deck()));
  }

  void _advance() {
    if (_page >= _slides.length - 1) {
      _finish();
      return;
    }
    _pager.nextPage(
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final slide = _slides[_page];
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                slide.kicker.toUpperCase(),
                style: const TextStyle(
                  color: Pigment.olive,
                  letterSpacing: 1.4,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                slide.title,
                style: const TextStyle(
                  fontSize: 29,
                  height: 1.15,
                  fontWeight: FontWeight.w700,
                  color: Pigment.ink,
                ),
              ),
              const SizedBox(height: 18),
              Expanded(
                child: PageView.builder(
                  controller: _pager,
                  itemCount: _slides.length,
                  onPageChanged: (i) => setState(() => _page = i),
                  itemBuilder: (context, i) {
                    final item = _slides[i];
                    return ListView(
                      children: [
                        if (item.sketch) const RoomSketch(height: 210),
                        if (item.sketch) const SizedBox(height: 18),
                        Text(
                          item.body,
                          style: const TextStyle(
                            color: Pigment.mute,
                            fontSize: 16.5,
                            height: 1.5,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              Row(
                children: [
                  TextButton(onPressed: _finish, child: const Text('Skip')),
                  const Spacer(),
                  ...List.generate(_slides.length, (i) {
                    final on = i == _page;
                    return Container(
                      width: on ? 22 : 8,
                      height: 8,
                      margin: const EdgeInsets.only(left: 6),
                      decoration: BoxDecoration(
                        color: on ? Pigment.olive : Pigment.mist,
                        borderRadius: BorderRadius.circular(8),
                      ),
                    );
                  }),
                  const Spacer(),
                  FilledButton(
                    onPressed: _advance,
                    child: Text(
                      _page == _slides.length - 1 ? 'Get Started' : 'Next',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Slide {
  const _Slide({
    required this.kicker,
    required this.title,
    required this.body,
    this.sketch = false,
  });

  final String kicker;
  final String title;
  final String body;
  final bool sketch;
}
