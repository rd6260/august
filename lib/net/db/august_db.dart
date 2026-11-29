import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';

part 'august_db.g.dart';

/// One message as this phone keeps it: its id, its place in the chat, and
/// the message itself as JSON (its wire form plus this phone's own fields:
/// who sent it, delivery, reactions, file paths). A change rewrites only
/// its own row.
@TableIndex(name: 'stored_messages_seq', columns: {#seq})
class StoredMessages extends Table {
  TextColumn get id => text()();

  /// Its place in the conversation, oldest first.
  IntColumn get seq => integer()();
  TextColumn get data => text()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Everything else, a JSON value under each of the keys the old
/// `moose.json` had at its top level (partner, settings, theme, doodles,
/// stickers, …): small, and each written only when it changes.
class Kept extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

/// August's on-phone database, `august.db` in the data folder. SQLite runs
/// on a background isolate, so reads and writes never hold up the UI. WAL
/// in app-private storage, so the push handler and the background check
/// can read while the app writes.
@DriftDatabase(tables: [StoredMessages, Kept])
class AugustDb extends _$AugustDb {
  AugustDb(super.e);

  static AugustDb open(File file) => AugustDb(
    NativeDatabase.createInBackground(
      file,
      setup: (db) {
        db
          // The dev flavor's profiles live in the phone's shared storage
          // (/storage/emulated/0/August), behind Android's FUSE layer,
          // where WAL's memory-mapped -shm file isn't dependable: the
          // classic rollback journal there (readers wait out a write).
          ..execute(
            file.path.startsWith('/storage/')
                ? 'PRAGMA journal_mode = DELETE'
                : 'PRAGMA journal_mode = WAL',
          )
          // Another isolate holding the write lock (a first-run import):
          // wait for it rather than fail.
          ..execute('PRAGMA busy_timeout = 30000');
      },
    ),
  );

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      // The app and a push may open a new database at the same moment:
      // whichever is second finds things made already, which is fine.
      for (final e in allSchemaEntities) {
        try {
          await m.create(e);
        } on Object {
          // Made by the other one.
        }
      }
    },
  );
}
