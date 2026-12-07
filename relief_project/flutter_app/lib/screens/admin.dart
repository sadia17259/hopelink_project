import 'package:flutter/material.dart';

import '../api.dart';
import '../ui.dart';
import 'events.dart';

// ------------------------------------------------------------- dashboard
class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  Widget _tile(String label, Object? v, IconData icon, Color color) {
    return SizedBox(
      width: 160,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, color: color),
            const SizedBox(height: 8),
            Text('$v', style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
            Text(label, style: const TextStyle(color: Colors.black54)),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AsyncMap(
      path: '/api/dashboard',
      builder: (context, d) {
        final byRole = (d['users_by_role'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            sectionTitle('Needs your attention'),
            Wrap(children: [
              _tile('Pending events', d['pending_events'], Icons.event_busy, Colors.orange.shade800),
              _tile('Pending requests', d['pending_requests'], Icons.assignment_late_outlined, Colors.orange.shade800),
              _tile('Release requests', d['pending_release_requests'] ?? 0, Icons.exit_to_app_outlined, Colors.orange.shade800),
            ]),
            sectionTitle('Overview'),
            Wrap(children: [
              _tile('Total users', d['total_users'], Icons.people, Colors.blue.shade700),
              _tile('Blocked users', d['blocked_users'], Icons.block, Colors.red.shade700),
              _tile('Approved events', d['approved_events'], Icons.event_available, Colors.green.shade700),
              _tile('Delivered requests', d['delivered_requests'], Icons.local_shipping, Colors.green.shade700),
            ]),
            sectionTitle('Users by role'),
            Card(
              child: Column(children: [
                for (final r in byRole) ListTile(dense: true, title: Text('${r['role']}'), trailing: Text('${r['n']}')),
              ]),
            ),
          ],
        );
      },
    );
  }
}

// ------------------------------------------------------ event approvals
class EventApprovalsScreen extends StatefulWidget {
  const EventApprovalsScreen({super.key});

  @override
  State<EventApprovalsScreen> createState() => _EventApprovalsScreenState();
}

class _EventApprovalsScreenState extends State<EventApprovalsScreen> {
  String status = 'Pending';

  Future<void> _reject(Map<String, dynamic> e) async {
    final r = await askFields(context, 'Reject event', {'Reason': ''}, okText: 'Reject');
    if (r == null || !mounted) return;
    await runAction(context, () => Api.I.post('/api/events/${e['id']}/review', {'decision': 'reject', 'reason': r['Reason']}));
  }

  @override
  Widget build(BuildContext context) {
    return AsyncList(
      refreshKey: status,
      loader: () => Api.I.list('/api/events?status=$status', 'events'),
      emptyText: 'No $status events',
      header: [
        Wrap(
          spacing: 8,
          children: [
            for (final s in ['Pending', 'Approved', 'Rejected', 'All'])
              ChoiceChip(label: Text(s), selected: status == s, onSelected: (_) => setState(() => status = s)),
          ],
        ),
        const SizedBox(height: 8),
      ],
      itemBuilder: (context, e) => EventCard(
        e,
        actions: e['status'] == 'Pending'
            ? Row(children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => runAction(context, () => Api.I.post('/api/events/${e['id']}/review', {'decision': 'approve'})),
                    icon: const Icon(Icons.check),
                    label: const Text('Approve'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: () => _reject(e),
                    icon: const Icon(Icons.close),
                    label: const Text('Reject'),
                  ),
                ),
              ])
            : null,
      ),
    );
  }
}

// ----------------------------------------------------------------- users
class UsersScreen extends StatefulWidget {
  const UsersScreen({super.key});

  @override
  State<UsersScreen> createState() => _UsersScreenState();
}

class _UsersScreenState extends State<UsersScreen> {
  final search = TextEditingController();
  String q = '';

  Future<void> _menu(Map<String, dynamic> u, String v) async {
    final id = u['id'];
    if (v.startsWith('role_')) {
      await runAction(context, () => Api.I.put('/api/users/$id/role', {'role': v.substring(5)}));
    } else if (v == 'block') {
      await runAction(context, () => Api.I.post('/api/users/$id/block', {'blocked': u['blocked'] != true}));
    } else if (v == 'remove') {
      if (!await confirm(context, 'Remove ${u['name']}? This account will no longer be active.')) return;
      if (!mounted) return;
      await runAction(context, () => Api.I.delete('/api/users/$id'));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AsyncList(
      refreshKey: q,
      loader: () => Api.I.list(Uri(path: '/api/users', queryParameters: {'q': q}).toString(), 'users'),
      emptyText: 'No users found',
      header: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: TextField(
            controller: search,
            textInputAction: TextInputAction.search,
            onSubmitted: (v) => setState(() => q = v.trim()),
            decoration: const InputDecoration(
                hintText: 'Search name or email', prefixIcon: Icon(Icons.search), border: OutlineInputBorder()),
          ),
        ),
      ],
      itemBuilder: (context, u) {
        final me = u['id'] == Api.I.userId;
        return Card(
          child: ListTile(
            leading: CircleAvatar(child: Text('${u['name']}'.isEmpty ? '?' : '${u['name']}'.substring(0, 1).toUpperCase())),
            title: Row(children: [
              Flexible(child: Text('${u['name']}${me ? ' (you)' : ''}', overflow: TextOverflow.ellipsis)),
              if (u['blocked'] == true) ...[const SizedBox(width: 6), const StatusChip('Blocked')],
            ]),
            subtitle: Text('${u['email']}\n${u['phone']}  |  ${u['role']}'),
            isThreeLine: true,
            trailing: me
                ? null
                : PopupMenuButton<String>(
                    onSelected: (v) => _menu(u, v),
                    itemBuilder: (_) => [
                      for (final r in ['Admin', 'Manager', 'Volunteer', 'Victim'])
                        PopupMenuItem(value: 'role_$r', child: Text('Make $r')),
                      const PopupMenuDivider(),
                      PopupMenuItem(value: 'block', child: Text(u['blocked'] == true ? 'Unblock user' : 'Block user')),
                      const PopupMenuItem(value: 'remove', child: Text('Remove user')),
                    ],
                  ),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------- activity log
class ActivityLogScreen extends StatelessWidget {
  const ActivityLogScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AsyncList(
      loader: () => Api.I.list('/api/activity', 'activity'),
      emptyText: 'No activity recorded yet',
      itemBuilder: (context, a) => Card(
        child: ListTile(
          dense: true,
          leading: const Icon(Icons.history),
          title: Text('${a['action']}'),
          subtitle: Text('${a['details'] ?? ''}\nby ${a['actor_name']}'),
          isThreeLine: true,
          trailing: Text('${a['created_at']}'.replaceFirst(' ', '\n'), style: const TextStyle(fontSize: 11)),
        ),
      ),
    );
  }
}

// --------------------------------------------------------------- reports
class ReportsScreen extends StatelessWidget {
  const ReportsScreen({super.key});

  List<Map<String, dynamic>> _l(Object? v) =>
      (v as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();

  Widget _rows(List<Map<String, dynamic>> rows, String Function(Map<String, dynamic>) left, String Function(Map<String, dynamic>) right) {
    return Card(
      child: Column(children: [
        if (rows.isEmpty) const ListTile(dense: true, title: Text('No data')),
        for (final r in rows) ListTile(dense: true, title: Text(left(r)), trailing: Text(right(r), style: const TextStyle(fontWeight: FontWeight.bold))),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AsyncMap(
      path: '/api/reports',
      builder: (context, d) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Generated at ${d['generated_at']} (UTC)', style: const TextStyle(color: Colors.black54)),
            sectionTitle('Events by status'),
            _rows(_l(d['events_by_status']), (r) => '${r['status']}', (r) => '${r['n']}'),
            sectionTitle('Relief requests by status'),
            _rows(_l(d['requests_by_status']), (r) => '${r['status']}', (r) => '${r['n']}'),
            sectionTitle('Resources (available quantity)'),
            _rows(_l(d['resources']), (r) => '${r['name']}  (stock ${r['stock']}, reserved ${r['reserved']})', (r) => '${r['available']} ${r['unit']}'),
            sectionTitle('Distributions'),
            _rows(_l(d['distributions']), (r) => 'Request #${r['request_id']}: ${r['resource_name']} on ${r['delivered_date']}', (r) => '${r['delivered_quantity']} ${r['unit']}'),
            sectionTitle('Volunteer participation per event'),
            _rows(_l(d['participation']), (r) => '${r['title']}', (r) => '${r['volunteers']}'),
          ],
        );
      },
    );
  }
}
