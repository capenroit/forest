import 'dart:async';

import 'package:flutter/material.dart';

import '../home_screen.dart';
import '../service/offline_sync_service.dart';
import '../service/seed_options_service.dart';
import 'mangrove_survival_monitoring_page.dart';
import 'seedling_inventory_page.dart';
import 'seedling_request_page.dart';
import 'tree_survival_monitoring_page.dart';

/// Everything that gets downloaded for offline use, keyed by display label.
Map<String, Future<void> Function()> _offlineSteps() => {
      ...OfflineSyncService.warmSteps,
      'Tree survival monitoring': warmTreeSurvivalCache,
      'Mangrove survival monitoring': warmMangroveSurvivalCache,
      'Seedling inventory': warmSeedlingInventoryCache,
      'Seedling requests': warmSeedlingRequestCache,
      'Seedling options': () =>
          SeedOptionsService.seedlings(throwOnError: true),
      'Mangrove options': () =>
          SeedOptionsService.mangroves(throwOnError: true),
      'Nursery attendants': () =>
          SeedOptionsService.attendantRows(throwOnError: true),
    };

/// Where to go once the user is signed in. Offline-capable devices see the
/// download progress first; elsewhere the caches fill in the background.
Widget screenAfterSignIn() {
  if (OfflineSyncService.isOfflineCapable) return const DataLoadingScreen();

  for (final step in _offlineSteps().values) {
    step().ignore();
  }
  return const HomeScreen();
}

enum _StepStatus { waiting, loading, done, failed }

class DataLoadingScreen extends StatefulWidget {
  const DataLoadingScreen({super.key, this.isManualSync = false});

  /// True when opened from the dashboard's sync button: records saved offline
  /// are uploaded first, and the screen closes back to the dashboard.
  final bool isManualSync;

  @override
  State<DataLoadingScreen> createState() => _DataLoadingScreenState();
}

class _DataLoadingScreenState extends State<DataLoadingScreen> {
  static const _green = Color(0xFF1B8B5E);

  /// A few at a time, so a weak field signal isn't split many ways.
  static const _parallelDownloads = 3;
  static const _stepTimeout = Duration(seconds: 45);

  static const _uploadStep = 'Upload saved records';

  late final Map<String, Future<void> Function()> _steps = {
    if (widget.isManualSync) _uploadStep: _uploadPending,
    ..._offlineSteps(),
  };
  late final Map<String, _StepStatus> _status = {
    for (final label in _steps.keys) label: _StepStatus.waiting,
  };
  bool _running = true;
  bool _leaving = false;

  int _count(_StepStatus status) =>
      _status.values.where((s) => s == status).length;

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    // Nothing to download without a connection — use what's already saved.
    if (!await OfflineSyncService.hasInternetConnection()) {
      _leave();
      return;
    }
    await _download(_steps.keys.toList());
  }

  Future<void> _uploadPending() async {
    await OfflineSyncService.syncAll();
    // syncAll keeps whatever it couldn't upload in the queue.
    if (await OfflineSyncService.getPendingCount() > 0) {
      throw Exception('Some saved records could not be uploaded');
    }
  }

  Future<void> _download(List<String> labels) async {
    if (!mounted) return;
    setState(() {
      _running = true;
      for (final label in labels) {
        _status[label] = _StepStatus.waiting;
      }
    });

    final queue = List<String>.of(labels);

    // Upload before downloading, so the fresh copy includes those records.
    // No timeout: photo uploads can be slow on a field connection.
    if (queue.remove(_uploadStep)) await _runStep(_uploadStep);

    Future<void> worker() async {
      while (queue.isNotEmpty && mounted) {
        await _runStep(queue.removeAt(0), timeout: _stepTimeout);
      }
    }

    await Future.wait(List.generate(_parallelDownloads, (_) => worker()));

    if (!mounted) return;
    setState(() => _running = false);

    if (_count(_StepStatus.failed) == 0) {
      // Long enough to read "All data loaded".
      await Future<void>.delayed(const Duration(milliseconds: 1200));
      _leave();
    }
  }

  Future<void> _runStep(String label, {Duration? timeout}) async {
    if (!mounted) return;
    setState(() => _status[label] = _StepStatus.loading);

    var result = _StepStatus.done;
    try {
      final step = _steps[label]!();
      await (timeout == null ? step : step.timeout(timeout));
    } catch (e) {
      debugPrint('Offline sync "$label" failed: $e');
      result = _StepStatus.failed;
    }

    if (!mounted) return;
    setState(() => _status[label] = result);
  }

  void _leave() {
    if (!mounted || _leaving) return;
    _leaving = true;
    if (widget.isManualSync) {
      Navigator.of(context).pop();
      return;
    }
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const HomeScreen()),
    );
  }

  Widget _buildStatusIcon(_StepStatus status) {
    switch (status) {
      case _StepStatus.waiting:
        return const Icon(Icons.schedule, color: Colors.grey, size: 20);
      case _StepStatus.loading:
        return const SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2, color: _green),
        );
      case _StepStatus.done:
        return const Icon(Icons.check_circle, color: _green, size: 20);
      case _StepStatus.failed:
        return const Icon(Icons.error, color: Colors.redAccent, size: 20);
    }
  }

  @override
  Widget build(BuildContext context) {
    final done = _count(_StepStatus.done);
    final failed = _count(_StepStatus.failed);
    final total = _steps.length;

    final title = _running
        ? 'Loading data for offline use'
        : failed == 0
            ? 'All data loaded'
            : "$failed of $total didn't load";

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 16),
                  LinearProgressIndicator(
                    value: (done + failed) / total,
                    minHeight: 8,
                    color: _green,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  const SizedBox(height: 8),
                  Text('$done of $total loaded', textAlign: TextAlign.center),
                  const SizedBox(height: 16),
                  Expanded(
                    child: ListView(
                      children: [
                        for (final entry in _status.entries)
                          ListTile(
                            dense: true,
                            leading: _buildStatusIcon(entry.value),
                            title: Text(entry.key),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (_running)
                    TextButton(
                      onPressed: _leave,
                      child: Text(
                          widget.isManualSync ? 'Close' : 'Skip for now'),
                    )
                  else if (failed > 0) ...[
                    ElevatedButton(
                      onPressed: () => _download([
                        for (final entry in _status.entries)
                          if (entry.value == _StepStatus.failed) entry.key,
                      ]),
                      child: const Text('Retry failed'),
                    ),
                    TextButton(
                      onPressed: _leave,
                      child: Text(
                          widget.isManualSync ? 'Close' : 'Continue anyway'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
