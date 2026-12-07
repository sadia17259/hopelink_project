import 'package:flutter/material.dart';

import '../api.dart';
import '../ui.dart';
import 'events.dart';

/// Volunteer release requests.
///  - Volunteer: "My requests" (sent by me) + "To review" (for events I created).
///  - Admin / event creator: "To review" - approve or reject.
class ReleaseRequestsScreen extends StatelessWidget {
  const ReleaseRequestsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    if (Api.I.role == 'Volunteer') {
      return const DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: TabBar(tabs: [Tab(text: 'My requests'), Tab(text: 'To review')]),
          body: TabBarView(children: [
            _ReleaseList(scope: 'mine'),
            _ReleaseList(scope: 'review'),
          ]),
        ),
      );
    }
    return const _ReleaseList(scope: 'review');
  }
}

class _ReleaseList extends StatelessWidget {
  final String scope; // 'mine' or 'review'
  const _ReleaseList({required this.scope});

  Future<void> _review(BuildContext context, Map<String, dynamic> r, String decision) async {
    String? note;
    if (decision == 'reject') {
      final v = await askFields(context, 'Reject release request', {'Reason (optional)': ''}, okText: 'Reject');
      if (v == null || !context.mounted) return;
      note = v['Reason (optional)'];
    }
    await runAction(
      context,
      () => Api.I.post('/api/release-requests/${r['id']}/review', {'decision': decision, 'note': note ?? ''}),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mine = scope == 'mine';
    return AsyncList(
      loader: () => Api.I.list('/api/release-requests?scope=$scope', 'release_requests'),
      emptyText: mine ? 'You have not sent any release request' : 'No release requests to review',
      local: () => [
        if (mine) for (final p in Api.I.pendingOf(['release_request'])) PendingTile(p),
      ],
      itemBuilder: (context, r) {
        final status = '${r['status']}';
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InkWell(
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => EventDetailScreen(eventId: r['event_id'] as int)),
                  ),
                  child: Row(children: [
                    Expanded(
                      child: Text('${r['event_title']}',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                    ),
                    StatusChip(status),
                  ]),
                ),
                const SizedBox(height: 6),
                Row(children: [
                  const Icon(Icons.place_outlined, size: 16),
                  const SizedBox(width: 4),
                  Expanded(child: Text('${r['event_location']}')),
                  const Icon(Icons.calendar_today_outlined, size: 14),
                  const SizedBox(width: 4),
                  Text('${r['event_date']}'),
                ]),
                if (!mine)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('Volunteer: ${r['volunteer_name']}  (${r['volunteer_phone'] ?? ''})'),
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('Reason: ${r['reason']}'),
                ),
                if ((r['review_note'] ?? '').toString().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('Reply: ${r['review_note']}'),
                  ),
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('${r['created_at']}'.split(' ').first,
                      style: const TextStyle(fontSize: 11, color: Colors.black54)),
                ),
                if (r['can_review'] == true) ...[
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => _review(context, r, 'approve'),
                        icon: const Icon(Icons.check),
                        label: const Text('Approve'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: () => _review(context, r, 'reject'),
                        icon: const Icon(Icons.close),
                        label: const Text('Reject'),
                      ),
                    ),
                  ]),
                ],
                if (mine && status == 'Pending')
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () async {
                        if (!await confirm(context, 'Cancel this release request?')) return;
                        if (!context.mounted) return;
                        await runAction(context, () => Api.I.post('/api/release-requests/${r['id']}/cancel'));
                      },
                      icon: const Icon(Icons.cancel_outlined),
                      label: const Text('Cancel request'),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
