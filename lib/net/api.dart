import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';

import 'auth.dart';

/// A member as the server knows them: a name and a public key.
class Member {
  const Member({required this.id, required this.name, required this.pubkey});

  factory Member.fromJson(Map<String, Object?> j) => Member(
    id: j['id'] as String,
    name: (j['name'] as String?) ?? '',
    pubkey: (j['pubkey'] as String?) ?? '',
  );

  final String id;
  final String name;
  final String pubkey;
}

/// You, and your partner once paired.
class Me {
  const Me({required this.member, this.coupleId, this.since, this.partner});

  factory Me.fromJson(Map<String, Object?> j) => Me(
    member: Member.fromJson(j),
    coupleId: j['coupleId'] as String?,
    since: j['since'] == null ? null : DateTime.parse(j['since'] as String),
    partner: j['partner'] == null
        ? null
        : Member.fromJson((j['partner'] as Map).cast<String, Object?>()),
  );

  final Member member;
  final String? coupleId;
  final DateTime? since;
  final Member? partner;

  bool get paired => partner != null;
}

/// One sealed envelope waiting for this phone.
class Mail {
  const Mail({
    required this.id,
    required this.sender,
    required this.kind,
    required this.body,
    required this.at,
  });

  factory Mail.fromJson(Map<String, Object?> j) => Mail(
    id: j['id'] as String,
    sender: j['sender'] as String,
    kind: j['kind'] as String,
    body: j['body'] as String,
    at: DateTime.parse(j['created_at'] as String),
  );

  final String id;
  final String sender;
  final String kind;
  final String body;
  final DateTime at;
}

/// What the server lets mail be (it routes; it can't read).
enum MailKind { msg, receipt, typing, moment, theme, doodle, rtc, call }

/// The August API Function (see backend/src/api.ts).
class AugustApi {
  AugustApi({required this.base, required this.auth, http.Client? client})
    : _http = client ?? http.Client();

  final String base;
  final NeonAuth auth;
  final http.Client _http;

  Future<Me> me() async => Me.fromJson(await _call('GET', '/v1/me'));

  /// [fcm] is this phone's push token ('' forgets it).
  Future<Me> setMe({
    String? name,
    String? pubkey,
    String? fcm,
    bool? widget,
  }) async => Me.fromJson(
    await _call('PUT', '/v1/me', {
      'name': ?name,
      'pubkey': ?pubkey,
      'fcm': ?fcm,
      'widget': ?widget,
    }),
  );

  /// Wakes the partner's phone to redraw its home screen widget.
  Future<void> wake() => _call('POST', '/v1/wake');

  /// A fresh six-character code, good for 10 minutes.
  Future<({String code, Duration expiresIn})> invite() async {
    final j = await _call('POST', '/v1/invites');
    return (
      code: j['code'] as String,
      expiresIn: Duration(seconds: (j['expiresIn'] as num).toInt()),
    );
  }

  /// Who made [code] (name and public key), without joining it.
  Future<Member> peek(String code) async {
    final j = await _call('GET', '/v1/invites/${Uri.encodeComponent(code)}');
    return Member(
      id: '',
      name: (j['name'] as String?) ?? '',
      pubkey: (j['pubkey'] as String?) ?? '',
    );
  }

  /// Joins [code]; throws [NetError] 404 when it has expired or was used.
  Future<Me> join(String code) async =>
      Me.fromJson(await _call('POST', '/v1/join', {'code': code}));

  Future<void> unpair() => _call('POST', '/v1/unpair');

  /// Leaves a sealed envelope for the partner. [id] is a UUID; sending the
  /// same one twice stores it once.
  Future<void> send(String id, MailKind kind, String sealed) =>
      _call('POST', '/v1/mail', {'id': id, 'kind': kind.name, 'body': sealed});

  Future<List<Mail>> inbox() async {
    final list = await _callList('GET', '/v1/mail');
    return [for (final j in list) Mail.fromJson(j)];
  }

  Future<void> ack(List<String> ids) async {
    if (ids.isEmpty) return;
    await _call('POST', '/v1/mail/ack', {'ids': ids});
  }

  /// Uploads an already-sealed blob; returns its key. [onProgress] hears
  /// how many bytes the network has taken so far.
  ///
  /// A video can take minutes, so there's no deadline for the whole
  /// upload: it gives up only when nothing has moved for [stall].
  Future<String> upload(
    Uint8List sealed, {
    void Function(int sent, int total)? onProgress,
    Duration stall = const Duration(seconds: 30),
  }) async {
    final j = await _call('POST', '/v1/blobs');
    var moved = DateTime.now();
    final req = _Upload(Uri.parse(j['url'] as String), sealed, (sent) {
      moved = DateTime.now();
      onProgress?.call(sent, sealed.length);
    });
    final stuck = Completer<http.StreamedResponse>();
    final watch = Timer.periodic(const Duration(seconds: 1), (_) {
      if (DateTime.now().difference(moved) > stall && !stuck.isCompleted) {
        stuck.completeError(const NetError(0, 'upload stalled'));
      }
    });
    try {
      final sent = await Future.any([_http.send(req), stuck.future]);
      watch.cancel();
      final res = await http.Response.fromStream(sent)
          .timeout(const Duration(seconds: 30));
      if (res.statusCode >= 300) throw NetError(res.statusCode, 'upload');
      return j['key'] as String;
    } on NetError {
      rethrow;
    } on Exception catch (e) {
      throw NetError(0, '$e');
    } finally {
      watch.cancel();
    }
  }

  /// Downloads a sealed blob into memory (stickers, voice notes: small).
  Future<Uint8List> download(String key) async {
    final j = await _call(
      'GET',
      '/v1/blobs?key=${Uri.encodeQueryComponent(key)}',
    );
    final res = await _raw(http.Request('GET', Uri.parse(j['url'] as String)));
    if (res.statusCode >= 300) throw NetError(res.statusCode, 'download');
    return res.bodyBytes;
  }

  /// Downloads a sealed blob into [file], carrying on from what's already
  /// in it (a Range request; storage that ignores it sends the lot, and the
  /// file starts over). [onProgress] hears the bytes in the file of the
  /// [total] (0 when storage doesn't say). [stop] completing ends it early
  /// with [DownloadStopped], the file kept as far as it got. No deadline
  /// for the whole file: it gives up when nothing has come for [stall].
  Future<void> downloadTo(
    String key,
    File file, {
    void Function(int got, int total)? onProgress,
    Future<void>? stop,
    Duration stall = const Duration(seconds: 30),
  }) async {
    var stopped = false;
    unawaited(stop?.then((_) => stopped = true));
    final j = await _call(
      'GET',
      '/v1/blobs?key=${Uri.encodeQueryComponent(key)}',
    );
    if (stopped) throw const DownloadStopped();
    var have = file.existsSync() ? file.lengthSync() : 0;
    final req = http.Request('GET', Uri.parse(j['url'] as String));
    if (have > 0) req.headers['range'] = 'bytes=$have-';
    final http.StreamedResponse res;
    try {
      res = await _http.send(req).timeout(stall);
    } on Exception catch (e) {
      throw NetError(0, '$e');
    }
    // Asked from past the end: it's all here already.
    if (res.statusCode == 416 && have > 0) {
      await res.stream.drain<void>();
      onProgress?.call(have, have);
      return;
    }
    if (res.statusCode >= 300) {
      await res.stream.drain<void>();
      throw NetError(res.statusCode, 'download');
    }
    // 206: the rest, after what we have. 200: all of it, from the start.
    if (res.statusCode != 206) have = 0;
    final total = res.contentLength == null ? 0 : have + res.contentLength!;
    await file.parent.create(recursive: true);
    final out = await file.open(
      mode: have > 0 ? FileMode.append : FileMode.write,
    );
    var got = have;
    final done = Completer<void>();
    // The write in flight: the file closes only after it.
    Future<void> writing = Future.value();
    late final StreamSubscription<List<int>> sub;
    // Writes go one at a time, in order: the stream waits on each.
    sub = res.stream
        .timeout(stall)
        .listen(
          (chunk) {
            sub.pause();
            writing = out
                .writeFrom(chunk)
                .then((_) {
                  got += chunk.length;
                  onProgress?.call(got, total);
                  if (stopped) {
                    unawaited(sub.cancel());
                    if (!done.isCompleted) {
                      done.completeError(const DownloadStopped());
                    }
                  } else {
                    sub.resume();
                  }
                })
                .catchError((Object e) {
                  unawaited(sub.cancel());
                  if (!done.isCompleted) done.completeError(NetError(0, '$e'));
                });
          },
          onError: (Object e) {
            unawaited(sub.cancel());
            if (!done.isCompleted) done.completeError(NetError(0, '$e'));
          },
          onDone: () {
            if (!done.isCompleted) done.complete();
          },
          cancelOnError: true,
        );
    // Stopped while waiting on the network: don't wait for the next chunk.
    unawaited(
      stop?.then((_) {
        if (done.isCompleted) return;
        unawaited(sub.cancel());
        done.completeError(const DownloadStopped());
      }),
    );
    try {
      await done.future;
    } finally {
      await writing.catchError((Object _) {});
      await out.close();
    }
  }

  Future<void> deleteBlob(String key) =>
      _call('DELETE', '/v1/blobs?key=${Uri.encodeQueryComponent(key)}');

  /// The live socket: mail pushed by Neon Realtime through the API, and
  /// the partner's presence; and this phone's own presence going up
  /// ([Live.send]). The stream ends when the socket drops; the caller
  /// reconnects.
  Future<Live> live() async {
    final token = await auth.token();
    final uri = Uri.parse('${base.replaceFirst(RegExp('^http'), 'ws')}/v1/live')
        .replace(queryParameters: {'token': token});
    final socket = WebSocketChannel.connect(uri);
    await socket.ready.timeout(const Duration(seconds: 20));
    final events = socket.stream
        .map((e) => (jsonDecode(e as String) as Map).cast<String, Object?>())
        .map<LiveEvent?>(
          (j) => switch (j['type']) {
            'mail' => LiveMail(Mail.fromJson(j)),
            'presence' => LivePresence(
              here: j['here'] as bool? ?? false,
              hidden: j['hidden'] as bool? ?? false,
              age: (j['age'] as num?)?.toInt(),
            ),
            _ => null,
          },
        )
        .where((e) => e != null)
        .cast<LiveEvent>();
    return Live._(events, socket.sink);
  }

  Future<Map<String, Object?>> _call(
    String method,
    String path, [
    Map<String, Object?>? body,
  ]) async => (await _json(method, path, body) as Map).cast<String, Object?>();

  Future<List<Map<String, Object?>>> _callList(
    String method,
    String path,
  ) async => [
    for (final e in await _json(method, path, null) as List)
      (e as Map).cast<String, Object?>(),
  ];

  Future<Object?> _json(
    String method,
    String path,
    Map<String, Object?>? body,
  ) async {
    for (var attempt = 0; ; attempt++) {
      final req = http.Request(method, Uri.parse('$base$path'))
        ..headers['authorization'] = 'Bearer ${await auth.token()}';
      if (body != null) {
        req
          ..headers['content-type'] = 'application/json'
          ..body = jsonEncode(body);
      }
      final res = await _raw(req);
      if (res.statusCode == 401 && attempt == 0) {
        auth.expire();
        continue;
      }
      if (res.statusCode >= 300) {
        var message = res.body;
        try {
          message =
              ((jsonDecode(res.body) as Map)['error'] as String?) ?? message;
        } on Object {
          // Not JSON: keep the body.
        }
        throw NetError(res.statusCode, message);
      }
      return jsonDecode(res.body);
    }
  }

  Future<http.Response> _raw(http.BaseRequest req) async {
    try {
      return await http.Response.fromStream(
        await _http.send(req).timeout(const Duration(seconds: 30)),
      );
    } on Exception catch (e) {
      throw NetError(0, '$e');
    }
  }
}

/// The live socket ([AugustApi.live]).
class Live {
  Live._(this.events, this._sink);

  final Stream<LiveEvent> events;
  final WebSocketSink _sink;

  /// Sends [j] up the socket (presence); dropped if it's closed.
  void send(Map<String, Object?> j) {
    try {
      _sink.add(jsonEncode(j));
    } on Object {
      // Closed: the reconnect says it again.
    }
  }

  Future<void> close() => _sink.close();
}

sealed class LiveEvent {
  const LiveEvent();
}

class LiveMail extends LiveEvent {
  const LiveMail(this.mail);
  final Mail mail;
}

/// The partner: on August's screen now ([here]), as of [age] ms ago (null:
/// never), or [hidden] (one of you doesn't share last seen).
class LivePresence extends LiveEvent {
  const LivePresence({required this.here, required this.hidden, this.age});
  final bool here;
  final bool hidden;
  final int? age;
}

/// A download ended early on purpose ([AugustApi.downloadTo]'s stop).
class DownloadStopped implements Exception {
  const DownloadStopped();
}

/// A PUT of [bytes] that hands them over in chunks as the network takes
/// them, telling [onSent] how far it has got. Storage wants the length up
/// front (no chunked encoding), so it's set.
class _Upload extends http.BaseRequest {
  _Upload(Uri url, this.bytes, this.onSent) : super('PUT', url) {
    contentLength = bytes.length;
  }

  final Uint8List bytes;
  final void Function(int sent) onSent;

  static const _chunk = 64 * 1024;

  @override
  http.ByteStream finalize() {
    super.finalize();
    return http.ByteStream(_chunks());
  }

  // A generator: the next chunk is only made when the socket asks for it,
  // so progress follows what has actually gone out (give or take its
  // buffer).
  Stream<List<int>> _chunks() async* {
    onSent(0);
    for (var at = 0; at < bytes.length; at += _chunk) {
      final end = (at + _chunk).clamp(0, bytes.length);
      yield Uint8List.sublistView(bytes, at, end);
      onSent(end);
    }
  }
}
