import 'package:material_ui/material_ui.dart';

import 'attendance.dart';
import 'meeting_page.dart';

class AttendanceHistoryPage<T> extends StatefulWidget {
  const AttendanceHistoryPage({
    super.key,
    required this.title,
    required this.load,
    required this.itemBuilder,
  });
  final String title;
  final Future<List<T>> Function(int offset) load;
  final Widget Function(BuildContext context, T item) itemBuilder;

  @override
  State<AttendanceHistoryPage<T>> createState() =>
      _AttendanceHistoryPageState<T>();
}

class _AttendanceHistoryPageState<T> extends State<AttendanceHistoryPage<T>> {
  final List<T> _data = [];
  bool _loading = false;
  bool _failed = false;
  bool _more = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool refresh = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _failed = false;
    });
    try {
      final items = await widget.load(refresh ? 0 : _data.length);
      if (!mounted) return;
      setState(() {
        if (refresh) _data.clear();
        _data.addAll(items);
        _more = items.length == 30;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: SafeArea(
      child: RefreshIndicator(
        onRefresh: () => _load(refresh: true),
        child: ListView.builder(
          padding: const EdgeInsets.all(16),
          physics: const AlwaysScrollableScrollPhysics(),
          itemCount: _data.length + 1,
          itemBuilder: (context, index) {
            if (index < _data.length) {
              return widget.itemBuilder(context, _data[index]);
            }
            if (_loading) {
              return const Center(child: CircularProgressIndicator());
            }
            if (_failed) {
              return ListTile(
                title: const Text('Riwayat belum dapat dimuat.'),
                trailing: TextButton(
                  onPressed: _load,
                  child: const Text('Coba lagi'),
                ),
              );
            }
            if (_data.isEmpty) return const Text('Belum ada riwayat.');
            return _more
                ? TextButton(
                    onPressed: _load,
                    child: const Text('Muat berikutnya'),
                  )
                : const SizedBox.shrink();
          },
        ),
      ),
    ),
  );
}

Widget memberHistoryTile(BuildContext context, HistoryEntry item) {
  final at = item.attendance.recordedAt?.toLocal();
  final time = at == null
      ? null
      : MaterialLocalizations.of(context)
            .formatTimeOfDay(TimeOfDay.fromDateTime(at));
  return ListTile(
    title: Text(item.meeting.title.isEmpty ? 'Liqa' : item.meeting.title),
    subtitle: Text(
      [item.meeting.date, item.meeting.groupName, time].nonNulls.join(' · '),
    ),
    trailing: Chip(
      label: Text(item.attendance.status?.label ?? 'Status tidak tersedia'),
    ),
  );
}

Widget mentorHistoryTile(
  BuildContext context,
  Meeting item,
  AttendanceRepository repository,
) => ListTile(
  title: Text(item.title.isEmpty ? 'Liqa' : item.title),
  subtitle: Text(item.date),
  trailing: const Icon(Icons.chevron_right),
  onTap: () => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) =>
        _MeetingHistoryDetails(meeting: item, repository: repository),
  ),
);

class _MeetingHistoryDetails extends StatefulWidget {
  const _MeetingHistoryDetails({
    required this.meeting,
    required this.repository,
  });
  final Meeting meeting;
  final AttendanceRepository repository;

  @override
  State<_MeetingHistoryDetails> createState() => _MeetingHistoryDetailsState();
}

class _MeetingHistoryDetailsState extends State<_MeetingHistoryDetails> {
  late Future<List<CheckIn>> _entries = widget.repository.checkIns(
    widget.meeting.id,
  );

  @override
  Widget build(BuildContext context) => SafeArea(
    child: FutureBuilder(
      future: _entries,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return ListTile(
            title: const Text('Detail sesi belum tersedia.'),
            trailing: TextButton(
              onPressed: () => setState(
                () => _entries = widget.repository.checkIns(widget.meeting.id),
              ),
              child: const Text('Coba lagi'),
            ),
          );
        }
        final records = snapshot.data ?? [];
        return ListView.builder(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: records.length + 1,
          itemBuilder: (context, index) => index == 0
              ? ListTile(
                  title: Text(
                    widget.meeting.title.isEmpty
                        ? 'Liqa'
                        : widget.meeting.title,
                  ),
                  subtitle: Text(
                    records.isEmpty
                        ? 'Belum ada peserta tercatat.'
                        : AttendanceStatus.values
                              .map(
                                (status) =>
                                    '${status.label} ${records.where((record) => record.status == status).length}',
                              )
                              .join(' · '),
                  ),
                )
              : CheckInTile(entry: records[index - 1]),
        );
      },
    ),
  );
}
