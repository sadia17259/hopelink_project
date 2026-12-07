import 'package:flutter/material.dart';

import 'api.dart';

void snack(BuildContext c, String m, {bool error = false}) {
  ScaffoldMessenger.of(c).hideCurrentSnackBar();
  ScaffoldMessenger.of(c).showSnackBar(SnackBar(
    content: Text(m),
    backgroundColor: error ? Colors.red.shade700 : null,
  ));
}

Color statusColor(String s) {
  switch (s) {
    case 'Approved':
    case 'Delivered':
    case 'Synced':
    case 'Joined':
      return Colors.green.shade700;
    case 'Pending':
    case 'Pending Sync':
      return Colors.orange.shade800;
    case 'Rejected':
    case 'Cancelled':
    case 'Failed':
    case 'High':
      return Colors.red.shade700;
    case 'Allocated':
    case 'Medium':
      return Colors.blue.shade700;
    case 'Conflict':
      return Colors.purple.shade700;
    default:
      return Colors.grey.shade700;
  }
}

class StatusChip extends StatelessWidget {
  final String status;
  const StatusChip(this.status, {super.key});

  @override
  Widget build(BuildContext context) {
    final c = statusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: c.withAlpha(32),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c.withAlpha(120)),
      ),
      child: Text(status, style: TextStyle(color: c, fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }
}

class PendingTile extends StatelessWidget {
  final Map<String, dynamic> item;
  const PendingTile(this.item, {super.key});

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Colors.orange.shade50,
      child: ListTile(
        leading: const Icon(Icons.cloud_off, color: Colors.orange),
        title: Text('${item['label']}'),
        subtitle: const Text('Saved on phone - will upload when online'),
        trailing: const StatusChip('Pending Sync'),
      ),
    );
  }
}

/// Dialog with several text fields. Returns the values or null if cancelled.
Future<Map<String, String>?> askFields(
  BuildContext context,
  String title,
  Map<String, String> fields, {
  String okText = 'OK',
  Set<String> numeric = const {},
}) {
  final ctrls = <String, TextEditingController>{
    for (final e in fields.entries) e.key: TextEditingController(text: e.value),
  };
  return showDialog<Map<String, String>>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final e in ctrls.entries)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: TextField(
                  controller: e.value,
                  keyboardType: numeric.contains(e.key) ? TextInputType.number : TextInputType.text,
                  decoration: InputDecoration(labelText: e.key, border: const OutlineInputBorder()),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, {for (final e in ctrls.entries) e.key: e.value.text.trim()}),
          child: Text(okText),
        ),
      ],
    ),
  );
}

Future<bool> confirm(BuildContext context, String message) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      content: Text(message),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('No')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Yes')),
      ],
    ),
  );
  return r == true;
}

/// Runs an API action, shows success/error snackbar. Returns true on success.
Future<bool> runAction(BuildContext context, Future<dynamic> Function() action, {String? success}) async {
  try {
    final r = await action();
    if (!context.mounted) return true;
    String? msg = success;
    if (msg == null && r is Map && r['message'] != null) msg = '${r['message']}';
    if (msg == null && r is String) msg = r;
    if (msg != null) snack(context, msg);
    return true;
  } catch (e) {
    if (context.mounted) snack(context, errText(e), error: true);
    return false;
  }
}

/// A scrollable, pull-to-refresh list that loads from the API and reloads when data changes.
class AsyncList extends StatefulWidget {
  final Future<List<Map<String, dynamic>>> Function() loader;
  final Widget Function(BuildContext, Map<String, dynamic>) itemBuilder;
  final Object? refreshKey;
  final List<Widget> header;
  final List<Widget> Function()? local;
  final String emptyText;

  const AsyncList({
    super.key,
    required this.loader,
    required this.itemBuilder,
    this.refreshKey,
    this.header = const [],
    this.local,
    this.emptyText = 'Nothing here yet',
  });

  @override
  State<AsyncList> createState() => _AsyncListState();
}

class _AsyncListState extends State<AsyncList> {
  List<Map<String, dynamic>>? items;
  String? error;

  @override
  void initState() {
    super.initState();
    Api.I.dataTick.addListener(_load);
    Api.I.pendingCount.addListener(_rebuild);
    _load();
  }

  @override
  void dispose() {
    Api.I.dataTick.removeListener(_load);
    Api.I.pendingCount.removeListener(_rebuild);
    super.dispose();
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant AsyncList old) {
    super.didUpdateWidget(old);
    if (old.refreshKey != widget.refreshKey) _load();
  }

  Future<void> _load() async {
    try {
      final r = await widget.loader();
      if (!mounted) return;
      setState(() {
        items = r;
        error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => error = errText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final local = widget.local == null ? <Widget>[] : widget.local!();
    final children = <Widget>[...widget.header, ...local];
    if (items == null && error == null) {
      children.add(const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())));
    } else if (items == null && error != null) {
      children.add(Padding(
        padding: const EdgeInsets.all(24),
        child: Column(children: [
          Icon(Icons.error_outline, color: Colors.red.shade700, size: 40),
          const SizedBox(height: 8),
          Text(error!, textAlign: TextAlign.center),
          const SizedBox(height: 8),
          OutlinedButton(onPressed: _load, child: const Text('Retry')),
        ]),
      ));
    } else if (items!.isEmpty && local.isEmpty) {
      children.add(Padding(padding: const EdgeInsets.all(40), child: Center(child: Text(widget.emptyText))));
    } else {
      for (final it in items!) {
        children.add(widget.itemBuilder(context, it));
      }
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 90),
        children: children,
      ),
    );
  }
}

/// Loads one JSON object and builds a body from it (dashboard, reports...).
class AsyncMap extends StatefulWidget {
  final String path;
  final Widget Function(BuildContext, Map<String, dynamic>) builder;
  const AsyncMap({super.key, required this.path, required this.builder});

  @override
  State<AsyncMap> createState() => _AsyncMapState();
}

class _AsyncMapState extends State<AsyncMap> {
  Map<String, dynamic>? data;
  String? error;

  @override
  void initState() {
    super.initState();
    Api.I.dataTick.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    Api.I.dataTick.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await Api.I.get(widget.path);
      if (!mounted) return;
      setState(() {
        data = r;
        error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => error = errText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget child;
    if (data != null) {
      child = widget.builder(context, data!);
    } else if (error != null) {
      child = Padding(
        padding: const EdgeInsets.all(24),
        child: Column(children: [
          Text(error!, textAlign: TextAlign.center),
          OutlinedButton(onPressed: _load, child: const Text('Retry')),
        ]),
      );
    } else {
      child = const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 40),
        children: [child],
      ),
    );
  }
}

Widget sectionTitle(String t) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
      child: Text(t, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
    );

Widget kv(String k, Object? v) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 110, child: Text(k, style: const TextStyle(color: Colors.black54))),
        Expanded(child: Text('${v ?? '-'}')),
      ]),
    );
