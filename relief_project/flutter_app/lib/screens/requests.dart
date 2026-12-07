import 'package:flutter/material.dart';

import '../api.dart';
import '../data/bd_locations.dart';
import '../location_picker.dart';
import '../ui.dart';

double _progress(String s) {
  switch (s) {
    case 'Pending':
      return 0.25;
    case 'Approved':
      return 0.5;
    case 'Allocated':
      return 0.75;
    case 'Delivered':
      return 1.0;
    default:
      return 0.0;
  }
}

Widget _requestBody(Map<String, dynamic> r, {bool showVictim = false}) {
  final status = '${r['status']}';
  final active = status != 'Rejected' && status != 'Cancelled';
  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(children: [
        Expanded(
          child: Text('#${r['id']}  ${r['quantity']} ${r['unit']} of ${r['resource_name']}',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        ),
        StatusChip(status),
      ]),
      const SizedBox(height: 6),
      Row(children: [
        const Icon(Icons.place_outlined, size: 16),
        const SizedBox(width: 4),
        Expanded(child: Text('${r['location']}')),
      ]),
      if (showVictim)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('Victim: ${r['victim_name']}  (${r['victim_phone'] ?? ''})'),
        ),
      if ((r['note'] ?? '').toString().isNotEmpty)
        Padding(padding: const EdgeInsets.only(top: 4), child: Text('Note: ${r['note']}')),
      if (r['allocated_quantity'] != null)
        Padding(padding: const EdgeInsets.only(top: 4), child: Text('Allocated: ${r['allocated_quantity']} ${r['unit']}')),
      if (r['delivered_quantity'] != null)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('Delivered: ${r['delivered_quantity']} ${r['unit']} on ${r['delivered_date']}'),
        ),
      if (active)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: LinearProgressIndicator(value: _progress(status), minHeight: 6),
        ),
      if (active)
        const Padding(
          padding: EdgeInsets.only(top: 2),
          child: Text('Pending > Approved > Allocated > Delivered', style: TextStyle(fontSize: 11, color: Colors.black54)),
        ),
    ],
  );
}

// ------------------------------------------------------------- victim view
class VictimRequestsScreen extends StatelessWidget {
  const VictimRequestsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: AsyncList(
        loader: () => Api.I.list('/api/requests', 'requests'),
        emptyText: 'You have not requested any relief yet',
        local: () => [
          for (final p in Api.I.pendingOf(['create_request', 'cancel_request'])) PendingTile(p),
        ],
        itemBuilder: (context, r) => Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _requestBody(r),
                if (r['status'] == 'Pending')
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () async {
                        if (!await confirm(context, 'Cancel this request?')) return;
                        if (!context.mounted) return;
                        await runAction(context, () => Api.I.cancelRequest(r['id'] as int));
                      },
                      icon: const Icon(Icons.cancel_outlined),
                      label: const Text('Cancel request'),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RequestFormScreen())),
        icon: const Icon(Icons.add),
        label: const Text('Request relief'),
      ),
    );
  }
}

class RequestFormScreen extends StatefulWidget {
  const RequestFormScreen({super.key});

  @override
  State<RequestFormScreen> createState() => _RequestFormScreenState();
}

class _RequestFormScreenState extends State<RequestFormScreen> {
  final detail = TextEditingController();
  String? district;
  String? area;
  final qty = TextEditingController();
  final note = TextEditingController();
  List<Map<String, dynamic>> resources = [];
  int? resourceId;
  String? loadError;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _loadResources();
  }

  Future<void> _loadResources() async {
    try {
      final r = await Api.I.list('/api/resources', 'resources');
      if (!mounted) return;
      setState(() {
        resources = r;
        loadError = null;
      });
    } catch (e) {
      if (mounted) setState(() => loadError = errText(e));
    }
  }

  Future<void> _submit() async {
    final q = int.tryParse(qty.text.trim());
    if (district == null || area == null || resourceId == null || q == null || q < 1) {
      snack(context, 'Select district and area, choose a resource and a valid quantity', error: true);
      return;
    }
    final name = resources.firstWhere((r) => r['id'] == resourceId)['name'];
    setState(() => busy = true);
    try {
      final msg = await Api.I.submitRequest(
        {
          'location': composeLocation(detail: detail.text, area: area, district: district),
          'district': district,
          'area': area,
          'resource_id': resourceId,
          'quantity': q,
          'note': note.text.trim(),
        },
        '$name',
      );
      if (!mounted) return;
      snack(context, msg);
      Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        snack(context, errText(e), error: true);
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Request relief')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            if (loadError != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text('Could not load resources: $loadError', style: TextStyle(color: Colors.red.shade700)),
              ),
            LocationPicker(
              district: district,
              area: area,
              detail: detail,
              onChanged: (d, a) => setState(() {
                district = d;
                area = a;
              }),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              value: resourceId,
              decoration: const InputDecoration(labelText: 'Required resource', border: OutlineInputBorder()),
              items: [
                for (final r in resources)
                  DropdownMenuItem<int>(value: r['id'] as int, child: Text('${r['name']} (${r['unit']})')),
              ],
              onChanged: (v) => setState(() => resourceId = v),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: qty,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Quantity', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: note,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Note (optional)', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: busy ? null : _submit,
                icon: const Icon(Icons.send),
                label: const Padding(padding: EdgeInsets.all(12), child: Text('Submit request')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// -------------------------------------------------- manager / admin view
class StaffRequestsScreen extends StatefulWidget {
  const StaffRequestsScreen({super.key});

  @override
  State<StaffRequestsScreen> createState() => _StaffRequestsScreenState();
}

class _StaffRequestsScreenState extends State<StaffRequestsScreen> {
  String status = 'All';

  Future<void> _review(Map<String, dynamic> r, String decision) async {
    await runAction(context, () => Api.I.post('/api/requests/${r['id']}/review', {'decision': decision}));
  }

  Future<void> _allocate(Map<String, dynamic> r) async {
    final v = await askFields(context, 'Allocate resources', {'Quantity': '${r['quantity']}'},
        okText: 'Allocate', numeric: {'Quantity'});
    if (v == null || !mounted) return;
    await runAction(context, () => Api.I.post('/api/requests/${r['id']}/allocate', {'quantity': int.tryParse(v['Quantity'] ?? '') ?? 0}));
  }

  Future<void> _deliver(Map<String, dynamic> r) async {
    final d = DateTime.now();
    final today = '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    final v = await askFields(
      context,
      'Record delivery',
      {'Delivered quantity': '${r['allocated_quantity']}', 'Delivery date (YYYY-MM-DD)': today},
      okText: 'Save delivery',
      numeric: {'Delivered quantity'},
    );
    if (v == null || !mounted) return;
    await runAction(
      context,
      () => Api.I.post('/api/requests/${r['id']}/deliver', {
        'delivered_quantity': int.tryParse(v['Delivered quantity'] ?? '') ?? 0,
        'delivered_date': v['Delivery date (YYYY-MM-DD)'],
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isManager = Api.I.role == 'Manager';
    return AsyncList(
      refreshKey: status,
      loader: () => Api.I.list('/api/requests?status=$status', 'requests'),
      emptyText: 'No requests found',
      header: [
        Wrap(
          spacing: 8,
          children: [
            for (final s in ['All', 'Pending', 'Approved', 'Allocated', 'Delivered', 'Rejected', 'Cancelled'])
              ChoiceChip(label: Text(s), selected: status == s, onSelected: (_) => setState(() => status = s)),
          ],
        ),
        const SizedBox(height: 8),
      ],
      itemBuilder: (context, r) {
        final st = '${r['status']}';
        final buttons = <Widget>[];
        if (st == 'Pending') {
          buttons.add(FilledButton.icon(
              onPressed: () => _review(r, 'approve'), icon: const Icon(Icons.check), label: const Text('Approve')));
          buttons.add(FilledButton.tonalIcon(
              onPressed: () => _review(r, 'reject'), icon: const Icon(Icons.close), label: const Text('Reject')));
        }
        if (st == 'Approved' && isManager) {
          buttons.add(FilledButton.icon(
              onPressed: () => _allocate(r), icon: const Icon(Icons.inventory), label: const Text('Allocate stock')));
        }
        if (st == 'Allocated' && isManager) {
          buttons.add(FilledButton.icon(
              onPressed: () => _deliver(r), icon: const Icon(Icons.local_shipping), label: const Text('Record delivery')));
        }
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _requestBody(r, showVictim: true),
                if (buttons.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 4, children: buttons),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
