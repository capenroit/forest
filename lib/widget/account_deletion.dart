import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../screens/login_screen.dart';
import '../service/auth_session.dart';
import '../service/offline_credential_store.dart';
import '../service/offline_sync_service.dart';

/// Deletes the signed-in user's own account through the delete_my_account()
/// database function (add_delete_my_account.sql), then returns to sign-in.
///
/// Shared by the Settings page and the user-details sheet in the side panel.
/// [context] is only used up front (to grab the navigator and messenger), so
/// it is safe to call this right after closing the sheet that started it.
/// [onBusyChanged] is told when the deletion itself starts and stops.
Future<void> confirmAndDeleteAccount(
  BuildContext context, {
  ValueChanged<bool>? onBusyChanged,
}) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  final messenger = ScaffoldMessenger.of(context);

  final confirmed = await _confirmDeleteAccount(navigator.context);
  if (confirmed != true) return;

  if (!await OfflineSyncService.hasInternetConnection()) {
    messenger.showSnackBar(
      const SnackBar(
        content:
            Text('No internet connection. Go online to delete your account.'),
        backgroundColor: Colors.orange,
      ),
    );
    return;
  }

  onBusyChanged?.call(true);
  try {
    // Records saved offline would otherwise be left behind unsent.
    if (await OfflineSyncService.getPendingCount() > 0) {
      await OfflineSyncService.syncAll();
      if (await OfflineSyncService.getPendingCount() > 0) {
        throw Exception(
          'Some records saved on this device could not be sent yet. '
          'Try again when the connection is better.',
        );
      }
    }

    final client = Supabase.instance.client;
    await client.rpc('delete_my_account');

    // The account is gone; sign-out may fail on the dead session, and that
    // is fine as long as the device forgets it.
    try {
      await client.auth.signOut();
    } catch (_) {}
    AuthSession.currentUser = null;
    await AuthSession.clearCachedUser();
    await OfflineCredentialStore.clear();

    navigator.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  } catch (e) {
    onBusyChanged?.call(false);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          'Unable to delete account: ${OfflineSyncService.friendlyErrorMessage(e)}',
        ),
        backgroundColor: Colors.red,
      ),
    );
  }
}

Future<bool?> _confirmDeleteAccount(BuildContext context) {
  final controller = TextEditingController();
  return showDialog<bool>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
        title: const Text('Delete my account'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'This permanently deletes your sign-in and your profile '
              '(name, email, role and division). It cannot be undone.\n\n'
              'Field records you entered stay with your organisation but '
              'are no longer linked to your profile.',
            ),
            const SizedBox(height: 16),
            TextField(
              controller: controller,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Type DELETE to confirm',
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => setDialogState(() {}),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: controller.text.trim() == 'DELETE'
                ? () => Navigator.pop(dialogContext, true)
                : null,
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('Delete account'),
          ),
        ],
      ),
    ),
  ).whenComplete(controller.dispose);
}
