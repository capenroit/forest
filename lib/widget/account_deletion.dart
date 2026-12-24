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
      builder: (context, setDialogState) {
        final canDelete = controller.text.trim() == 'DELETE';
        return Dialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 28, 24, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: Colors.red.shade50,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.delete_forever_rounded,
                        color: Colors.red.shade600,
                        size: 34,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Delete your account?',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF1F2430),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'This is permanent and cannot be undone.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14, color: Colors.grey.shade600),
                  ),
                  const SizedBox(height: 20),
                  _infoRow(
                    Icons.person_off_outlined,
                    Colors.red.shade600,
                    'Removed',
                    'Your sign-in and profile (name, email, role and division).',
                  ),
                  const SizedBox(height: 12),
                  _infoRow(
                    Icons.inventory_2_outlined,
                    const Color(0xFF1F674E),
                    'Kept',
                    'Field records you entered stay with your organisation, '
                        'but are no longer linked to your profile.',
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: controller,
                    autofocus: true,
                    textCapitalization: TextCapitalization.characters,
                    onChanged: (_) => setDialogState(() {}),
                    decoration: InputDecoration(
                      labelText: 'Type DELETE to confirm',
                      filled: true,
                      fillColor: const Color(0xFFF4F6F8),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(
                          color: Colors.red.shade400,
                          width: 1.5,
                        ),
                      ),
                      floatingLabelStyle: TextStyle(color: Colors.red.shade600),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(dialogContext, false),
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size.fromHeight(48),
                            foregroundColor: const Color(0xFF1F674E),
                            side: const BorderSide(color: Color(0xFFD5DBE1)),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: const Text('Cancel'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          onPressed: canDelete
                              ? () => Navigator.pop(dialogContext, true)
                              : null,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(48),
                            backgroundColor: Colors.red.shade600,
                            foregroundColor: Colors.white,
                            disabledBackgroundColor: Colors.red.shade100,
                            disabledForegroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: const Text('Delete account'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  ).whenComplete(controller.dispose);
}

Widget _infoRow(IconData icon, Color color, String title, String body) {
  return Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(icon, color: color, size: 20),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
            ),
            const SizedBox(height: 2),
            Text(
              body,
              style: TextStyle(
                fontSize: 13,
                height: 1.35,
                color: Colors.grey.shade700,
              ),
            ),
          ],
        ),
      ),
    ],
  );
}
