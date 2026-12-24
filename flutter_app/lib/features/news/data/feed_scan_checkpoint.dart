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
            attempts: switch (row.payload['attempts']) { int n => n.clamp(0, 3), _ => 0 },
            done: row.payload['done'] == true,
            reason: switch (row.payload['reason']) { String value => value, _ => '' },
          ),
      };

  Future<void> save(String id, int attempts, {required bool done, String reason = ''}) =>
      store.put(bucket, StoredDocument(id, {
        'attempts': attempts, 'done': done, 'reason': reason,
      }, DateTime.now()));
}
