import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';

import '../data/chat_theme.dart';
import '../data/models.dart';
import 'api.dart';
import 'db/august_db.dart';
import 'wire.dart';

/// The conversation and the pairing, kept on this phone (the server
/// forgets mail once it's delivered), in [AugustDb] (`august.db`).
///
/// The fields below are the store in memory; [changed] saves soon after,
/// and a save writes only what changed since the last one: the messages
/// that are new, edited or moved (each its own row), the ones gone, and
/// the other values that are different objects now.
class LocalStore {
  LocalStore._(this._db);

  final AugustDb _db;

  Member? partner;
  String myName = '';

  /// Your picture and your person's, as files on this phone.
  String? myPhoto;
  String? partnerPhoto;
  DateTime? since;
  List<String> securityCode = const [];
  List<Message> messages = const [];
  ChatTheme theme = const ChatTheme();
  AppSettings settings = const AppSettings();
  List<Doodle> doodles = const [];

  /// Their messages this phone said were delivered while August wasn't on
  /// screen: they're marked seen when it next is.
  List<String> unseen = const [];

  /// Stickers sent lately, newest first (the tray's Recent).
  List<Sticker> recentStickers = const [];

  /// Emoji reacted with lately, newest first.
  List<String> recentReactions = const [];

  /// The doodle on the home screen widget (shared by both phones).
  String? widgetDoodle;

  /// The sticker library (null until first saved: August starts it empty).
  List<StickerPack>? stickers;

  Timer? _save;
  Future<void> _writing = Future.value();

  /// What the database holds, as of the last save (or load): each value by
  /// the object written, and each message with its place. A save compares
  /// against these, by identity, so unchanged things cost nothing.
  final _savedKept = <String, Object?>{};
  var _savedMessages = const <Message>[];

  /// The last save failed: the next one writes every message again.
  var _rewrite = false;

  /// The store in [dir]: `august.db`, made on first use.
  static Future<LocalStore> open(Directory dir) async {
    await dir.create(recursive: true);
    final s = LocalStore._(AugustDb.open(File('${dir.path}/august.db')));
    // TODO(0.37.0): remove, with _importJson; see AGENT.md › Pending
    // clean-ups.
    await s._importJson(dir);
    await s._load();
    return s;
  }

  /// Closes the database (the background check, the push handler and
  /// tests, which open their own).
  Future<void> close() async {
    _save?.cancel();
    await _writing.catchError((Object _) {});
    await _db.close();
  }

  bool get paired => partner != null;

  Future<void> _load() async {
    final kept = await _db.select(_db.kept).get();
    final j = <String, Object?>{
      for (final row in kept) row.key: jsonDecode(row.value),
    };
    // A new database is today's version: the fixes for old files in _read
    // are for moose.json's settings, not for it.
    final fresh = !j.containsKey('v');
    if (fresh) j['v'] = 3;
    _read(j);
    final rows = await (_db.select(
      _db.storedMessages,
    )..orderBy([(m) => OrderingTerm.asc(m.seq)])).get();
    messages = [
      for (final r in rows)
        _message((jsonDecode(r.data) as Map).cast<String, Object?>()),
    ];
    _remember();
    // Not written yet: the next save marks it.
    if (fresh) _savedKept.remove('v');
  }

  /// Marks everything in memory now as what the database holds.
  void _remember() {
    _savedKept
      ..clear()
      ..addAll(_values());
    _savedMessages = messages;
  }

  void _read(Map<String, Object?> j) {
    final p = (j['partner'] as Map?)?.cast<String, Object?>();
    partner = p == null ? null : Member.fromJson(p);
    myName = (j['me'] as String?) ?? '';
    myPhoto = j['myPhoto'] as String?;
    partnerPhoto = j['partnerPhoto'] as String?;
    since = j['since'] == null ? null : DateTime.parse(j['since'] as String);
    securityCode = [for (final g in (j['code'] as List?) ?? const []) '$g'];
    final t = (j['theme'] as Map?)?.cast<String, Object?>();
    if (t != null) theme = ChatTheme.fromJson(t);
    doodles = [
      for (final d in (j['doodles'] as List?) ?? const [])
        _doodle((d as Map).cast<String, Object?>()),
    ];
    widgetDoodle = j['widgetDoodle'] as String?;
    unseen = [for (final id in (j['unseen'] as List?) ?? const []) '$id'];
    recentStickers = [
      for (final raw in (j['recentStickers'] as List?) ?? const [])
        if (Wire.toBody((raw as Map).cast<String, Object?>()) case StickerBody(
          :final sticker,
        ))
          _owned(sticker, raw['from'] as String?, raw['fav'] as bool?),
    ];
    final packs = j['stickers'] as List?;
    stickers = packs == null
        ? null
        : [for (final p in packs) _pack((p as Map).cast<String, Object?>())];
    recentReactions = [
      for (final e in (j['recentReactions'] as List?) ?? const []) '$e',
    ];
    final st = (j['settings'] as Map?)?.cast<String, Object?>();
    if (st != null) settings = AppSettings.fromJson(st);
    // Before v2, hiding in recents (which blocks screenshots) was on by
    // default; it's off unless chosen now.
    // Before v3, message text was hidden in notifications by default; it
    // shows by default now (Settings › Notifications turns it off).
    if (((j['v'] as num?) ?? 1) < 3) {
      settings = settings.copyWith(showPreview: true);
    }
    if (((j['v'] as num?) ?? 1) < 2) {
      settings = settings.copyWith(hideInRecents: false);
    }
  }

  /// Every kept value but the messages, by key: the objects themselves,
  /// for telling what changed.
  Map<String, Object?> _values() => {
    'v': 3,
    'me': myName,
    'myPhoto': myPhoto,
    'partnerPhoto': partnerPhoto,
    'partner': partner,
    'since': since,
    'code': securityCode,
    'theme': theme,
    'settings': settings,
    'stickers': stickers,
    'doodles': doodles,
    'widgetDoodle': widgetDoodle,
    'unseen': unseen,
    'recentStickers': recentStickers,
    'recentReactions': recentReactions,
  };

  /// The JSON for kept value [key].
  Object? _encode(String key) => switch (key) {
    'v' => 3,
    'me' => myName,
    'myPhoto' => myPhoto,
    'partnerPhoto' => partnerPhoto,
    'partner' => switch (partner) {
      final p? => {'id': p.id, 'name': p.name, 'pubkey': p.pubkey},
      null => null,
    },
    'since' => since?.toIso8601String(),
    'code' => securityCode,
    'theme' => theme.toJson(),
    'settings' => settings.toJson(),
    'stickers' => switch (stickers) {
      final packs? => [
        for (final p in packs)
          {
            'id': p.id,
            'name': p.name,
            'note': p.note,
            'stickers': [
              for (final s in p.stickers)
                {
                  'from': s.from,
                  'fav': s.favourite,
                  ...Wire.body(StickerBody(s), local: true),
                },
            ],
          },
      ],
      null => null,
    },
    'doodles' => [
      for (final d in doodles)
        {
          'id': d.id,
          'name': d.name,
          'paper': d.paper.name,
          'by': d.editedBy,
          'at': d.editedAt.toIso8601String(),
          'strokes': [for (final s in d.strokes) Wire.stroke(s)],
        },
    ],
    'widgetDoodle' => widgetDoodle,
    'unseen' => unseen,
    'recentStickers' => [
      for (final s in recentStickers)
        {
          'from': s.from,
          'fav': s.favourite,
          ...Wire.body(StickerBody(s), local: true),
        },
    ],
    'recentReactions' => recentReactions,
    _ => throw ArgumentError(key),
  };

  /// Saves soon; many changes in a row write once.
  void changed() {
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 300), flush);
  }

  /// Told after each save (the app hands what notifications need to the
  /// native push handler).
  void Function()? saved;

  /// Writes what changed, now. Writes queue up, one after another.
  Future<void> flush() {
    _save?.cancel();
    saved?.call();
    // What to write is worked out now, from memory as it is; only the
    // changed things are encoded.
    final values = _values();
    final kept = <KeptCompanion>[
      for (final MapEntry(:key, :value) in values.entries)
        if (!_savedKept.containsKey(key) ||
            !(identical(_savedKept[key], value) || _savedKept[key] == value))
          KeptCompanion.insert(key: key, value: jsonEncode(_encode(key))),
    ];
    // The messages: what's the same at the start and at the end is
    // skipped (the same objects, so nothing changed there); only the
    // stretch between is written. Sending, receiving, a tick or a
    // reaction touch a message or two, whatever the chat's length.
    final rewrite = _rewrite;
    final old = rewrite ? const <Message>[] : _savedMessages;
    final now = messages;
    var start = 0;
    while (start < old.length &&
        start < now.length &&
        identical(old[start], now[start])) {
      start++;
    }
    var oldEnd = old.length;
    var nowEnd = now.length;
    while (oldEnd > start &&
        nowEnd > start &&
        identical(old[oldEnd - 1], now[nowEnd - 1])) {
      oldEnd--;
      nowEnd--;
    }
    final rows = <StoredMessagesCompanion>[
      for (var i = start; i < nowEnd; i++)
        StoredMessagesCompanion.insert(
          id: now[i].id,
          seq: i,
          data: jsonEncode(_stored(now[i])),
        ),
    ];
    final staying = {for (var i = start; i < nowEnd; i++) now[i].id};
    final gone = [
      for (var i = start; i < oldEnd; i++)
        if (!staying.contains(old[i].id)) old[i].id,
    ];
    // Messages after the stretch keep their order but move along by this
    // many places (some went in or out before them).
    final shift = nowEnd - oldEnd;
    final shiftFrom = oldEnd;
    final moved = shift != 0 && oldEnd < old.length;
    _remember();
    _rewrite = false;
    if (kept.isEmpty && rows.isEmpty && gone.isEmpty && !moved && !rewrite) {
      return _writing;
    }
    return _writing = _writing.catchError((Object _) {}).then((_) async {
      try {
        await _db.transaction(() async {
          if (rewrite) await _db.delete(_db.storedMessages).go();
          if (moved) {
            await _db.customStatement(
              'UPDATE stored_messages SET seq = seq + ? WHERE seq >= ?',
              [shift, shiftFrom],
            );
          }
          await _db.batch((b) {
            b
              ..insertAllOnConflictUpdate(_db.kept, kept)
              ..insertAllOnConflictUpdate(_db.storedMessages, rows);
            // In chunks: SQLite caps the values in one statement.
            for (var i = 0; i < gone.length; i += 500) {
              final chunk = gone.sublist(i, (i + 500).clamp(0, gone.length));
              b.deleteWhere(_db.storedMessages, (m) => m.id.isIn(chunk));
            }
          });
        });
      } on Object {
        // Not written: the next save writes everything again.
        _savedKept.clear();
        _rewrite = true;
        rethrow;
      }
    });
  }

  /// Points stored file paths under [from] at [to] instead (the data
  /// folder moved: a prod install's data moved into a dev profile).
  Future<void> movePaths(String from, String to) async {
    await _writing.catchError((Object _) {});
    await _db.customStatement(
      'UPDATE stored_messages SET data = replace(data, ?, ?)',
      [from, to],
    );
    await _db.customStatement('UPDATE kept SET value = replace(value, ?, ?)', [
      from,
      to,
    ]);
    await _load();
  }

  // TODO(0.37.0): remove _importJson and its call in open; see AGENT.md ›
  // Pending clean-ups.
  /// The one-time move from `moose.json` (up to 0.35) into the database.
  /// The file is renamed to `moose.json.pre-drift` after, as a backup.
  ///
  /// The app and a background isolate (a push) may both open the store
  /// first after the update: the import's first statement takes the
  /// database's write lock, so the second waits, then sees it done.
  Future<void> _importJson(Directory dir) async {
    final file = File('${dir.path}/moose.json');
    if (!file.existsSync()) return;
    var imported = false;
    await _db.transaction(() async {
      // A write first: holds the lock for the rest of this.
      await _db.customStatement(
        "INSERT OR REPLACE INTO kept(key, value) VALUES ('importing', '1')",
      );
      final done = await (_db.select(
        _db.kept,
      )..where((k) => k.key.equals('v'))).getSingleOrNull();
      if (done == null && file.existsSync()) {
        try {
          final j = (jsonDecode(await file.readAsString()) as Map)
              .cast<String, Object?>();
          _read(j);
          messages = [
            for (final m in (j['messages'] as List?) ?? const [])
              _message((m as Map).cast<String, Object?>()),
          ];
        } on Object {
          // A torn file: start from nothing rather than not at all.
        }
        await _db.batch((b) {
          b
            ..insertAllOnConflictUpdate(_db.kept, [
              for (final key in _values().keys)
                KeptCompanion.insert(key: key, value: jsonEncode(_encode(key))),
            ])
            ..insertAllOnConflictUpdate(_db.storedMessages, [
              for (final (i, m) in messages.indexed)
                StoredMessagesCompanion.insert(
                  id: m.id,
                  seq: i,
                  data: jsonEncode(_stored(m)),
                ),
            ]);
        });
        imported = true;
      }
      await _db.customStatement("DELETE FROM kept WHERE key = 'importing'");
    });
    if (!imported) return;
    try {
      await file.rename('${dir.path}/moose.json.pre-drift');
      final tmp = File('${dir.path}/moose.json.tmp');
      if (tmp.existsSync()) await tmp.delete();
    } on FileSystemException {
      // The other opener moved it already.
    }
  }

  /// Forgets the partner and the conversation (unpair).
  Future<void> clear() async {
    partner = null;
    since = null;
    securityCode = const [];
    messages = const [];
    await flush();
  }

  static StickerPack _pack(Map<String, Object?> j) => StickerPack(
    id: j['id'] as String,
    name: j['name'] as String,
    note: (j['note'] as String?) ?? '',
    stickers: [
      for (final raw in j['stickers'] as List)
        if (Wire.toBody((raw as Map).cast<String, Object?>()) case StickerBody(
          :final sticker,
        ))
          _owned(sticker, raw['from'] as String?, raw['fav'] as bool?),
    ],
  );

  static Sticker _owned(Sticker s, String? from, bool? fav) => s.isDoodle
      ? Sticker.doodle(
          id: s.id,
          strokes: s.strokes,
          favourite: fav ?? false,
          from: from ?? 'me',
        )
      : Sticker.photo(
          id: s.id,
          art: s.art,
          shape: s.shape,
          favourite: fav ?? false,
          from: from ?? 'me',
          path: s.path,
        );

  static Doodle _doodle(Map<String, Object?> j) => Doodle(
    id: j['id'] as String,
    name: j['name'] as String,
    paper: Paper.values.asNameMap()[j['paper']] ?? Paper.dotted,
    editedBy: j['by'] as String,
    editedAt: DateTime.parse(j['at'] as String),
    strokes: [
      for (final s in j['strokes'] as List)
        Wire.toStroke((s as Map).cast<String, Object?>()),
    ],
  );

  static Map<String, Object?> _stored(Message m) => {
    ...Wire.fromMessage(m, local: true),
    'me': m.fromMe,
    'd': m.delivery.name,
    if (m.reactions.isNotEmpty)
      'r': [
        for (final r in m.reactions)
          {'e': r.emoji, 'mine': r.mine, 'n': r.count},
      ],
  };

  static Message _message(Map<String, Object?> j) {
    final m = Wire.message(j);
    final fromMe = j['me'] as bool;
    final reply = m.reply;
    return Message(
      id: m.id,
      fromMe: fromMe,
      at: m.at,
      body: m.body,
      // Stored quotes are already from this phone's side.
      reply: reply == null
          ? null
          : Quote(
              fromMe: !reply.fromMe,
              text: reply.text,
              art: reply.art,
              music: reply.music,
              id: reply.id,
              sticker: reply.sticker,
            ),
      delivery: switch (Delivery.values.byName(j['d'] as String)) {
        // Still pending when the app closed: it will be retried.
        Delivery.pending => Delivery.failed,
        final d => d,
      },
      reactions: [
        for (final r in (j['r'] as List?) ?? const [])
          Reaction(
            (r as Map)['e'] as String,
            mine: r['mine'] as bool,
            count: (r['n'] as num).toInt(),
          ),
      ],
    );
  }
}
