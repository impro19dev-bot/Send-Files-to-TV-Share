import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:orchard_beam/brand/look.dart';
import 'package:orchard_beam/flow/deck.dart';

void main() {
  testWidgets('ScreenDeck Studio opens as the primary screen', (tester) async {
    await tester.pumpWidget(MaterialApp(theme: appLook(), home: const Deck()));
    await tester.pump();
    expect(find.text('ScreenDeck Studio'), findsOneWidget);
    expect(find.text('Add Photos'), findsOneWidget);
    expect(find.text('Video & Audio'), findsOneWidget);
    expect(find.text('Studio'), findsOneWidget);
    expect(find.text('Remote'), findsOneWidget);
    expect(find.text('Playlists'), findsOneWidget);
  });
}
