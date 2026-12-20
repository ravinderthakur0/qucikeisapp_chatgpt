import '../../../core/data/quickies_store.dart';

/// One receipt per source, scoped to a saved setup revision.
class FeedScanCheckpoint {
  FeedScanCheckpoint(this.store, int revision) : bucket = 'rss-setup:$revision';

  final DocumentStore store;
  final String bucket;

  Future<Map<String, ({int attempts, bool done, String reason})>> load() async =>
      {
        for (final row in await store.read(bucket))
          row.id: (
            attempts: row.payload['attempts'] as int? ?? 0,
            done: row.payload['done'] == true,
            reason: row.payload['reason'] as String? ?? '',
          ),
      };

  Future<void> save(String id, int attempts, {required bool done, String reason = ''}) =>
      store.put(bucket, StoredDocument(id, {
        'attempts': attempts, 'done': done, 'reason': reason,
      }, DateTime.now()));
}
