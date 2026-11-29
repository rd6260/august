// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'august_db.dart';

// ignore_for_file: type=lint
class $StoredMessagesTable extends StoredMessages
    with TableInfo<$StoredMessagesTable, StoredMessage> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $StoredMessagesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _seqMeta = const VerificationMeta('seq');
  @override
  late final GeneratedColumn<int> seq = GeneratedColumn<int>(
    'seq',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _dataMeta = const VerificationMeta('data');
  @override
  late final GeneratedColumn<String> data = GeneratedColumn<String>(
    'data',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [id, seq, data];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'stored_messages';
  @override
  VerificationContext validateIntegrity(
    Insertable<StoredMessage> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('seq')) {
      context.handle(
        _seqMeta,
        seq.isAcceptableOrUnknown(data['seq']!, _seqMeta),
      );
    } else if (isInserting) {
      context.missing(_seqMeta);
    }
    if (data.containsKey('data')) {
      context.handle(
        _dataMeta,
        this.data.isAcceptableOrUnknown(data['data']!, _dataMeta),
      );
    } else if (isInserting) {
      context.missing(_dataMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  StoredMessage map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return StoredMessage(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      seq: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}seq'],
      )!,
      data: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}data'],
      )!,
    );
  }

  @override
  $StoredMessagesTable createAlias(String alias) {
    return $StoredMessagesTable(attachedDatabase, alias);
  }
}

class StoredMessage extends DataClass implements Insertable<StoredMessage> {
  final String id;

  /// Its place in the conversation, oldest first.
  final int seq;
  final String data;
  const StoredMessage({
    required this.id,
    required this.seq,
    required this.data,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['seq'] = Variable<int>(seq);
    map['data'] = Variable<String>(data);
    return map;
  }

  StoredMessagesCompanion toCompanion(bool nullToAbsent) {
    return StoredMessagesCompanion(
      id: Value(id),
      seq: Value(seq),
      data: Value(data),
    );
  }

  factory StoredMessage.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return StoredMessage(
      id: serializer.fromJson<String>(json['id']),
      seq: serializer.fromJson<int>(json['seq']),
      data: serializer.fromJson<String>(json['data']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'seq': serializer.toJson<int>(seq),
      'data': serializer.toJson<String>(data),
    };
  }

  StoredMessage copyWith({String? id, int? seq, String? data}) => StoredMessage(
    id: id ?? this.id,
    seq: seq ?? this.seq,
    data: data ?? this.data,
  );
  StoredMessage copyWithCompanion(StoredMessagesCompanion data) {
    return StoredMessage(
      id: data.id.present ? data.id.value : this.id,
      seq: data.seq.present ? data.seq.value : this.seq,
      data: data.data.present ? data.data.value : this.data,
    );
  }

  @override
  String toString() {
    return (StringBuffer('StoredMessage(')
          ..write('id: $id, ')
          ..write('seq: $seq, ')
          ..write('data: $data')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, seq, data);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is StoredMessage &&
          other.id == this.id &&
          other.seq == this.seq &&
          other.data == this.data);
}

class StoredMessagesCompanion extends UpdateCompanion<StoredMessage> {
  final Value<String> id;
  final Value<int> seq;
  final Value<String> data;
  final Value<int> rowid;
  const StoredMessagesCompanion({
    this.id = const Value.absent(),
    this.seq = const Value.absent(),
    this.data = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  StoredMessagesCompanion.insert({
    required String id,
    required int seq,
    required String data,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       seq = Value(seq),
       data = Value(data);
  static Insertable<StoredMessage> custom({
    Expression<String>? id,
    Expression<int>? seq,
    Expression<String>? data,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (seq != null) 'seq': seq,
      if (data != null) 'data': data,
      if (rowid != null) 'rowid': rowid,
    });
  }

  StoredMessagesCompanion copyWith({
    Value<String>? id,
    Value<int>? seq,
    Value<String>? data,
    Value<int>? rowid,
  }) {
    return StoredMessagesCompanion(
      id: id ?? this.id,
      seq: seq ?? this.seq,
      data: data ?? this.data,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (seq.present) {
      map['seq'] = Variable<int>(seq.value);
    }
    if (data.present) {
      map['data'] = Variable<String>(data.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('StoredMessagesCompanion(')
          ..write('id: $id, ')
          ..write('seq: $seq, ')
          ..write('data: $data, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $KeptTable extends Kept with TableInfo<$KeptTable, KeptData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $KeptTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _valueMeta = const VerificationMeta('value');
  @override
  late final GeneratedColumn<String> value = GeneratedColumn<String>(
    'value',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [key, value];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'kept';
  @override
  VerificationContext validateIntegrity(
    Insertable<KeptData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('key')) {
      context.handle(
        _keyMeta,
        key.isAcceptableOrUnknown(data['key']!, _keyMeta),
      );
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('value')) {
      context.handle(
        _valueMeta,
        value.isAcceptableOrUnknown(data['value']!, _valueMeta),
      );
    } else if (isInserting) {
      context.missing(_valueMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  KeptData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return KeptData(
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      value: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}value'],
      )!,
    );
  }

  @override
  $KeptTable createAlias(String alias) {
    return $KeptTable(attachedDatabase, alias);
  }
}

class KeptData extends DataClass implements Insertable<KeptData> {
  final String key;
  final String value;
  const KeptData({required this.key, required this.value});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['value'] = Variable<String>(value);
    return map;
  }

  KeptCompanion toCompanion(bool nullToAbsent) {
    return KeptCompanion(key: Value(key), value: Value(value));
  }

  factory KeptData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return KeptData(
      key: serializer.fromJson<String>(json['key']),
      value: serializer.fromJson<String>(json['value']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'key': serializer.toJson<String>(key),
      'value': serializer.toJson<String>(value),
    };
  }

  KeptData copyWith({String? key, String? value}) =>
      KeptData(key: key ?? this.key, value: value ?? this.value);
  KeptData copyWithCompanion(KeptCompanion data) {
    return KeptData(
      key: data.key.present ? data.key.value : this.key,
      value: data.value.present ? data.value.value : this.value,
    );
  }

  @override
  String toString() {
    return (StringBuffer('KeptData(')
          ..write('key: $key, ')
          ..write('value: $value')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(key, value);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is KeptData && other.key == this.key && other.value == this.value);
}

class KeptCompanion extends UpdateCompanion<KeptData> {
  final Value<String> key;
  final Value<String> value;
  final Value<int> rowid;
  const KeptCompanion({
    this.key = const Value.absent(),
    this.value = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  KeptCompanion.insert({
    required String key,
    required String value,
    this.rowid = const Value.absent(),
  }) : key = Value(key),
       value = Value(value);
  static Insertable<KeptData> custom({
    Expression<String>? key,
    Expression<String>? value,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (value != null) 'value': value,
      if (rowid != null) 'rowid': rowid,
    });
  }

  KeptCompanion copyWith({
    Value<String>? key,
    Value<String>? value,
    Value<int>? rowid,
  }) {
    return KeptCompanion(
      key: key ?? this.key,
      value: value ?? this.value,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (value.present) {
      map['value'] = Variable<String>(value.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('KeptCompanion(')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AugustDb extends GeneratedDatabase {
  _$AugustDb(QueryExecutor e) : super(e);
  $AugustDbManager get managers => $AugustDbManager(this);
  late final $StoredMessagesTable storedMessages = $StoredMessagesTable(this);
  late final $KeptTable kept = $KeptTable(this);
  late final Index storedMessagesSeq = Index(
    'stored_messages_seq',
    'CREATE INDEX stored_messages_seq ON stored_messages (seq)',
  );
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    storedMessages,
    kept,
    storedMessagesSeq,
  ];
}

typedef $$StoredMessagesTableCreateCompanionBuilder =
    StoredMessagesCompanion Function({
      required String id,
      required int seq,
      required String data,
      Value<int> rowid,
    });
typedef $$StoredMessagesTableUpdateCompanionBuilder =
    StoredMessagesCompanion Function({
      Value<String> id,
      Value<int> seq,
      Value<String> data,
      Value<int> rowid,
    });

class $$StoredMessagesTableFilterComposer
    extends Composer<_$AugustDb, $StoredMessagesTable> {
  $$StoredMessagesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get seq => $composableBuilder(
    column: $table.seq,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get data => $composableBuilder(
    column: $table.data,
    builder: (column) => ColumnFilters(column),
  );
}

class $$StoredMessagesTableOrderingComposer
    extends Composer<_$AugustDb, $StoredMessagesTable> {
  $$StoredMessagesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get seq => $composableBuilder(
    column: $table.seq,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get data => $composableBuilder(
    column: $table.data,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$StoredMessagesTableAnnotationComposer
    extends Composer<_$AugustDb, $StoredMessagesTable> {
  $$StoredMessagesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get seq =>
      $composableBuilder(column: $table.seq, builder: (column) => column);

  GeneratedColumn<String> get data =>
      $composableBuilder(column: $table.data, builder: (column) => column);
}

class $$StoredMessagesTableTableManager
    extends
        RootTableManager<
          _$AugustDb,
          $StoredMessagesTable,
          StoredMessage,
          $$StoredMessagesTableFilterComposer,
          $$StoredMessagesTableOrderingComposer,
          $$StoredMessagesTableAnnotationComposer,
          $$StoredMessagesTableCreateCompanionBuilder,
          $$StoredMessagesTableUpdateCompanionBuilder,
          (
            StoredMessage,
            BaseReferences<_$AugustDb, $StoredMessagesTable, StoredMessage>,
          ),
          StoredMessage,
          PrefetchHooks Function()
        > {
  $$StoredMessagesTableTableManager(_$AugustDb db, $StoredMessagesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$StoredMessagesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$StoredMessagesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$StoredMessagesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<int> seq = const Value.absent(),
                Value<String> data = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => StoredMessagesCompanion(
                id: id,
                seq: seq,
                data: data,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required int seq,
                required String data,
                Value<int> rowid = const Value.absent(),
              }) => StoredMessagesCompanion.insert(
                id: id,
                seq: seq,
                data: data,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$StoredMessagesTable, StoredMessage>(table),
                  BaseReferences<
                    _$AugustDb,
                    $StoredMessagesTable,
                    StoredMessage
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$StoredMessagesTableProcessedTableManager =
    ProcessedTableManager<
      _$AugustDb,
      $StoredMessagesTable,
      StoredMessage,
      $$StoredMessagesTableFilterComposer,
      $$StoredMessagesTableOrderingComposer,
      $$StoredMessagesTableAnnotationComposer,
      $$StoredMessagesTableCreateCompanionBuilder,
      $$StoredMessagesTableUpdateCompanionBuilder,
      (
        StoredMessage,
        BaseReferences<_$AugustDb, $StoredMessagesTable, StoredMessage>,
      ),
      StoredMessage,
      PrefetchHooks Function()
    >;
typedef $$KeptTableCreateCompanionBuilder = KeptCompanion Function({
  required String key,
  required String value,
  Value<int> rowid,
});
typedef $$KeptTableUpdateCompanionBuilder = KeptCompanion Function({
  Value<String> key,
  Value<String> value,
  Value<int> rowid,
});

class $$KeptTableFilterComposer extends Composer<_$AugustDb, $KeptTable> {
  $$KeptTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnFilters(column),
  );
}

class $$KeptTableOrderingComposer extends Composer<_$AugustDb, $KeptTable> {
  $$KeptTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$KeptTableAnnotationComposer extends Composer<_$AugustDb, $KeptTable> {
  $$KeptTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get key =>
      $composableBuilder(column: $table.key, builder: (column) => column);

  GeneratedColumn<String> get value =>
      $composableBuilder(column: $table.value, builder: (column) => column);
}

class $$KeptTableTableManager
    extends
        RootTableManager<
          _$AugustDb,
          $KeptTable,
          KeptData,
          $$KeptTableFilterComposer,
          $$KeptTableOrderingComposer,
          $$KeptTableAnnotationComposer,
          $$KeptTableCreateCompanionBuilder,
          $$KeptTableUpdateCompanionBuilder,
          (KeptData, BaseReferences<_$AugustDb, $KeptTable, KeptData>),
          KeptData,
          PrefetchHooks Function()
        > {
  $$KeptTableTableManager(_$AugustDb db, $KeptTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$KeptTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$KeptTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$KeptTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> key = const Value.absent(),
            Value<String> value = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) => KeptCompanion(key: key, value: value, rowid: rowid),
          createCompanionCallback: ({
            required String key,
            required String value,
            Value<int> rowid = const Value.absent(),
          }) => KeptCompanion.insert(key: key, value: value, rowid: rowid),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$KeptTable, KeptData>(table),
                  BaseReferences<_$AugustDb, $KeptTable, KeptData>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$KeptTableProcessedTableManager =
    ProcessedTableManager<
      _$AugustDb,
      $KeptTable,
      KeptData,
      $$KeptTableFilterComposer,
      $$KeptTableOrderingComposer,
      $$KeptTableAnnotationComposer,
      $$KeptTableCreateCompanionBuilder,
      $$KeptTableUpdateCompanionBuilder,
      (KeptData, BaseReferences<_$AugustDb, $KeptTable, KeptData>),
      KeptData,
      PrefetchHooks Function()
    >;

class $AugustDbManager {
  final _$AugustDb _db;
  $AugustDbManager(this._db);
  $$StoredMessagesTableTableManager get storedMessages =>
      $$StoredMessagesTableTableManager(_db, _db.storedMessages);
  $$KeptTableTableManager get kept => $$KeptTableTableManager(_db, _db.kept);
}
