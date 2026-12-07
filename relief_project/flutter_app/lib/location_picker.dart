import 'package:flutter/material.dart';

import 'data/bd_locations.dart';

/// Bottom sheet with a search box. Returns the tapped item (or null if closed).
Future<String?> pickFromList(
  BuildContext context,
  String title,
  List<String> items, {
  String? selected,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => _PickSheet(title: title, items: items, selected: selected),
  );
}

class _PickSheet extends StatefulWidget {
  final String title;
  final List<String> items;
  final String? selected;
  const _PickSheet({required this.title, required this.items, this.selected});

  @override
  State<_PickSheet> createState() => _PickSheetState();
}

class _PickSheetState extends State<_PickSheet> {
  String q = '';

  @override
  Widget build(BuildContext context) {
    final nq = normQuery(q);
    final list = widget.items.where((e) => normText(e).contains(nq)).toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.7,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(widget.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                decoration: const InputDecoration(
                  hintText: 'Search...',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                onChanged: (v) => setState(() => q = v),
              ),
            ),
            Expanded(
              child: list.isEmpty
                  ? const Center(child: Text('No match'))
                  : ListView.builder(
                      itemCount: list.length,
                      itemBuilder: (context, i) {
                        final it = list[i];
                        return ListTile(
                          title: Text(it),
                          trailing: it == widget.selected ? const Icon(Icons.check) : null,
                          onTap: () => Navigator.pop(context, it),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A read-only field that opens a picker when tapped.
class PickField extends StatelessWidget {
  final String label;
  final String? value;
  final IconData icon;
  final bool enabled;
  final String hint;
  final VoidCallback onTap;
  final VoidCallback? onClear;

  const PickField({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
    this.onClear,
    this.icon = Icons.place_outlined,
    this.enabled = true,
    this.hint = 'Tap to select',
  });

  @override
  Widget build(BuildContext context) {
    final has = value != null && value!.isNotEmpty;
    return InkWell(
      onTap: enabled ? onTap : null,
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: Icon(icon),
          border: const OutlineInputBorder(),
          enabled: enabled,
          floatingLabelBehavior: FloatingLabelBehavior.always,
          suffixIcon: has && onClear != null
              ? IconButton(icon: const Icon(Icons.clear), onPressed: onClear)
              : const Icon(Icons.arrow_drop_down),
        ),
        child: Text(
          has ? value! : hint,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: has ? null : Theme.of(context).hintColor),
        ),
      ),
    );
  }
}

/// Address input without typing: pick the district first, then the area of that district.
/// Optionally a small free-text box for house / road / village.
class LocationPicker extends StatelessWidget {
  final String? district;
  final String? area;
  final TextEditingController? detail;
  final void Function(String? district, String? area) onChanged;

  const LocationPicker({
    super.key,
    required this.district,
    required this.area,
    required this.onChanged,
    this.detail,
  });

  Future<void> _pickDistrict(BuildContext context) async {
    final d = await pickFromList(context, 'Select district', bdDistricts, selected: district);
    if (d == null) return;
    // changing the district clears the area
    onChanged(d, d == district ? area : null);
  }

  Future<void> _pickArea(BuildContext context) async {
    final a = await pickFromList(context, 'Select area in $district', areasOf(district), selected: area);
    if (a == null) return;
    onChanged(district, a);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        PickField(
          label: 'District',
          value: district,
          icon: Icons.map_outlined,
          onTap: () => _pickDistrict(context),
        ),
        const SizedBox(height: 12),
        PickField(
          label: 'Area',
          value: area,
          icon: Icons.place_outlined,
          enabled: district != null,
          hint: district == null ? 'Select district first' : 'Tap to select',
          onTap: () => _pickArea(context),
        ),
        if (detail != null) ...[
          const SizedBox(height: 12),
          TextField(
            controller: detail,
            decoration: const InputDecoration(
              labelText: 'House / road / village (optional)',
              prefixIcon: Icon(Icons.home_outlined),
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ],
    );
  }
}
