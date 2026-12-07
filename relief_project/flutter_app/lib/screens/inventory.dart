import 'package:flutter/material.dart';

import '../api.dart';
import '../ui.dart';

/// Warehouse manager: add / update resource types and record incoming stock.
class ResourcesScreen extends StatelessWidget {
  const ResourcesScreen({super.key});

  Future<void> _add(BuildContext context) async {
    final v = await askFields(context, 'Add resource type', {'Name': '', 'Unit (kg, pcs, bottle...)': 'pcs'}, okText: 'Add');
    if (v == null || !context.mounted) return;
    await runAction(context, () => Api.I.post('/api/resources', {'name': v['Name'], 'unit': v['Unit (kg, pcs, bottle...)']}),
        success: 'Resource added');
  }

  Future<void> _edit(BuildContext context, Map<String, dynamic> r) async {
    final v = await askFields(context, 'Edit resource', {'Name': '${r['name']}', 'Unit': '${r['unit']}'}, okText: 'Save');
    if (v == null || !context.mounted) return;
    await runAction(context, () => Api.I.put('/api/resources/${r['id']}', {'name': v['Name'], 'unit': v['Unit']}),
        success: 'Resource updated');
  }

  Future<void> _stockIn(BuildContext context, Map<String, dynamic> r) async {
    final v = await askFields(context, 'Incoming stock: ${r['name']}', {'Quantity': '', 'Note (donor, source)': ''},
        okText: 'Record', numeric: {'Quantity'});
    if (v == null || !context.mounted) return;
    await runAction(
      context,
      () => Api.I.post('/api/inventory/in', {
        'resource_id': r['id'],
        'quantity': int.tryParse(v['Quantity'] ?? '') ?? 0,
        'note': v['Note (donor, source)'],
      }),
      success: 'Incoming stock recorded',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: AsyncList(
        loader: () => Api.I.list('/api/resources', 'resources'),
        emptyText: 'No resources yet. Tap + to add one.',
        itemBuilder: (context, r) => Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Expanded(
                      child: Text('${r['name']}  (${r['unit']})',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
                  IconButton(onPressed: () => _edit(context, r), icon: const Icon(Icons.edit_outlined)),
                ]),
                Row(children: [
                  _stat('In stock', r['stock']),
                  _stat('Reserved', r['reserved']),
                  _stat('Available', r['available']),
                ]),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.tonalIcon(
                    onPressed: () => _stockIn(context, r),
                    icon: const Icon(Icons.add_box_outlined),
                    label: const Text('Record incoming stock'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _add(context),
        icon: const Icon(Icons.add),
        label: const Text('Add resource'),
      ),
    );
  }

  Widget _stat(String label, Object? v) => Expanded(
        child: Column(children: [
          Text('$v', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          Text(label, style: const TextStyle(fontSize: 12, color: Colors.black54)),
        ]),
      );
}

/// Manager + Admin: current stock for every resource.
class StockReportScreen extends StatelessWidget {
  const StockReportScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AsyncMap(
      path: '/api/inventory/report',
      builder: (context, d) {
        final rows = (d['report'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
        final recent = (d['recent_incoming'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            sectionTitle('Stock report'),
            Card(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columns: const [
                    DataColumn(label: Text('Resource')),
                    DataColumn(label: Text('Available'), numeric: true),
                    DataColumn(label: Text('Reserved'), numeric: true),
                    DataColumn(label: Text('In stock'), numeric: true),
                    DataColumn(label: Text('Received'), numeric: true),
                    DataColumn(label: Text('Delivered'), numeric: true),
                  ],
                  rows: [
                    for (final r in rows)
                      DataRow(cells: [
                        DataCell(Text('${r['name']} (${r['unit']})')),
                        DataCell(Text('${r['available']}', style: const TextStyle(fontWeight: FontWeight.bold))),
                        DataCell(Text('${r['reserved']}')),
                        DataCell(Text('${r['stock']}')),
                        DataCell(Text('${r['total_received']}')),
                        DataCell(Text('${r['total_delivered']}')),
                      ]),
                  ],
                ),
              ),
            ),
            sectionTitle('Recent incoming donations'),
            if (recent.isEmpty) const Padding(padding: EdgeInsets.all(8), child: Text('No incoming stock recorded yet')),
            for (final s in recent)
              Card(
                child: ListTile(
                  leading: const Icon(Icons.south_west),
                  title: Text('+${s['quantity']}  ${s['resource_name']}'),
                  subtitle: Text('${s['note'] ?? ''}  by ${s['recorded_by_name']}'),
                  trailing: Text('${s['created_at']}'.split(' ').first),
                ),
              ),
          ],
        );
      },
    );
  }
}
