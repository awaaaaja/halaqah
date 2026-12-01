import 'dart:async';

import 'package:flutter/foundation.dart';

import 'attendance.dart';

class MeetingController extends ChangeNotifier {
  MeetingController(this.repository, this.groupId);

  final AttendanceRepository repository;
  final String groupId;
  Meeting? meeting;
  List<CheckIn> entries = [];
  Participant? participant;
  CheckIn? existing;
  bool busy = false;
  bool loading = true;
  String? notice;
  bool _disposed = false;
  int _revision = 0;
  String? _observedMeeting;
  StreamSubscription<void>? _feed;
  Timer? _refresh;
  bool _needsRefresh = false;
  int _readsInFlight = 0;

  bool get scannerVisible => meeting?.open == true && participant == null;
  bool get canScan => !busy && scannerVisible;

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<void> reload() async {
    if (_disposed) return;
    _readsInFlight++;
    final revision = ++_revision;
    try {
      final active = await repository.active(groupId);
      final previous = meeting;
      final latest =
          active ??
          (previous == null
              ? null
              : await repository.meeting(groupId, previous.id));
      final records = latest == null
          ? <CheckIn>[]
          : await repository.checkIns(latest.id);
      if (_disposed || revision != _revision) return;
      if (latest?.id != previous?.id || latest?.open != true) {
        participant = null;
        existing = null;
      } else if (participant != null) {
        existing = records
            .where((entry) => entry.participantId == participant!.id)
            .firstOrNull;
      }
      meeting = latest;
      entries = records;
      _observe(latest?.open == true ? latest?.id : null);
    } catch (_) {
      if (!_disposed && revision == _revision) {
        notice = 'Data sesi belum dapat dimuat. Coba lagi.';
        participant = null;
        existing = null;
        meeting = null;
        entries = [];
      }
    } finally {
      _readsInFlight--;
      if (!_disposed && revision == _revision) {
        loading = false;
        _changed();
      }
      _scheduleRefresh();
    }
  }

  void _observe(String? id) {
    if (_feed != null && _observedMeeting == id) return;
    _observedMeeting = id;
    unawaited(_feed?.cancel());
    _feed = repository.changes(groupId, meetingId: id).listen((_) {
      _needsRefresh = true;
      _scheduleRefresh();
    });
  }

  void _scheduleRefresh() {
    if (_disposed ||
        busy ||
        _readsInFlight > 0 ||
        !_needsRefresh ||
        _refresh != null) {
      return;
    }
    _refresh = Timer(const Duration(milliseconds: 220), () {
      _refresh = null;
      if (_disposed || busy || _readsInFlight > 0) return;
      _needsRefresh = false;
      unawaited(reload());
    });
  }

  Future<void> open(String title) => _run(() async {
    meeting = await repository.open(groupId, title);
    notice = 'Sesi aktif.';
    await reload();
  });

  Future<void> close() => _run(() async {
    final current = meeting;
    if (current == null || !current.open) return;
    meeting = await repository.close(groupId, current.id);
    participant = null;
    existing = null;
    notice = 'Sesi diakhiri.';
    await reload();
  });

  Future<void> scan(String token) async {
    if (!canScan) return;
    final sessionId = meeting!.id;
    await _run(() async {
      final target = await repository.resolve(groupId, token);
      if (target == null) {
        notice =
            'QR tidak dikenal atau peserta tidak tersedia di kelompok ini.';
        return;
      }
      final entry = await repository.checkIn(sessionId, target.id);
      if (meeting?.id != sessionId || meeting?.open != true || _disposed) {
        return;
      }
      participant = target;
      existing = entry;
    });
  }

  void discard() {
    if (busy) return;
    participant = null;
    existing = null;
    notice = null;
    _changed();
  }

  Future<bool> save(AttendanceStatus status) => _mutate(status);
  Future<bool> remove() => _mutate(null);

  Future<bool> _mutate(AttendanceStatus? status) async {
    final target = participant;
    final current = meeting;
    final prior = existing;
    if (target == null || current == null || !current.open || busy) {
      return false;
    }
    var confirmed = false;
    await _run(() async {
      try {
        if (status == null) {
          if (prior == null) return;
          await repository.delete(groupId, current.id, target.id);
        } else if (prior == null) {
          await repository.insert(groupId, current.id, target.id, status);
        } else {
          await repository.update(groupId, current.id, target.id, status);
        }
      } catch (error) {
        // Read the composite key before offering a new write after an ambiguous result.
        try {
          final latest = await repository.meeting(groupId, current.id);
          final actual = await repository.checkIn(current.id, target.id);
          await reload();
          if (latest?.open != true ||
              meeting?.id != current.id ||
              meeting?.open != true) {
            notice = 'Sesi sudah berakhir atau tidak tersedia.';
          } else if (prior == null && actual != null) {
            participant = target;
            existing = actual;
            notice = 'Peserta sudah tercatat. Status terbaru ditampilkan.';
          } else {
            participant = target;
            existing = actual;
            notice = error is AttendanceIssue
                ? error.message
                : 'Hasil belum dapat dikonfirmasi. Status diambil ulang.';
          }
        } catch (_) {
          notice = 'Hasil belum dapat dikonfirmasi. Muat ulang sebelum mencoba lagi.';
          participant = null;
          existing = null;
          meeting = null;
        }
        return;
      }
      if (_disposed) return;
      confirmed = true;
      participant = null;
      existing = null;
      notice = status == null ? 'Catatan dihapus.' : 'Kehadiran disimpan.';
      await reload();
    });
    return confirmed;
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_disposed || busy) return;
    ++_revision;
    _refresh?.cancel();
    _refresh = null;
    busy = true;
    notice = null;
    _changed();
    try {
      await action();
    } catch (error) {
      notice = error is AttendanceIssue
          ? error.message
          : 'Tindakan belum berhasil. Coba lagi.';
    } finally {
      busy = false;
      _changed();
      _scheduleRefresh();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _refresh?.cancel();
    unawaited(_feed?.cancel());
    super.dispose();
  }
}
