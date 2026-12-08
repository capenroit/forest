import 'package:supabase_flutter/supabase_flutter.dart';

/// Corrects seedling stock without touching past records.
///
/// A correction is a Receive row holding the difference, negative to lower
/// stock. Receive rather than Release, so it never shows up as a Seedling
/// Request.
class SeedlingInventoryService {
  const SeedlingInventoryService._();

  static const String editedDetails = 'Inventory adjustment';

  /// Also marks the species as removed from the inventory list.
  static const String deletedDetails = 'Inventory deleted';

  /// Brings [seedId]'s stock to [targets], keyed by nursery id (null for
  /// stock with no nursery). Nurseries not in [targets] are left alone.
  static Future<void> setStock({
    required int seedId,
    required Map<int?, int> targets,
    required int userSeqId,
    bool isDelete = false,
  }) async {
    final client = Supabase.instance.client;

    final typeRows = await client
        .from('seedling_transaction_type')
        .select('id, transaction_type');
    int? receiveId;
    int? releaseId;
    for (final row in typeRows) {
      final name = (row['transaction_type'] ?? '').toString().toLowerCase();
      if (name.trim() == 'receive') receiveId = (row['id'] as num).toInt();
      if (name.trim() == 'release') releaseId = (row['id'] as num).toInt();
    }
    if (receiveId == null) {
      throw Exception('Receive transaction type mapping is missing.');
    }

    // Read again now rather than trusting the figures on screen, which may be
    // stale. Paged: the server caps how many rows one request returns.
    final current = <int?, int>{};
    const pageSize = 1000;
    for (var from = 0;; from += pageSize) {
      final rows = await client
          .from('seedling_transaction')
          .select('nursery_id, transaction_type_id, seedling_count')
          .eq('seed_id', seedId)
          .order('seq_id', ascending: true)
          .range(from, from + pageSize - 1);
      for (final row in rows) {
        final nurseryId = (row['nursery_id'] as num?)?.toInt();
        final count = (row['seedling_count'] as num?)?.toInt() ?? 0;
        current[nurseryId] = (current[nurseryId] ?? 0) +
            (row['transaction_type_id'] == releaseId ? -count : count);
      }
      if (rows.length < pageSize) break;
    }

    Map<String, dynamic> adjustment(int? nurseryId, int count) => {
          'seed_id': seedId,
          'user_id': userSeqId,
          'transaction_type_id': receiveId,
          'seedling_count': count,
          'details': isDelete ? deletedDetails : editedDetails,
          'created_at': DateTime.now().toIso8601String(),
          'nursery_id': nurseryId,
        };

    final adjustments = [
      for (final target in targets.entries)
        if (target.value != (current[target.key] ?? 0))
          adjustment(target.key, target.value - (current[target.key] ?? 0)),
    ];

    // A delete still needs its marker when the stock is already zero.
    if (adjustments.isEmpty && isDelete && targets.isNotEmpty) {
      adjustments.add(adjustment(targets.keys.first, 0));
    }
    if (adjustments.isEmpty) return;

    await client.from('seedling_transaction').insert(adjustments);
  }
}
