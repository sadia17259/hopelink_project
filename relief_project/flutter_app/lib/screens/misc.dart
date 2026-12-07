import 'package:flutter/material.dart';

import '../api.dart';
import '../ui.dart';

// ---------------------------------------------------------- notifications
class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AsyncList(
      loader: () => Api.I.list('/api/notifications', 'notifications'),
      emptyText: 'No notifications yet',
      header: [
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: () => runAction(context, () => Api.I.post('/api/notifications/read-all')),
            icon: const Icon(Icons.done_all),
            label: const Text('Mark all as read'),
          ),
        ),
      ],
      itemBuilder: (context, n) {
        final unread = n['is_read'] != true;
        return Card(
          color: unread ? Colors.teal.shade50 : null,
          child: ListTile(
            leading: Icon(unread ? Icons.notifications_active : Icons.notifications_none,
                color: unread ? Colors.teal.shade700 : Colors.grey),
            title: Text('${n['message']}', style: TextStyle(fontWeight: unread ? FontWeight.bold : FontWeight.normal)),
            subtitle: Text('${n['created_at']}'),
            trailing: unread ? const Text('NEW', style: TextStyle(color: Colors.teal, fontSize: 11)) : const Text('Read', style: TextStyle(fontSize: 11)),
            onTap: unread ? () => runAction(context, () => Api.I.post('/api/notifications/${n['id']}/read'), success: 'Marked as read') : null,
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------- profile
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late final TextEditingController name, email, phone;
  final oldPw = TextEditingController();
  final newPw = TextEditingController();

  @override
  void initState() {
    super.initState();
    final u = Api.I.user ?? {};
    name = TextEditingController(text: '${u['name'] ?? ''}');
    email = TextEditingController(text: '${u['email'] ?? ''}');
    phone = TextEditingController(text: '${u['phone'] ?? ''}');
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      final d = await Api.I.get('/api/profile');
      final u = Map<String, dynamic>.from(d['user'] as Map);
      await Api.I.updateUser(u);
      if (!mounted) return;
      setState(() {
        name.text = '${u['name']}';
        email.text = '${u['email']}';
        phone.text = '${u['phone']}';
      });
    } catch (_) {}
  }

  Future<void> _save() async {
    final ok = await runAction(
      context,
      () async {
        final d = await Api.I.put('/api/profile', {'name': name.text, 'email': email.text, 'phone': phone.text});
        await Api.I.updateUser(Map<String, dynamic>.from(d['user'] as Map));
        return 'Profile updated';
      },
    );
    if (ok && mounted) setState(() {});
  }

  Future<void> _changePw() async {
    final ok = await runAction(
      context,
      () => Api.I.post('/api/change-password', {'old_password': oldPw.text, 'new_password': newPw.text}),
      success: 'Password changed. Use the new password next time you log in.',
    );
    if (ok) {
      oldPw.clear();
      newPw.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(children: [
          const Text('Role: ', style: TextStyle(fontSize: 16)),
          StatusChip(Api.I.role),
        ]),
        const SizedBox(height: 12),
        TextField(controller: name, decoration: const InputDecoration(labelText: 'Name', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        TextField(controller: email, decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        TextField(controller: phone, decoration: const InputDecoration(labelText: 'Phone', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        FilledButton.icon(onPressed: _save, icon: const Icon(Icons.save), label: const Text('Save profile')),
        const Divider(height: 40),
        const Text('Change password', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        TextField(
            controller: oldPw,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Old password', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        TextField(
            controller: newPw,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'New password (min 6)', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        FilledButton.tonalIcon(onPressed: _changePw, icon: const Icon(Icons.lock_reset), label: const Text('Change password')),
      ],
    );
  }
}

// -------------------------------------------------------- offline & sync
class SyncScreen extends StatelessWidget {
  const SyncScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([Api.I.offline, Api.I.pendingCount, Api.I.dataTick]),
      builder: (context, _) {
        final off = Api.I.offline.value;
        final q = Api.I.queue;
        return ListView(
          padding: const EdgeInsets.all(12),
          children: [
            Card(
              color: off ? Colors.orange.shade50 : Colors.green.shade50,
              child: ListTile(
                leading: Icon(off ? Icons.cloud_off : Icons.cloud_done, color: off ? Colors.orange : Colors.green),
                title: Text(off ? 'Offline' : 'Online'),
                subtitle: Text(off
                    ? 'No internet. Saved data is shown. Anything you do is kept on this phone and sent automatically when the internet is back.'
                    : 'Connected to ${Api.I.baseUrl}'),
              ),
            ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () async {
                    final msg = await Api.I.syncNow();
                    if (context.mounted) snack(context, msg);
                  },
                  icon: const Icon(Icons.sync),
                  label: const Text('Sync now'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => Api.I.clearSynced(),
                  icon: const Icon(Icons.cleaning_services_outlined),
                  label: const Text('Clear finished'),
                ),
              ),
            ]),
            sectionTitle('Offline actions (${q.length})'),
            if (q.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'Nothing waiting.\nWhen the phone has no internet, new events, requests, joins and release requests are saved here and synced automatically when the internet comes back.',
                ),
              ),
            for (final a in q)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text('${a['label']}', style: const TextStyle(fontWeight: FontWeight.bold))),
                      StatusChip('${a['status']}'),
                    ]),
                    const SizedBox(height: 4),
                    Text('${a['message']}', style: const TextStyle(fontSize: 13)),
                    if (a['status'] == 'Conflict' && a['server'] is Map)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          'Conflict result: server version kept (status: ${(a['server'] as Map)['status']}). Your offline change was not applied.',
                          style: TextStyle(fontSize: 12, color: Colors.purple.shade700),
                        ),
                      ),
                    Text('${a['created_at']}'.split('.').first.replaceFirst('T', ' '),
                        style: const TextStyle(fontSize: 11, color: Colors.black54)),
                  ]),
                ),
              ),
          ],
        );
      },
    );
  }
}
