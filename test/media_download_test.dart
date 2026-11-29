import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:august/app/app.dart';
import 'package:august/core/icons/v_icons.dart';
import 'package:august/data/providers.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:august/core/widgets/v_progress.dart';
import 'package:august/data/models.dart';
import 'package:august/features/chat/bubbles.dart';
import 'package:august/net/api.dart';
import 'package:august/net/auth.dart';

class _Auth implements NeonAuth {
  @override
  Future<String> token() async => 'jwt';

  @override
  void expire() {}

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

/// Their photos and videos coming down: progress as the bytes arrive, and
/// a ring that spins, then fills.
void main() {
  /// Storage: the blob is 1000 bytes; it answers a Range with the rest
  /// (206), in chunks of [chunk], holding on [hold] after the first.
  MockClient storage(
    List<String?> ranges, {
    int chunk = 400,
    Future<void>? hold,
  }) => MockClient.streaming((req, _) async {
    if (req.url.path == '/v1/blobs') {
      return http.StreamedResponse(
        Stream.value('{"url":"https://store.test/b"}'.codeUnits),
        200,
      );
    }
    final range = req.headers['range'];
    ranges.add(range);
    final from = range == null
        ? 0
        : int.parse(RegExp(r'bytes=(\d+)-').firstMatch(range)!.group(1)!);
    Stream<List<int>> body() async* {
      for (var at = from; at < 1000; at += chunk) {
        final end = (at + chunk).clamp(0, 1000);
        yield [for (var i = at; i < end; i++) i % 251];
        if (hold != null && at == from) await hold;
      }
    }

    return http.StreamedResponse(
      body(),
      range == null ? 200 : 206,
      contentLength: 1000 - from,
    );
  });

  AugustApi api(http.Client c) =>
      AugustApi(base: 'https://api.test', auth: _Auth(), client: c);

  test('a download reports its bytes as they come, into the file', () async {
    final dir = await Directory.systemTemp.createTemp('dl');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/blob');
    final heard = <(int, int)>[];
    await api(storage([])).downloadTo(
      'k',
      file,
      onProgress: (got, total) => heard.add((got, total)),
    );
    final bytes = file.readAsBytesSync();
    expect(bytes.length, 1000);
    expect(bytes[500], 500 % 251);
    expect(heard, [(400, 1000), (800, 1000), (1000, 1000)]);
  });

  test('stopped, it keeps what came; again, it asks for the rest', () async {
    final dir = await Directory.systemTemp.createTemp('dl');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/blob');
    final ranges = <String?>[];
    final hold = Completer<void>();
    final stop = Completer<void>();
    final first = api(storage(ranges, hold: hold.future))
        .downloadTo('k', file, stop: stop.future);
    // The first 400 bytes come, then storage holds: stop it there.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    stop.complete();
    await expectLater(first, throwsA(isA<DownloadStopped>()));
    expect(file.lengthSync(), 400);

    final heard = <(int, int)>[];
    await api(storage(ranges)).downloadTo(
      'k',
      file,
      onProgress: (got, total) => heard.add((got, total)),
    );
    expect(ranges, [null, 'bytes=400-']);
    expect(heard.first, (800, 1000));
    final bytes = file.readAsBytesSync();
    expect(bytes.length, 1000);
    // Seamless where the two halves meet.
    for (var i = 0; i < 1000; i++) {
      expect(bytes[i], i % 251);
    }
  });

  Widget photo(double progress) => Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: const MediaQueryData(size: Size(390, 844)),
      child: Center(
        child: MessageView(
          message: Message(
            id: 'p',
            fromMe: false,
            at: DateTime(2026, 11, 29, 12),
            body: PhotoBody([
              Media(
                id: 'x',
                art: 2,
                bytes: 2400000,
                transfer: Transfer.cloudDownloading,
                progress: progress,
              ),
            ]),
          ),
          partner: 'Shruti',
        ),
      ),
    ),
  );

  testWidgets('nothing yet: a spinning ring; then it fills', (t) async {
    await t.pumpWidget(photo(0));
    expect(find.byType(VSpinner), findsOneWidget);
    expect(find.text('From the cloud · 2.4 MB'), findsOneWidget);

    await t.pumpWidget(photo(0.5));
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byType(VSpinner), findsNothing);
    final ring = t.widget<VRing>(find.byType(VRing));
    expect(ring.value, closeTo(0.5, 0.001));
    expect(find.text('From the cloud · 1.2 of 2.4 MB'), findsOneWidget);
  });

  testWidgets('× stops it, keeping what came; a tap carries on', (t) async {
    t.view.physicalSize = const Size(1170, 2532);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final c = ProviderContainer();
    addTearDown(c.dispose);
    c
        .read(sessionProvider.notifier)
        .set(c.read(sessionProvider).copyWith(locked: false));
    await t.pumpWidget(
      UncontrolledProviderScope(container: c, child: const AugustApp()),
    );
    await t.pump(const Duration(milliseconds: 600));
    c
        .read(messagesProvider.notifier)
        .addLocal(
          Message(
            id: 'dl',
            fromMe: true,
            at: DateTime.now(),
            body: const PhotoBody([
              Media(
                id: 'dl-1',
                art: 2,
                transfer: Transfer.cloudDownloading,
                progress: 0.4,
              ),
            ]),
          ),
        );
    await t.pump(const Duration(milliseconds: 300));
    Media media() =>
        (c.read(messagesProvider).last.body as PhotoBody).photos.single;

    await t.tap(
      find.byWidgetPredicate((w) => w is VIconView && w.icon == VIcon.close),
    );
    await t.pump(const Duration(milliseconds: 300));
    expect(media().transfer, Transfer.cloud);
    expect(media().progress, 0.4);
    expect(find.text('1.0 of 2.4 MB'), findsOneWidget);

    await t.tap(
      find.byWidgetPredicate((w) => w is VIconView && w.icon == VIcon.download),
    );
    await t.pump(const Duration(milliseconds: 200));
    expect(media().transfer, Transfer.cloudDownloading);
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 150));
    }
    expect(media().transfer, Transfer.done);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump(const Duration(seconds: 5));
  });
}
