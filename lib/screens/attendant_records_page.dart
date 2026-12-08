import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../service/offline_sync_service.dart';
import '../service/seed_options_service.dart';
import '../widget/dispose_with_dialog.dart';

/// One propagation record (a seed_donation row and its species rows).
class _Record {
  _Record({
    required this.id,
    required this.date,
    required this.propagated,
    required this.plantable,
    required this.isConverted,
    required this.species,
  });

  final int id;
  final String date;
  final int propagated;
  final int plantable;

  /// Whether its seedlings were already added to Seedling Inventory.
  final bool isConverted;

  /// Raw seed_donation_data rows.
  final List<Map<String, dynamic>> species;
}

/// The records behind one attendant's Propagated and Plantable totals.
class AttendantRecordsPage extends StatefulWidget {
  const AttendantRecordsPage({
    super.key,
    required this.attendantId,
    required this.attendantName,
  });

  final int attendantId;
  final String attendantName;

  @override
  State<AttendantRecordsPage> createState() => _AttendantRecordsPageState();
}

class _AttendantRecordsPageState extends State<AttendantRecordsPage> {
  SupabaseClient get _client => Supabase.instance.client;

  bool _isLoading = true;
  String? _errorMessage;
  List<_Record> _records = [];
  Map<int, String> _seedNames = {};
  Map<int, String> _mangroveNames = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final headers = await _client
          .from('seed_donation')
          .select(
              'id, donated_date, total_count, survive, is_converted, status')
          .eq('nursery_attendant_id', widget.attendantId)
          .order('donated_date', ascending: false);

      // Accomplishment records don't count towards these totals.
      final counted =
          headers.where((row) => row['status'] != 'ACCOMPLISHMENT').toList();

      final speciesById = <int, List<Map<String, dynamic>>>{};
      if (counted.isNotEmpty) {
        final rows = await _client
            .from('seed_donation_data')
            .select(
                'seed_donation_id, seed_id, seed_count, species_type, is_mangrove')
            .inFilter('seed_donation_id', [
          for (final row in counted) row['id'],
        ]);
        for (final row in rows) {
          speciesById
              .putIfAbsent(_toInt(row['seed_donation_id']), () => [])
              .add(row);
        }
      }

      final seeds = await SeedOptionsService.seedlings();
      final mangroves = await SeedOptionsService.mangroves();

      if (!mounted) return;
      setState(() {
        _seedNames = {for (final o in seeds) o.id: o.name};
        _mangroveNames = {for (final o in mangroves) o.id: o.name};
        _records = [
          for (final row in counted)
            _Record(
              id: _toInt(row['id']),
              date: (row['donated_date'] ?? '').toString(),
              propagated: _toInt(row['total_count']),
              plantable: _toInt(row['survive']),
              isConverted: row['is_converted'] == true,
              species: speciesById[_toInt(row['id'])] ?? [],
            ),
        ];
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = OfflineSyncService.friendlyErrorMessage(e);
      });
    }
  }

  static int _toInt(dynamic value) => (value as num?)?.toInt() ?? 0;

  String _speciesName(Map<String, dynamic> row) {
    final id = _toInt(row['seed_id']);
    final names = row['is_mangrove'] == true ? _mangroveNames : _seedNames;
    return names[id] ?? 'Seed $id';
  }

  Future<void> _edit(_Record record) async {
    // total_count counts seeds only, never SEEDLING rows.
    final seedRows = record.species
        .where((row) => row['species_type'] != 'SEEDLING')
        .toList();
    final countControllers = seedRows.isEmpty
        ? [TextEditingController(text: '${record.propagated}')]
        : [
            for (final row in seedRows)
              TextEditingController(text: '${_toInt(row['seed_count'])}'),
          ];
    final plantableController =
        TextEditingController(text: '${record.plantable}');
    String? error;

    final result = await showDialog<({List<int> counts, int plantable})>(
      context: context,
      builder: disposeWithDialog(() {
        for (final controller in countControllers) {
          controller.dispose();
        }
        plantableController.dispose();
      }, (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Edit record'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < countControllers.length; i++) ...[
                  _numberField(
                    countControllers[i],
                    seedRows.isEmpty
                        ? 'Propagated'
                        : 'Propagated: ${_speciesName(seedRows[i])}',
                  ),
                  const SizedBox(height: 12),
                ],
                _numberField(
                  plantableController,
                  'Plantable',
                  enabled: record.isConverted,
                ),
                const SizedBox(height: 8),
                Text(
                  record.isConverted
                      ? 'Seedling Inventory is not changed by this edit.'
                      : 'Plantable is set when this record is converted in '
                          'Seedling Inventory.',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                ),
                if (error != null) ...[
                  const SizedBox(height: 8),
                  Text(error!, style: const TextStyle(color: Colors.red)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () {
                final counts = [
                  for (final c in countControllers)
                    int.tryParse(c.text.trim()),
                ];
                final plantable = int.tryParse(plantableController.text.trim());

                if (counts.any((n) => n == null || n < 0) ||
                    plantable == null ||
                    plantable < 0) {
                  setDialogState(
                      () => error = 'Enter whole numbers of 0 or more.');
                  return;
                }
                final values = counts.cast<int>();
                if (plantable > values.fold<int>(0, (a, b) => a + b)) {
                  setDialogState(
                      () => error = "Plantable can't exceed Propagated.");
                  return;
                }
                Navigator.pop(
                    dialogContext, (counts: values, plantable: plantable));
              },
              child: const Text('Save'),
            ),
          ],
        ),
      )),
    );
    if (result == null || !mounted) return;

    await _applyChange(() async {
      // The header goes first: if permissions block it, nothing else changes.
      final updated = await _client
          .from('seed_donation')
          .update({
            'total_count': result.counts.fold<int>(0, (a, b) => a + b),
            if (record.isConverted) 'survive': result.plantable,
          })
          .eq('id', record.id)
          .select('id');
      if (updated.isEmpty) {
        throw Exception('You may not have permission to edit this record.');
      }

      if (seedRows.isEmpty) return;
      // Species rows are rewritten, as the Seed for a Forest form does.
      var next = 0;
      final rows = [
        for (final row in record.species)
          {
            ...row,
            if (row['species_type'] != 'SEEDLING')
              'seed_count': result.counts[next++],
          },
      ];
      await _client
          .from('seed_donation_data')
          .delete()
          .eq('seed_donation_id', record.id);
      await _client.from('seed_donation_data').insert(rows);
    }, 'Record saved.');
  }

  Future<void> _remove(_Record record) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remove record?'),
        content: Text(
          'This deletes the ${record.date} record '
          '(${record.propagated} propagated, ${record.plantable} plantable). '
          'It cannot be undone.'
          '${record.isConverted ? '\n\nIts seedlings stay in Seedling Inventory.' : ''}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    await _applyChange(() async {
      await _client
          .from('seed_donation_data')
          .delete()
          .eq('seed_donation_id', record.id);
      final removed = await _client
          .from('seed_donation')
          .delete()
          .eq('id', record.id)
          .select('id');
      if (removed.isEmpty) {
        throw Exception('You may not have permission to remove this record.');
      }
    }, 'Record removed.');
  }

  Future<void> _applyChange(
    Future<void> Function() change,
    String successMessage,
  ) async {
    var message = successMessage;
    var failed = false;
    try {
      await change();
    } catch (e) {
      message = OfflineSyncService.friendlyErrorMessage(e);
      failed = true;
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: failed ? Colors.red : null,
      ),
    );
    await _load();
  }

  Widget _numberField(
    TextEditingController controller,
    String label, {
    bool enabled = true,
  }) {
    return TextField(
      controller: controller,
      enabled: enabled,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
    );
  }

  Widget _buildRecord(_Record record) {
    return Card(
      child: ListTile(
        title: Text(
          'Propagated: ${record.propagated}   •   '
          'Plantable: ${record.plantable}',
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          [
            record.date,
            for (final row in record.species)
              '${_speciesName(row)}: ${_toInt(row['seed_count'])}',
          ].join('\n'),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              tooltip: 'Edit',
              onPressed: () => _edit(record),
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
              tooltip: 'Remove',
              onPressed: () => _remove(record),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF4F5F7),
      appBar: AppBar(
        title: Text(widget.attendantName),
        backgroundColor: const Color.fromARGB(255, 31, 103, 78),
        foregroundColor: Colors.white,
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _errorMessage != null
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(_errorMessage!),
                      const SizedBox(height: 10),
                      ElevatedButton(
                        onPressed: _load,
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                )
              : _records.isEmpty
                  ? const Center(child: Text('No propagation records.'))
                  : ListView(
                      padding: const EdgeInsets.all(16),
                      children: _records.map(_buildRecord).toList(),
                    ),
    );
  }
}
