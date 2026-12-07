import 'package:flutter/material.dart';

import '../api.dart';
import '../ui.dart';
import 'admin.dart';
import 'events.dart';
import 'inventory.dart';
import 'misc.dart';
import 'release.dart';
import 'requests.dart';

class _Menu {
  final String title;
  final IconData icon;
  final Widget Function() build;
  final List<String> roles; // empty = every role
  const _Menu(this.title, this.icon, this.build, [this.roles = const []]);
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int index = 0;

  static final List<_Menu> _all = [
    _Menu('Dashboard', Icons.dashboard_outlined, () => const DashboardScreen(), ['Admin']),
    _Menu('Relief Events', Icons.campaign_outlined, () => const EventFeedScreen()),
    _Menu('My Events', Icons.event_available_outlined, () => const MyEventsScreen()),
    _Menu('Release Requests', Icons.exit_to_app_outlined, () => const ReleaseRequestsScreen(), ['Volunteer', 'Victim', 'Admin']),
    _Menu('Event Approvals', Icons.fact_check_outlined, () => const EventApprovalsScreen(), ['Admin']),
    _Menu('My Relief Requests', Icons.inventory_2_outlined, () => const VictimRequestsScreen(), ['Victim', 'Volunteer']),
    _Menu('Relief Requests', Icons.assignment_outlined, () => const StaffRequestsScreen(), ['Manager', 'Admin']),
    _Menu('Resources & Stock', Icons.warehouse_outlined, () => const ResourcesScreen(), ['Manager']),
    _Menu('Stock Report', Icons.bar_chart_outlined, () => const StockReportScreen(), ['Manager', 'Admin']),
    _Menu('Users', Icons.people_outline, () => const UsersScreen(), ['Admin']),
    _Menu('Activity Log', Icons.history, () => const ActivityLogScreen(), ['Admin']),
    _Menu('Reports', Icons.assessment_outlined, () => const ReportsScreen(), ['Admin']),
    _Menu('Notifications', Icons.notifications_outlined, () => const NotificationsScreen()),
    _Menu('Offline & Sync', Icons.sync, () => const SyncScreen()),
    _Menu('Profile', Icons.person_outline, () => const ProfileScreen()),
  ];

  List<_Menu> get _items =>
      _all.where((m) => m.roles.isEmpty || m.roles.contains(Api.I.role)).toList();

  @override
  void initState() {
    super.initState();
    Api.I.syncEvent.addListener(_onAutoSync);
  }

  @override
  void dispose() {
    Api.I.syncEvent.removeListener(_onAutoSync);
    super.dispose();
  }

  // shown when the phone got internet again and the waiting actions were synced automatically
  void _onAutoSync() {
    if (mounted) snack(context, Api.I.lastSyncMessage);
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    if (index >= items.length) index = 0;
    final current = items[index];
    final u = Api.I.user ?? {};
    return Scaffold(
      appBar: AppBar(
        title: Text(current.title),
        actions: [
          ValueListenableBuilder<int>(
            valueListenable: Api.I.pendingCount,
            builder: (context, n, _) => IconButton(
              tooltip: 'Sync',
              icon: Badge(isLabelVisible: n > 0, label: Text('$n'), child: const Icon(Icons.sync)),
              onPressed: () async {
                final msg = await Api.I.syncNow();
                if (context.mounted) snack(context, msg);
              },
            ),
          ),
        ],
      ),
      drawer: Drawer(
        child: Column(
          children: [
            UserAccountsDrawerHeader(
              accountName: Text('${u['name'] ?? ''}'),
              accountEmail: Text('${u['email'] ?? ''}  |  ${Api.I.role}'),
              currentAccountPicture: CircleAvatar(
                backgroundColor: Colors.white,
                child: Text(
                  Api.I.userName.isEmpty ? '?' : Api.I.userName.substring(0, 1).toUpperCase(),
                  style: const TextStyle(fontSize: 26),
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  for (var i = 0; i < items.length; i++)
                    ListTile(
                      leading: Icon(items[i].icon),
                      title: Text(items[i].title),
                      selected: i == index,
                      onTap: () {
                        setState(() => index = i);
                        Navigator.pop(context);
                      },
                    ),
                ],
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.logout),
              title: const Text('Log out'),
              onTap: () async {
                Navigator.pop(context);
                await Api.I.logout();
              },
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          AnimatedBuilder(
            animation: Listenable.merge([Api.I.offline, Api.I.pendingCount]),
            builder: (context, _) {
              final off = Api.I.offline.value;
              final n = Api.I.pendingCount.value;
              if (!off && n == 0) return const SizedBox.shrink();
              return Container(
                width: double.infinity,
                color: off ? Colors.orange.shade100 : Colors.blue.shade50,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Row(
                  children: [
                    Icon(off ? Icons.cloud_off : Icons.sync, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        off
                            ? 'No internet - showing saved data${n > 0 ? ' ($n will sync automatically)' : ''}'
                            : '$n action(s) syncing automatically',
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                    if (!off)
                      TextButton(
                        onPressed: () async {
                          final msg = await Api.I.syncNow();
                          if (context.mounted) snack(context, msg);
                        },
                        child: const Text('Sync now'),
                      ),
                  ],
                ),
              );
            },
          ),
          Expanded(child: KeyedSubtree(key: ValueKey(current.title), child: current.build())),
        ],
      ),
    );
  }
}
