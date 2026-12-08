import 'package:flutter/material.dart';

import 'dispose_with_dialog.dart';

const List<String> _statusOptions = ['Active', 'Inactive'];

typedef AttendantInput = ({String name, int nurseryId, String status});

/// Add or edit form for a nursery attendant. Returns the entered values, or
/// null if cancelled.
Future<AttendantInput?> showAttendantDialog(
  BuildContext context, {
  required Map<int, String> nurseryNames,
  Map<String, dynamic>? existing,
  int? defaultNurseryId,
}) {
  final isEdit = existing != null;
  final nameController = TextEditingController(
    text: (existing?['name'] ?? '').toString(),
  );

  int? selectedNurseryId = (existing?['nursery_id'] as num?)?.toInt();
  if (selectedNurseryId != null &&
      !nurseryNames.containsKey(selectedNurseryId)) {
    selectedNurseryId = null;
  }
  selectedNurseryId ??= defaultNurseryId;
  selectedNurseryId ??=
      nurseryNames.isEmpty ? null : nurseryNames.keys.first;

  var selectedStatus = (existing?['status'] ?? 'Active').toString();
  if (!_statusOptions.contains(selectedStatus)) {
    selectedStatus = _statusOptions.first;
  }

  return showDialog<AttendantInput>(
    context: context,
    builder: disposeWithDialog(() {
      nameController.dispose();
    }, (dialogContext) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Text(isEdit ? 'Edit Attendant' : 'Add Attendant'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: nameController,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Attendant name',
                  prefixIcon: Icon(Icons.badge_outlined),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<int>(
                initialValue: selectedNurseryId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Nursery',
                  prefixIcon: Icon(Icons.park_outlined),
                  border: OutlineInputBorder(),
                ),
                items: nurseryNames.entries
                    .map((entry) => DropdownMenuItem(
                          value: entry.key,
                          child: Text(entry.value),
                        ))
                    .toList(),
                onChanged: (value) =>
                    setDialogState(() => selectedNurseryId = value),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                initialValue: selectedStatus,
                decoration: const InputDecoration(
                  labelText: 'Status',
                  prefixIcon: Icon(Icons.toggle_on_outlined),
                  border: OutlineInputBorder(),
                ),
                items: _statusOptions
                    .map((status) => DropdownMenuItem(
                          value: status,
                          child: Text(status),
                        ))
                    .toList(),
                onChanged: (value) => setDialogState(
                  () => selectedStatus = value ?? 'Active',
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Only Active attendants appear in the "Propagated By" '
                'dropdown. Set someone Inactive instead of removing them '
                'so their recorded work is kept.',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
              ),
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
              final name = nameController.text.trim();
              final nurseryId = selectedNurseryId;

              if (name.isEmpty || nurseryId == null) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Enter a name and choose a nursery.'),
                    backgroundColor: Colors.orange,
                  ),
                );
                return;
              }

              Navigator.pop(dialogContext, (
                name: name,
                nurseryId: nurseryId,
                status: selectedStatus,
              ));
            },
            child: Text(isEdit ? 'Save' : 'Add'),
          ),
        ],
      ),
    )),
  );
}

/// Asks before removing an attendant. Returns true if confirmed.
Future<bool> confirmRemoveAttendant(BuildContext context, String name) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      title: const Text('Remove Attendant?'),
      content: Text(
        'Remove "$name"? Propagation records already linked to them will '
        'lose that link. Setting them Inactive keeps the history instead.',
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

  return confirmed == true;
}
