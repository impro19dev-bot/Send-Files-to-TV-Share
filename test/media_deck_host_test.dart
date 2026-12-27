import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:orchard_beam/model/media_deck.dart';
import 'package:orchard_beam/net/media_deck_host.dart';

void main() {
  test('MediaDeckHost serves HTTP 206 Range streaming, SRT->VTT, and PIN lock',
      () async {
    final tmpDir = await Directory.systemTemp.createTemp('screendeck_test_');
    addTearDown(() => tmpDir.delete(recursive: true));

    final videoFile = File('${tmpDir.path}/clip.mp4');
    final bytes = List<int>.generate(2048, (i) => i % 251);
    await videoFile.writeAsBytes(bytes);

    final srtFile = File('${tmpDir.path}/clip.srt');
    await srtFile.writeAsString(
      '1\n00:00:01,500 --> 00:00:04,250\nHello TV Viewer\n',
    );

    final item = DeckItem.fromPath(videoFile.path, subtitlePath: srtFile.path);
    final host = MediaDeckHost(
      items: [item],
      config: const DeckSessionConfig(pinEnabled: true, pinCode: '1234'),
    );
    await host.listen();
    addTearDown(host.close);

    final base = Uri.parse(host.playerUrl('127.0.0.1'));
    final client = HttpClient();
    addTearDown(client.close);

    // 1) Locked state rejects unauthorized state API calls
    final unauthReq = await client.getUrl(base.resolve('state'));
    final unauthRes = await unauthReq.close();
    expect(unauthRes.statusCode, HttpStatus.unauthorized);
    await unauthRes.drain<void>();

    // 2) Unlock with correct PIN
    final unlockReq = await client.postUrl(base.resolve('unlock'));
    unlockReq.headers.contentType = ContentType.json;
    unlockReq.write(jsonEncode({'pin': '1234'}));
    final unlockRes = await unlockReq.close();
    expect(unlockRes.statusCode, HttpStatus.ok);
    final unlockBody =
        jsonDecode(await utf8.decoder.bind(unlockRes).join()) as Map;
    final token = unlockBody['token'] as String;
    expect(token, isNotEmpty);

    // 3) Range request returns 206 Partial Content with exact byte slice
    final rangeReq = await client.getUrl(base.resolve('media/0?t=$token'));
    rangeReq.headers.set(HttpHeaders.rangeHeader, 'bytes=100-199');
    final rangeRes = await rangeReq.close();
    expect(rangeRes.statusCode, HttpStatus.partialContent);
    expect(
      rangeRes.headers.value(HttpHeaders.contentRangeHeader),
      'bytes 100-199/2048',
    );
    final slice = await rangeRes.fold<List<int>>([], (a, b) => a..addAll(b));
    expect(slice, bytes.sublist(100, 200));

    // 4) Subtitle endpoint converts .srt to valid WebVTT
    final subReq = await client.getUrl(base.resolve('sub/0?t=$token'));
    final subRes = await subReq.close();
    expect(subRes.statusCode, HttpStatus.ok);
    final vtt = await utf8.decoder.bind(subRes).join();
    expect(vtt.startsWith('WEBVTT'), isTrue);
    expect(vtt, contains('00:00:01.500 --> 00:00:04.250'));
    expect(vtt, contains('Hello TV Viewer'));
  });
}
