import 'package:flutter/material.dart';

import '../api.dart';
import '../data/bd_locations.dart';
import '../location_picker.dart';
import '../ui.dart';

String? _nz(Object? v) {
  final s = '${v ?? ''}'.trim();
  return s.isEmpty ? null : s;
}

// ------------------------------------------------------------------ card
class EventCard extends StatelessWidget {
  final Map<String, dynamic> e;
  final Widget? actions;
  const EventCard(this.e, {super.key, this.actions});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        onTap: () => Navigator.push(
            context, MaterialPageRoute(builder: (_) => EventDetailScreen(eventId: e['id'] as int, initial: e))),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Expanded(
                    child: Text('${e['title']}',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
                StatusChip('${e['status']}'),
              ]),
              const SizedBox(height: 6),
              Row(children: [
                const Icon(Icons.place_outlined, size: 16),
                const SizedBox(width: 4),
                Expanded(child: Text('${e['location']}')),
                const Icon(Icons.calendar_today_outlined, size: 14),
                const SizedBox(width: 4),
                Text('${e['event_date']}'),
              ]),
              const SizedBox(height: 6),
              Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, runSpacing: 4, children: [
                StatusChip('${e['urgency']}'),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.groups_outlined, size: 16),
                  const SizedBox(width: 4),
                  Text('${e['participant_count']} volunteers'),
                ]),
                if (e['joined_by_me'] == true) const StatusChip('Joined'),
                if (e['joined_by_me'] == true && e['my_release_status'] == 'Pending') const StatusChip('Release requested'),
              ]),
              if (actions != null) ...[const SizedBox(height: 8), actions!],
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ feed
/// Event list with
///  - search (type a place like "Khilgaon" or "Sylhet" and every event of that place shows up),
///  - Event-based filter (urgency / required resource / date),
///  - Location-based filter (district, then area).
/// The full list is cached on the phone, so searching and filtering also work offline.
class EventFeedScreen extends StatefulWidget {
  const EventFeedScreen({super.key});

  @override
  State<EventFeedScreen> createState() => _EventFeedScreenState();
}

class _EventFeedScreenState extends State<EventFeedScreen> {
  final search = TextEditingController();
  List<Map<String, dynamic>>? all;
  String? error;

  String q = '';
  String mode = 'event'; // 'event' or 'location'
  String urgency = '';
  String resource = '';
  String when = ''; // '', 'upcoming', 'past'
  String? district;
  String? area;

  @override
  void initState() {
    super.initState();
    Api.I.dataTick.addListener(_fetch);
    _fetch();
  }

  @override
  void dispose() {
    Api.I.dataTick.removeListener(_fetch);
    search.dispose();
    super.dispose();
  }

  Future<void> _fetch() async {
    try {
      final r = await Api.I.list('/api/events', 'events');
      if (!mounted) return;
      setState(() {
        all = r;
        error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => error = errText(e));
    }
  }

  static List<String> _resourcesOf(Map<String, dynamic> e) =>
      '${e['required_resources'] ?? ''}'.split(',').map((x) => x.trim()).where((x) => x.isNotEmpty).toList();

  static String _today() {
    final d = DateTime.now();
    return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
  }

  List<String> _allResources() {
    final seen = <String, String>{};
    for (final e in all ?? const <Map<String, dynamic>>[]) {
      for (final r in _resourcesOf(e)) {
        seen.putIfAbsent(r.toLowerCase(), () => r);
      }
    }
    return seen.values.toList()..sort();
  }

  bool get _hasFilter =>
      q.isNotEmpty || urgency.isNotEmpty || resource.isNotEmpty || when.isNotEmpty || district != null || area != null;

  List<Map<String, dynamic>> _filtered() {
    final list = all ?? const <Map<String, dynamic>>[];
    final words = normQuery(q).split(RegExp(r'[\s,]+')).where((w) => w.isNotEmpty).toList();
    final today = _today();
    return list.where((e) {
      if (words.isNotEmpty) {
        final hay = normText(
            '${e['title']} ${e['description']} ${e['location']} ${e['district'] ?? ''} ${e['area'] ?? ''} ${e['required_resources'] ?? ''}');
        for (final w in words) {
          if (!hay.contains(w)) return false;
        }
      }
      if (mode == 'event') {
        if (urgency.isNotEmpty && '${e['urgency']}' != urgency) return false;
        if (resource.isNotEmpty && !_resourcesOf(e).any((r) => r.toLowerCase() == resource.toLowerCase())) return false;
        final date = '${e['event_date']}';
        if (when == 'upcoming' && date.compareTo(today) < 0) return false;
        if (when == 'past' && date.compareTo(today) >= 0) return false;
      } else {
        if (district != null && !placeMatches(e, 'district', district!)) return false;
        if (area != null && !placeMatches(e, 'area', area!)) return false;
      }
      return true;
    }).toList();
  }

  void _clearAll() {
    search.clear();
    setState(() {
      q = '';
      urgency = '';
      resource = '';
      when = '';
      district = null;
      area = null;
    });
  }

  Widget _searchBox() {
    return TextField(
      controller: search,
      textInputAction: TextInputAction.search,
      onChanged: (v) => setState(() => q = v.trim()),
      decoration: InputDecoration(
        hintText: 'Search a place (e.g. Khilgaon, Sylhet) or event...',
        prefixIcon: const Icon(Icons.search),
        border: const OutlineInputBorder(),
        suffixIcon: q.isEmpty
            ? null
            : IconButton(
                icon: const Icon(Icons.clear),
                onPressed: () {
                  search.clear();
                  setState(() => q = '');
                },
              ),
      ),
    );
  }

  List<Widget> _eventFilters() {
    final resources = _allResources();
    return [
      Wrap(
        spacing: 8,
        children: [
          for (final u in ['', 'High', 'Medium', 'Low'])
            ChoiceChip(
              label: Text(u.isEmpty ? 'All urgency' : u),
              selected: urgency == u,
              onSelected: (_) => setState(() => urgency = u),
            ),
        ],
      ),
      Wrap(
        spacing: 8,
        children: [
          for (final w in const [
            ['', 'Any date'],
            ['upcoming', 'Upcoming'],
            ['past', 'Past'],
          ])
            ChoiceChip(
              label: Text(w[1]),
              selected: when == w[0],
              onSelected: (_) => setState(() => when = w[0]),
            ),
        ],
      ),
      const SizedBox(height: 8),
      PickField(
        label: 'Required resource',
        value: resource.isEmpty ? null : resource,
        icon: Icons.inventory_2_outlined,
        hint: 'Any resource',
        enabled: resources.isNotEmpty,
        onClear: () => setState(() => resource = ''),
        onTap: () async {
          final r = await pickFromList(context, 'Required resource', resources, selected: resource);
          if (r != null && mounted) setState(() => resource = r);
        },
      ),
      const SizedBox(height: 8),
    ];
  }

  List<Widget> _locationFilters() {
    return [
      PickField(
        label: 'District',
        value: district,
        icon: Icons.map_outlined,
        hint: 'All districts',
        onClear: () => setState(() {
          district = null;
          area = null;
        }),
        onTap: () async {
          final d = await pickFromList(context, 'Select district', bdDistricts, selected: district);
          if (d != null && mounted) {
            setState(() {
              if (d != district) area = null;
              district = d;
            });
          }
        },
      ),
      const SizedBox(height: 8),
      PickField(
        label: 'Area',
        value: area,
        icon: Icons.place_outlined,
        enabled: district != null,
        hint: district == null ? 'Select district first' : 'All areas',
        onClear: () => setState(() => area = null),
        onTap: () async {
          final a = await pickFromList(context, 'Select area in $district', areasOf(district), selected: area);
          if (a != null && mounted) setState(() => area = a);
        },
      ),
      const SizedBox(height: 8),
    ];
  }

  List<Widget> _listBody(List<Map<String, dynamic>> list) {
    if (all == null && error == null) {
      return const [Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))];
    }
    if (all == null) {
      return [
        Padding(
          padding: const EdgeInsets.all(24),
          child: Column(children: [
            Icon(Icons.error_outline, color: Colors.red.shade700, size: 40),
            const SizedBox(height: 8),
            Text(error!, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            OutlinedButton(onPressed: _fetch, child: const Text('Retry')),
          ]),
        ),
      ];
    }
    if (list.isEmpty) {
      return const [Padding(padding: EdgeInsets.all(40), child: Center(child: Text('No approved events match your search / filter')))];
    }
    return [for (final e in list) EventCard(e)];
  }

  @override
  Widget build(BuildContext context) {
    final list = _filtered();
    return Scaffold(
      body: RefreshIndicator(
        onRefresh: _fetch,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 90),
          children: [
            _searchBox(),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'event', label: Text('Event based'), icon: Icon(Icons.event_note_outlined)),
                  ButtonSegment(value: 'location', label: Text('Location based'), icon: Icon(Icons.place_outlined)),
                ],
                selected: {mode},
                onSelectionChanged: (s) => setState(() {
                  mode = s.first;
                  // each mode has its own filters, so start clean
                  urgency = '';
                  resource = '';
                  when = '';
                  district = null;
                  area = null;
                }),
              ),
            ),
            const SizedBox(height: 8),
            if (mode == 'event') ..._eventFilters() else ..._locationFilters(),
            Row(children: [
              Expanded(
                child: Text('${list.length} event(s)', style: const TextStyle(color: Colors.black54)),
              ),
              if (_hasFilter)
                TextButton.icon(onPressed: _clearAll, icon: const Icon(Icons.filter_alt_off_outlined), label: const Text('Clear all')),
            ]),
            ..._listBody(list),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const EventFormScreen())),
        icon: const Icon(Icons.add),
        label: const Text('New event'),
      ),
    );
  }
}

// -------------------------------------------------------------- my events
class MyEventsScreen extends StatelessWidget {
  const MyEventsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: const TabBar(tabs: [Tab(text: 'Created by me'), Tab(text: 'Joined events')]),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const EventFormScreen())),
          icon: const Icon(Icons.add),
          label: const Text('New event'),
        ),
        body: TabBarView(
          children: [
            AsyncList(
              loader: () => Api.I.list('/api/events?mine=1', 'events'),
              emptyText: 'You have not created any events',
              local: () => [
                for (final p in Api.I.pendingOf(['create_event', 'update_event'])) PendingTile(p),
              ],
              itemBuilder: (context, e) => EventCard(e),
            ),
            AsyncList(
              loader: () => Api.I.list('/api/my-joined-events', 'events'),
              emptyText: 'You have not joined any events yet',
              itemBuilder: (context, e) => EventCard(e),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ event form
class EventFormScreen extends StatefulWidget {
  final Map<String, dynamic>? event;
  const EventFormScreen({super.key, this.event});

  @override
  State<EventFormScreen> createState() => _EventFormScreenState();
}

class _EventFormScreenState extends State<EventFormScreen> {
  late final TextEditingController title, desc, detail, date, res;
  String urgency = 'Medium';
  String? district;
  String? area;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    final e = widget.event;
    title = TextEditingController(text: '${e?['title'] ?? ''}');
    desc = TextEditingController(text: '${e?['description'] ?? ''}');
    date = TextEditingController(text: '${e?['event_date'] ?? ''}');
    res = TextEditingController(text: '${e?['required_resources'] ?? ''}');
    urgency = '${e?['urgency'] ?? 'Medium'}';
    district = _nz(e?['district']);
    area = _nz(e?['area']);
    detail = TextEditingController(text: e == null ? '' : detailFromLocation('${e['location'] ?? ''}', area, district));
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 3),
    );
    if (d != null) {
      final m = d.month.toString().padLeft(2, '0');
      final dd = d.day.toString().padLeft(2, '0');
      setState(() => date.text = '${d.year}-$m-$dd');
    }
  }

  Future<void> _save() async {
    if (title.text.trim().isEmpty || desc.text.trim().isEmpty || date.text.trim().isEmpty) {
      snack(context, 'Title, description and date are required', error: true);
      return;
    }
    if (district == null || area == null) {
      snack(context, 'Select the district and the area', error: true);
      return;
    }
    final data = <String, dynamic>{
      'title': title.text.trim(),
      'description': desc.text.trim(),
      'location': composeLocation(detail: detail.text, area: area, district: district),
      'district': district,
      'area': area,
      'event_date': date.text.trim(),
      'required_resources': res.text.trim(),
      'urgency': urgency,
    };
    setState(() => busy = true);
    try {
      final String msg;
      if (widget.event == null) {
        msg = await Api.I.submitEvent(data);
      } else {
        msg = await Api.I.updateEvent(widget.event!['id'] as int, data, widget.event!['version'] as String?);
      }
      if (!mounted) return;
      snack(context, msg);
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        snack(context, errText(e), error: true);
        setState(() => busy = false);
      }
    }
  }

  Widget _f(TextEditingController c, String label, {int lines = 1, VoidCallback? onTap, IconData? icon}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: c,
        maxLines: lines,
        readOnly: onTap != null,
        onTap: onTap,
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          suffixIcon: icon == null ? null : Icon(icon),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.event != null;
    return Scaffold(
      appBar: AppBar(title: Text(editing ? 'Edit event' : 'Create relief event')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            _f(title, 'Event title'),
            _f(desc, 'Description', lines: 3),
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
            _f(date, 'Event date', onTap: _pickDate, icon: Icons.calendar_month),
            _f(res, 'Required resources (e.g. Rice, Water, Blanket)', lines: 2),
            DropdownButtonFormField<String>(
              value: urgency,
              decoration: const InputDecoration(labelText: 'Urgency', border: OutlineInputBorder()),
              items: const [
                DropdownMenuItem(value: 'Low', child: Text('Low')),
                DropdownMenuItem(value: 'Medium', child: Text('Medium')),
                DropdownMenuItem(value: 'High', child: Text('High')),
              ],
              onChanged: (v) => setState(() => urgency = v ?? 'Medium'),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: busy ? null : _save,
                icon: const Icon(Icons.send),
                label: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(editing ? 'Save & resubmit' : 'Submit for approval'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------- event detail
class EventDetailScreen extends StatefulWidget {
  final int eventId;
  final Map<String, dynamic>? initial; // list item, so the page opens instantly (also offline)
  const EventDetailScreen({super.key, required this.eventId, this.initial});

  @override
  State<EventDetailScreen> createState() => _EventDetailScreenState();
}

class _EventDetailScreenState extends State<EventDetailScreen> {
  Map<String, dynamic>? e;
  String? error;

  @override
  void initState() {
    super.initState();
    e = widget.initial;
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
      final d = await Api.I.get('/api/events/${widget.eventId}');
      if (!mounted) return;
      setState(() {
        e = Map<String, dynamic>.from(d['event'] as Map);
        error = null;
      });
    } catch (x) {
      if (mounted) setState(() => error = errText(x));
    }
  }

  Future<void> _do(Future<dynamic> Function() f) async {
    final ok = await runAction(context, f);
    if (ok) _load();
  }

  Future<void> _reject() async {
    final r = await askFields(context, 'Reject event', {'Reason': ''}, okText: 'Reject');
    if (r == null) return;
    await _do(() => Api.I.post('/api/events/${widget.eventId}/review', {'decision': 'reject', 'reason': r['Reason']}));
  }

  Future<void> _requestRelease() async {
    final r = await askFields(context, 'Request release', {'Reason': ''}, okText: 'Send request');
    if (r == null || !mounted) return;
    final reason = (r['Reason'] ?? '').trim();
    if (reason.isEmpty) {
      snack(context, 'Please write a reason for the release request', error: true);
      return;
    }
    await _do(() => Api.I.requestRelease(widget.eventId, '${e?['title'] ?? ''}', reason));
  }

  @override
  Widget build(BuildContext context) {
    final ev = e;
    return Scaffold(
      appBar: AppBar(title: const Text('Event details')),
      body: ev == null
          ? Center(child: error != null ? Padding(padding: const EdgeInsets.all(24), child: Text(error!)) : const CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Text('${ev['title']}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Row(children: [StatusChip('${ev['status']}'), const SizedBox(width: 8), StatusChip('${ev['urgency']}')]),
                  const SizedBox(height: 12),
                  Text('${ev['description']}'),
                  const Divider(height: 28),
                  kv('Location', ev['location']),
                  kv('Date', ev['event_date']),
                  kv('Resources', (ev['required_resources'] ?? '').toString().isEmpty ? '-' : ev['required_resources']),
                  kv('Created by', ev['creator_name']),
                  kv('Volunteers', ev['participant_count']),
                  if (ev['status'] == 'Rejected' && ev['reject_reason'] != null) kv('Reject reason', ev['reject_reason']),
                  const SizedBox(height: 16),
                  ..._buttons(ev),
                ],
              ),
            ),
    );
  }

  List<Widget> _buttons(Map<String, dynamic> ev) {
    final role = Api.I.role;
    final mine = ev['creator_id'] == Api.I.userId;
    final id = widget.eventId;
    final w = <Widget>[];
    if (role == 'Volunteer' && ev['status'] == 'Approved') {
      if (ev['joined_by_me'] == true) {
        if (ev['my_release_status'] == 'Pending' || Api.I.hasPending('release_request', id)) {
          w.add(OutlinedButton.icon(
            onPressed: null,
            icon: const Icon(Icons.hourglass_top),
            label: const Text('Release request pending'),
          ));
        } else {
          if (ev['my_release_status'] == 'Rejected') {
            w.add(Text('Your last release request was rejected. You are still part of this event.',
                style: TextStyle(color: Colors.red.shade700)));
          }
          w.add(OutlinedButton.icon(
            onPressed: _requestRelease,
            icon: const Icon(Icons.exit_to_app),
            label: const Text('Request release'),
          ));
        }
      } else if (Api.I.hasPending('join_event', id)) {
        w.add(FilledButton.icon(
          onPressed: null,
          icon: const Icon(Icons.hourglass_top),
          label: const Text('Join saved - waiting for internet'),
        ));
      } else {
        w.add(FilledButton.icon(
          onPressed: () => _do(() => Api.I.joinEvent(id, '${ev['title']}')),
          icon: const Icon(Icons.volunteer_activism),
          label: const Text('Join this event'),
        ));
      }
    }
    if (mine || role == 'Admin') {
      w.add(OutlinedButton.icon(
        onPressed: () => Navigator.push(
            context, MaterialPageRoute(builder: (_) => ParticipantsScreen(eventId: id, title: '${ev['title']}'))),
        icon: const Icon(Icons.groups),
        label: const Text('View participants'),
      ));
    }
    if (mine && (ev['status'] == 'Pending' || ev['status'] == 'Rejected')) {
      w.add(OutlinedButton.icon(
        onPressed: () async {
          await Navigator.push(context, MaterialPageRoute(builder: (_) => EventFormScreen(event: ev)));
          _load();
        },
        icon: const Icon(Icons.edit),
        label: const Text('Edit & resubmit'),
      ));
    }
    if (role == 'Admin' && ev['status'] == 'Pending') {
      w.add(Row(children: [
        Expanded(
          child: FilledButton.icon(
            onPressed: () => _do(() => Api.I.post('/api/events/$id/review', {'decision': 'approve'})),
            icon: const Icon(Icons.check),
            label: const Text('Approve'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: FilledButton.tonalIcon(
            onPressed: _reject,
            icon: const Icon(Icons.close),
            label: const Text('Reject'),
          ),
        ),
      ]));
    }
    return [for (final x in w) Padding(padding: const EdgeInsets.only(bottom: 10), child: x)];
  }
}

class ParticipantsScreen extends StatelessWidget {
  final int eventId;
  final String title;
  const ParticipantsScreen({super.key, required this.eventId, required this.title});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Participants - $title', overflow: TextOverflow.ellipsis)),
      body: AsyncList(
        loader: () => Api.I.list('/api/events/$eventId/participants', 'participants'),
        emptyText: 'No volunteers have joined yet',
        itemBuilder: (context, p) => Card(
          child: ListTile(
            leading: const CircleAvatar(child: Icon(Icons.person)),
            title: Text('${p['name']}'),
            subtitle: Text('${p['phone']}  |  ${p['email']}'),
            trailing: Text('${p['joined_at']}'.split(' ').first),
          ),
        ),
      ),
    );
  }
}
