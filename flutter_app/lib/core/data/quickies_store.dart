import 'package:quickies/core/data/technical_log.dart';
import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

class StoredDocument {
  const StoredDocument(this.id, this.payload, this.updatedAt);

  final String id;
  final Map<String, Object?> payload;
  final DateTime updatedAt;
}

abstract final class Buckets {
  static const String articles = 'articles';
  static const String bookmarks = 'bookmarks';
  static const String stations = 'station-favorites';
  static const String manualStations = 'manual-stations';
  static const String recentStations = 'recent-stations';
  static const String showFavorites = 'show-favorites';
  static const String playbackPositions = 'playback-positions';
  static const String preferences = 'preferences';
  static const String weather = 'weather';
  static const String providerCache = 'provider-cache';
  static const String readerSignals = 'reader-signals';
  static const String readerInterests = 'reader-interests';
  static const String reports = 'article-reports';
  static const String importMarkers = 'import-markers';
  static const String backgroundWork = 'background-work';
}

abstract interface class DocumentStore {
  Future<List<StoredDocument>> read(String bucket, {int? limit});
  Future<StoredDocument?> get(String bucket, String id);
  Future<void> put(String bucket, StoredDocument document);
  Future<void> putMany(String bucket, Iterable<StoredDocument> documents);
  Future<void> delete(String bucket, String id);
  Future<void> prune(
    String bucket, {
    required int maxEntries,
    required DateTime before,
  });
  Future<bool> beginWork(String name, String owner, Duration expiresAfter);
  Future<void> finishWork(String name, String owner);
}

class QuickiesStore implements DocumentStore {
  QuickiesStore._(this.database);

  final Database database;

  static Future<QuickiesStore> open({
    DatabaseFactory? factory,
    String? filename,
    bool background = false,
  }) async {
    final DatabaseFactory backend = factory ?? databaseFactory;
    final String path =
        filename ??
        p.join(await backend.getDatabasesPath(), 'quickies_flutter.db');
    final Database database = await tech.run(Op.databaseOpen, () => backend.openDatabase(
      path,
      options: OpenDatabaseOptions(
        // Never inherit another Flutter engine's native connection or pending
        // transaction when Android recreates the activity after a long sleep.
        singleInstance: false,
        onConfigure: (db) async {
          await db.rawQuery('PRAGMA busy_timeout = 4000');
          if (!background && path != inMemoryDatabasePath) {
            try {
              await db.rawQuery('PRAGMA journal_mode = WAL');
            } on DatabaseException catch (error) {
              tech.event(Op.databaseOpen, error: error);
            }
          }
        },
        version: 1,
        onCreate: (Database db, int version) async {
          await db.execute('''
            CREATE TABLE documents (
              bucket TEXT NOT NULL, id TEXT NOT NULL, payload TEXT NOT NULL,
              updated_at INTEGER NOT NULL, PRIMARY KEY(bucket, id)
            )
          ''');
          await db.execute(
            'CREATE INDEX documents_by_time ON documents(bucket, updated_at DESC)',
          );
        },
      ),
    ));
    return QuickiesStore._(database);
  }

  @override
  Future<bool> beginWork(String name, String owner, Duration expiresAfter) =>
      database.transaction((Transaction transaction) async {
        final DateTime now = DateTime.now();
        await transaction.delete(
          'documents',
          where: 'bucket = ? AND id = ? AND (updated_at < ? OR updated_at > ?)',
          whereArgs: <Object?>[
            Buckets.backgroundWork,
            name,
            now.subtract(expiresAfter).millisecondsSinceEpoch,
            now.add(expiresAfter).millisecondsSinceEpoch,
          ],
        );
        await transaction.insert('documents', <String, Object?>{
          'bucket': Buckets.backgroundWork,
          'id': name,
          'payload': owner,
          'updated_at': now.millisecondsSinceEpoch,
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
        return Sqflite.firstIntValue(
              await transaction.rawQuery('SELECT changes()'),
            ) ==
            1;
      });

  Future<bool> renewWork(String name, String owner) async =>
      await database.update(
        'documents',
        {'updated_at': DateTime.now().millisecondsSinceEpoch},
        where: 'bucket = ? AND id = ? AND payload = ?',
        whereArgs: [Buckets.backgroundWork, name, owner],
      ) ==
      1;

  @override
  Future<void> finishWork(String name, String owner) async {
    await database.delete(
      'documents',
      where: 'bucket = ? AND id = ? AND payload = ?',
      whereArgs: <Object?>[Buckets.backgroundWork, name, owner],
    );
  }

  @override
  Future<List<StoredDocument>> read(String bucket, {int? limit}) async {
    final List<Map<String, Object?>> rows = await tech.run(Op.databaseRead, () => database.query(
      'documents',
      where: 'bucket = ?',
      whereArgs: <Object?>[bucket],
      orderBy: 'updated_at DESC, id',
      limit: limit,
    ));
    return _readable(rows);
  }

  // Cursor over the existing time index. Never hold a read transaction across
  // frames or let a corrupt payload hide the next page.
  Future<void> readArticlePages(void Function(List<StoredDocument>) receive) async {
    const size = 128;
    int? time, rowId;
    while (true) {
      final rows = await database.rawQuery(
        'SELECT rowid, id, payload, updated_at FROM documents WHERE bucket = ? '
        '${time == null ? '' : 'AND (updated_at < ? OR (updated_at = ? AND rowid > ?)) '}'
        'ORDER BY updated_at DESC, rowid LIMIT ?',
        [Buckets.articles, if (time != null) ...[time, time, rowId], size],
      ).timeout(const Duration(seconds: 8));
      if (rows.isEmpty) return;
      receive(_readable(rows));
      if (rows.length < size) return;
      time = rows.last['updated_at']! as int;
      rowId = rows.last['rowid']! as int;
      await Future<void>.delayed(Duration.zero);
    }
  }

  static List<StoredDocument> _readable(List<Map<String, Object?>> rows) {
    final result = <StoredDocument>[];
    for (final row in rows) {
      try {
        result.add(_decode(row));
      } on FormatException catch (error, stack) {
        tech.event(Op.databaseRead, error: error, stack: stack);
        continue;
      } on TypeError {
        continue;
      } on ArgumentError {
        continue;
      }
    }
    return result;
  }

  @override
  Future<StoredDocument?> get(String bucket, String id) async {
    final List<Map<String, Object?>> rows = await tech.run(Op.databaseRead, () => database.query(
      'documents',
      where: 'bucket = ? AND id = ?',
      whereArgs: <Object?>[bucket, id],
      limit: 1,
    ));
    if (rows.isEmpty) return null;
    if (bucket == Buckets.providerCache) return _readable(rows).firstOrNull;
    return _decode(rows.single);
  }

  Future<void> updateDocument(
    String bucket,
    String id,
    Map<String, Object?> Function(Map<String, Object?>?) change,
  ) => database.transaction((transaction) async {
    final rows = await transaction.query(
      'documents',
      columns: ['payload'],
      where: 'bucket = ? AND id = ?',
      whereArgs: [bucket, id],
    );
    final before = rows.isEmpty
        ? null
        : jsonDecode(rows.single['payload']! as String) as Map<String, Object?>;
    final next = change(before);
    if (identical(next, before)) return;
    await transaction.insert('documents', {
      'bucket': bucket,
      'id': id,
      'payload': jsonEncode(next),
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  });

  @override
  Future<void> put(String bucket, StoredDocument document) =>
      putMany(bucket, <StoredDocument>[document]);

  @override
  Future<void> putMany(
    String bucket,
    Iterable<StoredDocument> documents,
  ) async {
    final Batch batch = database.batch();
    for (final StoredDocument document in documents) {
      batch.insert('documents', <String, Object?>{
        'bucket': bucket,
        'id': document.id,
        'payload': jsonEncode(document.payload),
        'updated_at': document.updatedAt.millisecondsSinceEpoch,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await tech.run(Op.databaseWrite, () => batch.commit(noResult: true));
  }

  @override
  Future<void> delete(String bucket, String id) async {
    await database.delete(
      'documents',
      where: 'bucket = ? AND id = ?',
      whereArgs: <Object?>[bucket, id],
    );
  }

  @override
  Future<void> prune(
    String bucket, {
    required int maxEntries,
    required DateTime before,
  }) async {
    await database.transaction((Transaction txn) async {
      await txn.delete(
        'documents',
        where: 'bucket = ? AND updated_at < ?',
        whereArgs: <Object?>[bucket, before.millisecondsSinceEpoch],
      );
      await txn.rawDelete(
        '''
        DELETE FROM documents WHERE bucket = ? AND id IN (
          SELECT id FROM documents WHERE bucket = ?
          ORDER BY updated_at DESC, id LIMIT -1 OFFSET ?
        )
      ''',
        <Object?>[bucket, bucket, maxEntries],
      );
    });
  }

  static StoredDocument _decode(Map<String, Object?> row) => StoredDocument(
    row['id']! as String,
    (jsonDecode(row['payload']! as String) as Map<String, Object?>),
    DateTime.fromMillisecondsSinceEpoch(row['updated_at']! as int, isUtc: true),
  );
}
