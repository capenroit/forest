import 'package:flutter/material.dart';

import '../service/api_service.dart';
import '../service/auth_session.dart';
import '../service/nursery_attendant_service.dart';
import '../service/offline_sync_service.dart';
import '../widget/attendant_dialogs.dart';

/// Manages the nursery attendant roster that feeds the "Propagated By"
/// dropdown on the propagation form.
///
/// Nurseries are scoped by division (access_level 1 sees every division,
/// everyone else only their own), and editing is limited to admins —
/// mirroring SettingNurseryPage, which this sits alongside.
class SettingNurseryAttendantPage extends StatefulWidget {
  const SettingNurseryAttendantPage({super.key});

  @override
  State<SettingNurseryAttendantPage> createState() =>
      _SettingNurseryAttendantPageState();
}

class _SettingNurseryAttendantPageState
    extends State<SettingNurseryAttendantPage> {
  final TextEditingController _searchController = TextEditingController();

  bool _isLoading = true;
  bool _isSaving = false;
  String? _errorMessage;
  String _searchQuery = '';

  /// Nursery the list is narrowed to; null shows all of them.
  int? _nurseryFilterId;

  /// Nurseries this user may assign attendants to, by seq_id.
  Map<int, String> _nurseryNames = {};
  List<Map<String, dynamic>> _attendants = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final nurseryRows = await ApiService.getSeedlingNurseryRows();
      final divisionTypeId = NurseryAttendantService.scopedDivisionTypeId();

      final visible = <int, String>{};
      for (final row in nurseryRows) {
        final seqId = (row['seq_id'] as num?)?.toInt();
        final divType = (row['div_type'] as num?)?.toInt();
        if (seqId == null) continue;
        if (divisionTypeId != null && divType != divisionTypeId) continue;
        visible[seqId] = (row['name'] ?? '').toString();
      }

      final attendants = await NurseryAttendantService.getAttendants(
        nurseryIds: visible.keys.toList(),
      );

      if (!mounted) return;
      setState(() {
        _nurseryNames = visible;
        if (!visible.containsKey(_nurseryFilterId)) _nurseryFilterId = null;
        _attendants = attendants;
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

  Future<void> _showAttendantDialog({Map<String, dynamic>? existing}) async {
    final input = await showAttendantDialog(
      context,
      nurseryNames: _nurseryNames,
      existing: existing,
      defaultNurseryId: _nurseryFilterId,
    );
    if (input == null || !mounted) return;

    await _save(
      existing: existing,
      name: input.name,
      nurseryId: input.nurseryId,
      status: input.status,
    );
  }

  Future<void> _save({
    Map<String, dynamic>? existing,
    required String name,
    required int nurseryId,
    required String status,
  }) async {
    setState(() => _isSaving = true);
    try {
      if (existing == null) {
        await NurseryAttendantService.addAttendant(
          name: name,
          nurseryId: nurseryId,
          status: status,
        );
      } else {
        await NurseryAttendantService.updateAttendant(
          seqId: (existing['seq_id'] as num).toInt(),
          name: name,
          nurseryId: nurseryId,
          status: status,
        );
      }

      if (!mounted) return;
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$name saved.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e'), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _confirmDelete(Map<String, dynamic> row) async {
    final name = (row['name'] ?? '').toString();
    if (!await confirmRemoveAttendant(context, name)) return;

    try {
      await NurseryAttendantService.deleteAttendant(
        (row['seq_id'] as num).toInt(),
      );
      if (!mounted) return;
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$name removed.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$e'), backgroundColor: Colors.red),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchQuery.toLowerCase();
    final nurseryOptions = _nurseryNames.entries.toList()
      ..sort((a, b) => a.value.toLowerCase().compareTo(b.value.toLowerCase()));
    final filtered = _attendants.where((row) {
      if (_nurseryFilterId != null &&
          (row['nursery_id'] as num?)?.toInt() != _nurseryFilterId) {
        return false;
      }
      final name = (row['name'] ?? '').toString().toLowerCase();
      final nursery =
          (_nurseryNames[(row['nursery_id'] as num?)?.toInt()] ?? '')
              .toLowerCase();
      return name.contains(query) || nursery.contains(query);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Nursery Attendants'),
        backgroundColor: const Color.fromARGB(255, 31, 103, 78),
        foregroundColor: Colors.white,
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              elevation: 1,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Attendant Roster',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (AuthSession.isAdmin)
                          ElevatedButton.icon(
                            onPressed: (_isSaving || _nurseryNames.isEmpty)
                                ? null
                                : () => _showAttendantDialog(),
                            icon: const Icon(Icons.add),
                            label: const Text('Add'),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'These names fill the "Propagated By" dropdown when '
                      'recording propagation from Seedling Inventory.',
                      style:
                          TextStyle(fontSize: 12, color: Colors.grey.shade700),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int?>(
                      initialValue: _nurseryFilterId,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: 'Filter by nursery',
                        prefixIcon: const Icon(Icons.park_outlined),
                        filled: true,
                        fillColor: Colors.grey.shade100,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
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
                        ...nurseryOptions.map(
                          (entry) => DropdownMenuItem<int?>(
                            value: entry.key,
                            child: Text(
                              entry.value,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                      onChanged: (value) =>
                          setState(() => _nurseryFilterId = value),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _searchController,
                      onChanged: (value) =>
                          setState(() => _searchQuery = value.trim()),
                      decoration: InputDecoration(
                        hintText: 'Search attendant or nursery',
                        prefixIcon: const Icon(Icons.search),
                        suffixIcon: _searchQuery.isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.close),
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() => _searchQuery = '');
                                },
                              ),
                        filled: true,
                        fillColor: Colors.grey.shade100,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (_isLoading)
              const Padding(
                padding: EdgeInsets.only(top: 30),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_errorMessage != null)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _errorMessage!,
                        style: const TextStyle(color: Colors.redAccent),
                      ),
                      const SizedBox(height: 10),
                      ElevatedButton(
                        onPressed: _load,
                        child: const Text('Retry'),
                      ),
                    ],
                  ),
                ),
              )
            else if (_nurseryNames.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'No nurseries are available for your division yet. Add a '
                    'nursery first, then its attendants.',
                  ),
                ),
              )
            else if (_attendants.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No attendants added yet.'),
                ),
              )
            else if (filtered.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No attendants match your filter or search.'),
                ),
              )
            else
              ...filtered.map(_buildAttendantCard),
          ],
        ),
      ),
    );
  }

  Widget _buildAttendantCard(Map<String, dynamic> row) {
    final nurseryId = (row['nursery_id'] as num?)?.toInt();
    final nurseryName = _nurseryNames[nurseryId] ?? 'Unknown nursery';
    final status = (row['status'] ?? '').toString();
    final isActive = status == 'Active';

    return Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor:
              isActive ? const Color(0xFF1B8B5E) : Colors.grey.shade400,
          child: const Icon(Icons.person, color: Colors.white, size: 20),
        ),
        title: Text((row['name'] ?? '').toString()),
        subtitle: Text('$nurseryName • $status'),
        trailing: AuthSession.isAdmin
            ? PopupMenuButton<String>(
                onSelected: (value) {
                  if (value == 'edit') {
                    _showAttendantDialog(existing: row);
                  } else if (value == 'remove') {
                    _confirmDelete(row);
                  }
                },
                itemBuilder: (context) => const [
                  PopupMenuItem(value: 'edit', child: Text('Edit')),
                  PopupMenuItem(value: 'remove', child: Text('Remove')),
                ],
              )
            : null,
      ),
    );
  }
}
