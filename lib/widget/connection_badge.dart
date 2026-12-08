import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';

import '../service/offline_sync_service.dart';

/// Shows whether the device is online, updating when the network changes.
class ConnectionBadge extends StatefulWidget {
  const ConnectionBadge({super.key});

  @override
  State<ConnectionBadge> createState() => _ConnectionBadgeState();
}

class _ConnectionBadgeState extends State<ConnectionBadge> {
  StreamSubscription<List<ConnectivityResult>>? _subscription;

  /// Null until the first check finishes.
  bool? _isOnline;
  int _latestCheck = 0;

  @override
  void initState() {
    super.initState();
    _subscription =
        Connectivity().onConnectivityChanged.listen((_) => _check());
    _check();
  }

  Future<void> _check() async {
    final check = ++_latestCheck;

    // No network at all is conclusive; with one, confirm it reaches the
    // internet, since Wi-Fi without internet still counts as "connected".
    final networks = await Connectivity().checkConnectivity();
    final online = !networks.contains(ConnectivityResult.none) &&
        await OfflineSyncService.hasInternetConnection();

    // A slow earlier check must not overwrite a newer result.
    if (!mounted || check != _latestCheck) return;
    setState(() => _isOnline = online);
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final online = _isOnline;
    if (online == null) return const SizedBox.shrink();

    final color = online ? Colors.blue : Colors.red;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      color: color.withValues(alpha: 0.1),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(online ? Icons.cloud_done : Icons.cloud_off, color: color),
          const SizedBox(width: 8),
          Text(online ? 'Online' : 'Offline'),
        ],
      ),
    );
  }
}
