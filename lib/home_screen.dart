import 'package:flutter/material.dart';
import 'screens/dashboard_page.dart';
import 'screens/coastal_dashboard_page.dart';
import 'service/auth_session.dart';
import 'widget/side_panel.dart';
import 'widget/sync_button.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  /// Changing the key rebuilds the dashboard so it reloads after a sync.
  Key _dashboardKey = UniqueKey();

  @override
  Widget build(BuildContext context) {
    final isCoastal = AuthSession.currentUser?.divisionTypeId == 2;

    if (isCoastal) {
      // CoastalDashboardPage owns its own Scaffold/AppBar (its title differs
      // from the Forest one below), so it takes the drawer directly instead
      // of being nested inside another Scaffold.
      return const CoastalDashboardPage(drawer: SidePanel());
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text("Dashboard"),
        actions: [
          SyncButton(
            onSynced: () {
              if (mounted) setState(() => _dashboardKey = UniqueKey());
            },
          ),
        ],
      ),
      drawer: const SidePanel(),
      body: DashboardPage(key: _dashboardKey),
    );
  }
}
