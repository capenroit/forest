import 'package:flutter/material.dart';

import '../screens/data_loading_screen.dart';
import '../service/offline_sync_service.dart';

/// Dashboard AppBar action: uploads records saved offline, then downloads
/// fresh data for offline use. Hidden where offline mode isn't supported.
class SyncButton extends StatelessWidget {
  const SyncButton({super.key, required this.onSynced, this.color});

  /// Called after the sync screen closes, to reload what's on screen.
  final VoidCallback onSynced;
  final Color? color;

  Future<void> _sync(BuildContext context) async {
    final online = await OfflineSyncService.hasInternetConnection();
    if (!context.mounted) return;

    if (!online) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No internet connection. Go online to sync.'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => const DataLoadingScreen(isManualSync: true),
      ),
    );
    onSynced();
  }

  @override
  Widget build(BuildContext context) {
    if (!OfflineSyncService.isOfflineCapable) return const SizedBox.shrink();

    return IconButton(
      icon: Icon(Icons.sync, color: color),
      tooltip: 'Sync data for offline use',
      onPressed: () => _sync(context),
    );
  }
}
