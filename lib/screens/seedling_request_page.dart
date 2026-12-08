import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data_entry/seedling_request_form.dart';
import '../service/auth_session.dart';
import '../service/offline_sync_service.dart';
import '../service/seedling_request_photo_service.dart';
import '../widget/activity_photos_dialog.dart';
import '../widget/add_seedling_request_detail_dialog.dart';
import '../widget/side_panel.dart';

class _SeedlingRequestItem {
  final String transactionId;
  final int? requestId;
  final int? seedId;
  final String species;
  final int quantity;
  final DateTime createdAt;
  final int? nurseryId;
  final String nursery;
  final String? releaseBy;
  final String? releaseTo;
  final int? userId;

  const _SeedlingRequestItem({
    required this.transactionId,
    required this.requestId,
    required this.seedId,
    required this.species,
    required this.quantity,
    required this.createdAt,
    required this.nurseryId,
    required this.nursery,
    required this.releaseBy,
    required this.releaseTo,
    required this.userId,
  });
}

class _SeedlingRequestGroup {
  final String groupKey;
  final DateTime createdAt;
  final String releaseTo;
  final String? releaseBy;
  final List<_SeedlingRequestItem> items;

  const _SeedlingRequestGroup({
    required this.groupKey,
    required this.createdAt,
    required this.releaseTo,
    required this.releaseBy,
    required this.items,
  });

  int get totalQuantity =>
      items.fold<int>(0, (sum, item) => sum + item.quantity);

  // All items in a group come from the same request submission, so they
  // share the same creator.
  int? get userId => items.isEmpty ? null : items.first.userId;
}

class SeedlingRequestPage extends StatefulWidget {
  const SeedlingRequestPage({super.key});

  @override
  State<SeedlingRequestPage> createState() => _SeedlingRequestPageState();
}

/// Downloads and caches this page's list ahead of time, so it is available
/// offline even if the page was never opened. Throws if the download fails.
Future<void> warmSeedlingRequestCache() async {
  await OfflineSyncService.cacheRecentRows(
      'seedling_request',
      _SeedlingRequestPageState._serializeRequestGroups(
          await _SeedlingRequestPageState._fetchRequestGroups()));
}

class _SeedlingRequestPageState extends State<SeedlingRequestPage> {
  final List<_SeedlingRequestGroup> _groups = [];

  bool _isLoading = true;
  String? _errorMessage;

  /// Nursery the list is narrowed to; null shows all of them.
  int? _nurseryFilterId;

  /// Nurseries that appear in the loaded requests, by id, sorted by name.
  Map<int, String> get _nurseryOptions {
    final entries = <int, String>{
      for (final group in _groups)
        for (final item in group.items)
          if (item.nurseryId != null) item.nurseryId!: item.nursery,
    }.entries.toList()
      ..sort((a, b) => a.value.toLowerCase().compareTo(b.value.toLowerCase()));
    return Map.fromEntries(entries);
  }

  /// The filter, ignored once its nursery has no requests left.
  int? get _activeNurseryFilterId =>
      _nurseryOptions.containsKey(_nurseryFilterId) ? _nurseryFilterId : null;

  @override
  void initState() {
    super.initState();
    _loadRequests();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F5F7),
      drawer: const SidePanel(),
      appBar: AppBar(
        backgroundColor: const Color.fromARGB(255, 31, 103, 78),
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
        leading: Builder(
          builder: (context) => IconButton(
            icon: const Icon(Icons.menu),
            onPressed: () => Scaffold.of(context).openDrawer(),
          ),
        ),
        title: Row(
          children: const [
            Icon(Icons.assignment_outlined, color: Colors.white, size: 32),
            SizedBox(width: 12),
            Text(
              'Seedling Request',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
      body: RefreshIndicator(
        onRefresh: () => _loadRequests(showLoader: false),
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 18, 20, 10),
              child: Row(
                children: [
                  Text(
                    'Recent Requests',
                    style: TextStyle(
                      fontSize: 32,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF23253B),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: _buildNurseryFilter(),
            ),
            Expanded(child: _buildBody()),
          ],
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
      floatingActionButton: Container(
        decoration: BoxDecoration(
          color: const Color.fromARGB(255, 200, 230, 220),
          borderRadius: BorderRadius.circular(50),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.15),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: IconButton(
          onPressed: _openDataEntryDialog,
          icon: const Icon(
            Icons.add,
            color: Color.fromARGB(255, 31, 103, 78),
          ),
          iconSize: 35,
          tooltip: 'Add seedling request',
        ),
      ),
    );
  }

  Widget _buildNurseryFilter() {
    final selected = _activeNurseryFilterId;

    return DropdownButtonFormField<int?>(
      // Rebuilt when the selection changes underneath it, e.g. on reload.
      key: ValueKey(selected),
      initialValue: selected,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: 'Filter by nursery',
        prefixIcon: const Icon(Icons.park_outlined),
        filled: true,
        fillColor: Colors.white,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide.none,
        ),
      ),
      items: [
        const DropdownMenuItem<int?>(
          value: null,
          child: Text('All nurseries'),
        ),
        ..._nurseryOptions.entries.map(
          (entry) => DropdownMenuItem<int?>(
            value: entry.key,
            child: Text(entry.value, overflow: TextOverflow.ellipsis),
          ),
        ),
      ],
      onChanged: (value) => setState(() => _nurseryFilterId = value),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_errorMessage != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _errorMessage!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.redAccent),
              ),
              const SizedBox(height: 10),
              ElevatedButton(
                onPressed: _loadRequests,
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    if (_groups.isEmpty) {
      return const Center(
        child: Text(
          'No seedling requests yet.',
          style: TextStyle(fontSize: 16, color: Color(0xFF636780)),
        ),
      );
    }

    final nurseryId = _activeNurseryFilterId;
    final visibleGroups = nurseryId == null
        ? _groups
        : _groups
            .where((group) =>
                group.items.any((item) => item.nurseryId == nurseryId))
            .toList();

    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 88),
      itemCount: visibleGroups.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        return _buildRequestCard(visibleGroups[index]);
      },
    );
  }

  Widget _buildRequestCard(_SeedlingRequestGroup group) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => _showGroupDetailsDialog(group),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          boxShadow: const [
            BoxShadow(
              color: Color(0x11000000),
              blurRadius: 8,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Row(
          children: [
            Expanded(
              flex: 3,
              child: _buildInlineField(
                label: 'Release To',
                value: group.releaseTo.trim().isEmpty
                    ? 'Unspecified'
                    : group.releaseTo,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: _buildInlineField(
                label: 'Date',
                value: _formatDate(group.createdAt),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '${group.items.length} species',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Colors.grey.shade600,
              ),
            ),
            const SizedBox(width: 8),
            const Icon(
              Icons.chevron_right_rounded,
              color: Color(0xFF777A90),
            ),
            PopupMenuButton<String>(
              icon: const Icon(
                Icons.more_vert_rounded,
                color: Color(0xFF777A90),
              ),
              onSelected: (value) => _onActivityMenuSelected(group, value),
              itemBuilder: (context) => [
                const PopupMenuItem<String>(
                  value: 'photos',
                  child: Text('Photos'),
                ),
                const PopupMenuItem<String>(
                  value: 'edit',
                  child: Text('Edit'),
                ),
                // Only the request's creator or an admin can delete it.
                if (AuthSession.canDeleteBySeqId(group.userId))
                  const PopupMenuItem<String>(
                    value: 'remove',
                    child: Text('Remove'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInlineField({required String label, required String value}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: Color(0xFF777A90),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: Color(0xFF25273B),
            height: 1.1,
          ),
        ),
      ],
    );
  }

  Future<void> _showGroupDetailsDialog(_SeedlingRequestGroup group) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return Dialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          insetPadding: const EdgeInsets.all(16),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              color: Colors.white,
            ),
            constraints: const BoxConstraints(maxWidth: 450, maxHeight: 550),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: double.infinity,
                  decoration: const BoxDecoration(
                    gradient: LinearGradient(
                      colors: [Color(0xFF1F674E), Color(0xFF1B8B5E)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.only(
                      topLeft: Radius.circular(20),
                      topRight: Radius.circular(20),
                    ),
                  ),
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.assignment_outlined,
                          color: Colors.white,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              group.releaseTo.trim().isEmpty
                                  ? 'Unspecified'
                                  : group.releaseTo,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                            Text(
                              '${_formatDate(group.createdAt)} • Total: ${group.totalQuantity}',
                              style: const TextStyle(
                                fontSize: 11,
                                color: Colors.white70,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                  child: Row(
                    children: [
                      Text(
                        'Species',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Colors.grey.shade700,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        'Quantity',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Colors.grey.shade700,
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                    itemCount: group.items.length,
                    separatorBuilder: (_, __) => const Divider(height: 16),
                    itemBuilder: (context, index) {
                      final item = group.items[index];
                      return Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  item.species.trim().isEmpty
                                      ? 'Unspecified'
                                      : item.species,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF25273B),
                                  ),
                                ),
                                Text(
                                  item.nursery.trim().isEmpty
                                      ? 'Unspecified nursery'
                                      : item.nursery,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.grey.shade600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            item.quantity.toString(),
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF1B8B5E),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                if (group.items.first.requestId != null)
                  TextButton.icon(
                    onPressed: () => _viewPhotos(group),
                    icon: const Icon(Icons.photo_library_outlined),
                    label: const Text('View Photos'),
                  ),
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: SizedBox(
                    width: double.infinity,
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: const Text('Close'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _viewPhotos(_SeedlingRequestGroup group) async {
    final requestId = group.items.first.requestId;
    if (requestId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No photos available for this request.')),
      );
      return;
    }

    await showActivityPhotosDialog(
      context: context,
      title:
          'Photos — ${group.releaseTo.trim().isEmpty ? 'Seedling Request' : group.releaseTo.trim()}',
      loadPhotos: () async {
        final photos = await SeedlingRequestPhotoService.load(requestId);
        return photos
            .map((photo) => ActivityPhoto(url: photo.url, name: photo.name))
            .toList();
      },
    );
  }

  Future<void> _onActivityMenuSelected(
    _SeedlingRequestGroup group,
    String action,
  ) async {
    if (action == 'photos') {
      await _viewPhotos(group);
      return;
    }

    if (action == 'edit') {
      await _openDataEntryDialog(group: group);
      return;
    }

    if (action == 'remove') {
      await _removeRequest(group);
    }
  }

  Future<void> _removeRequest(_SeedlingRequestGroup group) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove Request'),
        content: Text(
          group.items.length > 1
              ? 'Are you sure you want to remove this request? All ${group.items.length} species in this request will be removed.'
              : 'Are you sure you want to remove this request?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Remove'),
          ),
        ],
      ),
    );

    if (confirm != true) {
      return;
    }

    final ids = group.items
        .map((item) => item.transactionId)
        .where((id) => id.isNotEmpty)
        .toList();

    if (ids.isEmpty) return;

    try {
      await Supabase.instance.client
          .from('seedling_transaction')
          .delete()
          .inFilter('id', ids);

      // A later request can be given this transaction_id again (max + 1), so
      // its photo links must not be left behind.
      final requestId = group.items.first.requestId;
      if (requestId != null) {
        try {
          await SeedlingRequestPhotoService.removeForRequest(requestId);
        } catch (_) {
          // The request itself is already removed.
        }
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Request removed.'),
          backgroundColor: Color(0xFF1B8B5E),
        ),
      );
      await _loadRequests(showLoader: false);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to remove request: $e'),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  static Future<List<_SeedlingRequestGroup>> _fetchRequestGroups() async {
    final supabase = Supabase.instance.client;

    final releaseTypeRow = await supabase
        .from('seedling_transaction_type')
        .select('id')
        .ilike('transaction_type', 'release')
        .maybeSingle();

    final releaseTypeId = (releaseTypeRow?['id'] as num?)?.toInt();

    var query = supabase
        .from('seedling_transaction')
        .select(
            'id, transaction_id, seed_id, nursery_id, seedling_count, release_by, release_to, created_at, transaction_type_id, user_id');

    if (releaseTypeId != null) {
      query = query.eq('transaction_type_id', releaseTypeId);
    }

    final transactionRows =
        await query.order('created_at', ascending: false).limit(200);

    final parsedTransactions =
        (transactionRows as List<dynamic>).cast<Map<String, dynamic>>();

    final seedIds = parsedTransactions
        .map((row) => (row['seed_id'] as num?)?.toInt())
        .whereType<int>()
        .toSet()
        .toList();
    final nurseryIds = parsedTransactions
        .map((row) => (row['nursery_id'] as num?)?.toInt())
        .whereType<int>()
        .toSet()
        .toList();

    final Map<int, String> seedNameById = {};
    final Map<int, String> nurseryNameById = {};

    if (seedIds.isNotEmpty) {
      final seedRows = await supabase
          .from('seedling_list')
          .select('seq_id, seedling_name')
          .inFilter('seq_id', seedIds);

      for (final row
          in (seedRows as List<dynamic>).cast<Map<String, dynamic>>()) {
        final id = (row['seq_id'] as num?)?.toInt();
        final name = (row['seedling_name'] ?? '').toString();
        if (id != null) {
          seedNameById[id] = name;
        }
      }
    }

    if (nurseryIds.isNotEmpty) {
      final nurseryRows = await supabase
          .from('seedling_nursery')
          .select('seq_id, name')
          .inFilter('seq_id', nurseryIds);

      for (final row
          in (nurseryRows as List<dynamic>).cast<Map<String, dynamic>>()) {
        final id = (row['seq_id'] as num?)?.toInt();
        final nurseryName = (row['name'] ?? '').toString();
        if (id != null) {
          nurseryNameById[id] = nurseryName;
        }
      }
    }

    final loadedItems = parsedTransactions.map((row) {
      final seedId = (row['seed_id'] as num?)?.toInt();
      final nurseryId = (row['nursery_id'] as num?)?.toInt();
      final createdAtRaw = (row['created_at'] ?? '').toString();
      final createdAt = DateTime.tryParse(createdAtRaw) ?? DateTime.now();

      return _SeedlingRequestItem(
        transactionId: (row['id'] ?? '').toString(),
        requestId: (row['transaction_id'] as num?)?.toInt(),
        seedId: seedId,
        species: seedNameById[seedId] ?? 'Unspecified',
        quantity: (row['seedling_count'] as num?)?.toInt() ?? 0,
        createdAt: createdAt,
        nurseryId: nurseryId,
        nursery: nurseryNameById[nurseryId] ?? 'Unspecified',
        releaseBy: (row['release_by'] ?? '').toString(),
        releaseTo: (row['release_to'] ?? '').toString(),
        userId: (row['user_id'] as num?)?.toInt(),
      );
    }).toList();

    final Map<String, List<_SeedlingRequestItem>> grouped = {};
    for (final item in loadedItems) {
      final key = item.requestId != null
          ? 'txn:${item.requestId}'
          : '${item.createdAt.toIso8601String()}|${item.releaseTo}|${item.releaseBy}|${item.nurseryId}';
      grouped.putIfAbsent(key, () => []).add(item);
    }

    final loadedGroups = grouped.entries.map((entry) {
      final items = entry.value;
      final first = items.first;
      return _SeedlingRequestGroup(
        groupKey: entry.key,
        createdAt: first.createdAt,
        releaseTo: first.releaseTo ?? '',
        releaseBy: first.releaseBy,
        items: items,
      );
    }).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    return loadedGroups;
  }

  Future<void> _loadRequests({bool showLoader = true}) async {
    if (showLoader && mounted) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      final loadedGroups = await _fetchRequestGroups();

      // Keep the offline fallback cache current with what's on screen now,
      // so going offline mid-session still falls back to today's data.
      unawaited(OfflineSyncService.cacheRecentRows(
          'seedling_request', _serializeRequestGroups(loadedGroups)));

      if (!mounted) return;
      setState(() {
        _groups
          ..clear()
          ..addAll(loadedGroups);
        _isLoading = false;
        _errorMessage = null;
      });
    } catch (e) {
      // Live fetch failed — most likely offline. Fall back to the rows
      // cached from this page's own last successful load instead of
      // leaving the screen blank/erroring when there's perfectly good
      // cached data to show.
      final cachedRows =
          await OfflineSyncService.getCachedRecentRows('seedling_request');

      if (!mounted) return;

      if (cachedRows.isEmpty) {
        setState(() {
          _isLoading = false;
          _errorMessage = OfflineSyncService.friendlyErrorMessage(e);
        });
        return;
      }

      setState(() {
        _groups
          ..clear()
          ..addAll(_deserializeRequestGroups(cachedRows));
        _isLoading = false;
        _errorMessage = null;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("You're offline — showing the last saved requests."),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }
  }

  /// Flattens [_SeedlingRequestGroup] (including its nested item list) into
  /// plain JSON-safe maps for OfflineSyncService's generic cache, and the
  /// matching reverse conversion for reading it back.
  static List<Map<String, dynamic>> _serializeRequestGroups(
      List<_SeedlingRequestGroup> groups) {
    return groups
        .map((group) => {
              'group_key': group.groupKey,
              'created_at': group.createdAt.toIso8601String(),
              'release_to': group.releaseTo,
              'release_by': group.releaseBy,
              'items': group.items
                  .map((item) => {
                        'transaction_id': item.transactionId,
                        'request_id': item.requestId,
                        'seed_id': item.seedId,
                        'species': item.species,
                        'quantity': item.quantity,
                        'created_at': item.createdAt.toIso8601String(),
                        'nursery_id': item.nurseryId,
                        'nursery': item.nursery,
                        'release_by': item.releaseBy,
                        'release_to': item.releaseTo,
                        'user_id': item.userId,
                      })
                  .toList(),
            })
        .toList();
  }

  List<_SeedlingRequestGroup> _deserializeRequestGroups(
      List<Map<String, dynamic>> rows) {
    return rows.map((row) {
      final itemsRaw = (row['items'] as List?) ?? const [];
      final items = itemsRaw.map((entry) {
        final map = Map<String, dynamic>.from(entry as Map);
        return _SeedlingRequestItem(
          transactionId: (map['transaction_id'] ?? '').toString(),
          requestId: (map['request_id'] as num?)?.toInt(),
          seedId: (map['seed_id'] as num?)?.toInt(),
          species: (map['species'] ?? 'Unspecified').toString(),
          quantity: (map['quantity'] as num?)?.toInt() ?? 0,
          createdAt: DateTime.tryParse((map['created_at'] ?? '').toString()) ??
              DateTime.now(),
          nurseryId: (map['nursery_id'] as num?)?.toInt(),
          nursery: (map['nursery'] ?? 'Unspecified').toString(),
          releaseBy: (map['release_by'] ?? '').toString(),
          releaseTo: (map['release_to'] ?? '').toString(),
          userId: (map['user_id'] as num?)?.toInt(),
        );
      }).toList();

      return _SeedlingRequestGroup(
        groupKey: (row['group_key'] ?? '').toString(),
        createdAt: DateTime.tryParse((row['created_at'] ?? '').toString()) ??
            DateTime.now(),
        releaseTo: (row['release_to'] ?? '').toString(),
        releaseBy: row['release_by'] as String?,
        items: items,
      );
    }).toList();
  }

  String _formatDate(DateTime date) {
    final year = date.year.toString().padLeft(4, '0');
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }

  Future<void> _openDataEntryDialog({_SeedlingRequestGroup? group}) async {
    try {
      if (!mounted) return;
      final firstItem = group?.items.first;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => SeedlingRequestForm(
          initialRequestId: firstItem?.requestId,
          initialNurseryId: group == null
              ? _activeNurseryFilterId
              : firstItem?.nurseryId,
          initialDetails: group?.items
              .where((item) => item.seedId != null)
              .map((item) => SeedlingRequestDetail(
                    seedId: item.seedId!,
                    speciesName: item.species,
                    quantity: item.quantity,
                  ))
              .toList(),
          initialDate: group?.createdAt,
          initialReleaseBy: group?.releaseBy,
          initialReleaseTo: group?.releaseTo,
          onSave: () {
            _loadRequests();
          },
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Failed to open data entry form: $e'),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }
}
