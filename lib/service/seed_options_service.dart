import 'package:supabase_flutter/supabase_flutter.dart';

import 'lookup_service.dart';
import 'offline_sync_service.dart';

/// Dropdown data for the Seed for a Forest form. Each list is read from the
/// server and saved on the device, and the saved copy is used when the server
/// can't be reached. With [throwOnError] a failed download throws instead, so
/// the sync screen can report it.
class SeedOptionsService {
  static Future<List<LookupOption>> seedlings({bool throwOnError = false}) async {
    final rows = await _fetchWithCache(
      'seed_options_seedlings',
      () => Supabase.instance.client
          .from('seedling_list')
          .select('seq_id, seedling_name'),
      throwOnError,
    );
    return _toOptions(rows, 'seq_id', 'seedling_name');
  }

  static Future<List<LookupOption>> mangroves({bool throwOnError = false}) async {
    final rows = await _fetchWithCache(
      'seed_options_mangroves',
      () => Supabase.instance.client.from('mangrove_list').select('id, name'),
      throwOnError,
    );
    return _toOptions(rows, 'id', 'name');
  }

  /// Nurseries of one division: 1 = forest (FMS), 2 = mangrove (CRM).
  static Future<List<LookupOption>> nurseries(int divisionType) async {
    final rows = await LookupService.getNurseryRows(refresh: true);
    return _toOptions(
      rows.where((row) => (row['div_type'] as num?)?.toInt() == divisionType),
      'seq_id',
      'name',
    );
  }

  /// Downloads the active attendants of every nursery, so any nursery can be
  /// picked offline.
  static Future<List<Map<String, dynamic>>> attendantRows(
          {bool throwOnError = false}) =>
      _fetchWithCache(
        'seed_options_attendants',
        () => Supabase.instance.client
            .from('nursery_attendant')
            .select('seq_id, name, nursery_id')
            .eq('status', 'Active'),
        throwOnError,
      );

  static Future<List<LookupOption>> attendants(int nurseryId) async {
    final rows = await attendantRows();
    return _toOptions(
      rows.where((row) => (row['nursery_id'] as num?)?.toInt() == nurseryId),
      'seq_id',
      'name',
    );
  }

  static Future<List<Map<String, dynamic>>> _fetchWithCache(
    String key,
    Future<List<Map<String, dynamic>>> Function() query,
    bool throwOnError,
  ) async {
    try {
      final rows = await query().timeout(const Duration(seconds: 8));
      await OfflineSyncService.cacheRecentRows(key, rows);
      return rows;
    } catch (_) {
      if (throwOnError) rethrow;
      return OfflineSyncService.getCachedRecentRows(key);
    }
  }

  static List<LookupOption> _toOptions(
    Iterable<Map<String, dynamic>> rows,
    String idKey,
    String nameKey,
  ) {
    return rows
        .map((row) => LookupOption(
              id: (row[idKey] as num).toInt(),
              name: (row[nameKey] ?? '').toString().trim(),
            ))
        .where((option) => option.name.isNotEmpty)
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }
}
