import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'attendance.dart';

class SupabaseAttendanceRepository implements AttendanceRepository {
  SupabaseAttendanceRepository(this._client, {required this.writesEnabled});

  final SupabaseClient _client;
  @override
  final bool writesEnabled;

  static const _meetingColumns =
      'id,judul_materi,tanggal,is_open,dibuka_at,ditutup_at,groups(nama_kelompok)';
  static const _attendanceColumns =
      'user_id,status,waktu_absen,profiles!attendances_user_id_fkey(nama)';
  static const _pageSize = 30;

  @override
  Future<String?> myQr() async => await _client.rpc<String?>('get_my_qr_token');

  Meeting _meeting(Map<String, dynamic> row) => (
    id: row['id'] as String,
    title: (row['judul_materi'] as String?)?.trim() ?? '',
    date: row['tanggal'] as String,
    groupName:
        (row['groups'] as Map<String, dynamic>?)?['nama_kelompok'] as String?,
    open: row['is_open'] == true,
    openedAt: DateTime.tryParse(row['dibuka_at'] as String? ?? ''),
    closedAt: DateTime.tryParse(row['ditutup_at'] as String? ?? ''),
  );

  CheckIn _checkIn(Map<String, dynamic> row) => (
    participantId: row['user_id'] as String,
    status: AttendanceStatus.values
        .where((item) => item.name == row['status'])
        .firstOrNull,
    recordedAt: DateTime.tryParse(row['waktu_absen'] as String? ?? ''),
    name: (row['profiles'] as Map<String, dynamic>?)?['nama'] as String?,
  );

  @override
  Future<List<HistoryEntry>> memberHistory(String userId, int offset) async {
    if (_client.auth.currentUser?.id != userId) {
      throw const AttendanceIssue('Sesi login sudah berubah.');
    }
    final rows = await _client
        .from('attendances')
        .select(
          'id,user_id,status,waktu_absen,sessions!inner($_meetingColumns)',
        )
        .eq('user_id', userId)
        .order('waktu_absen', ascending: false)
        .order('id')
        .range(offset, offset + _pageSize - 1);
    return rows
        .map(
          (row) => (
            meeting: _meeting(row['sessions'] as Map<String, dynamic>),
            attendance: _checkIn(row),
          ),
        )
        .toList();
  }

  @override
  Future<List<Meeting>> mentorHistory(String groupId, int offset) async {
    final rows = await _client
        .from('sessions')
        .select(_meetingColumns)
        .eq('group_id', groupId)
        .eq('is_open', false)
        .order('created_at', ascending: false)
        .order('id')
        .range(offset, offset + _pageSize - 1);
    return rows.map(_meeting).toList();
  }

  @override
  Future<Meeting?> active(String groupId) async {
    final row = await _client
        .from('sessions')
        .select(_meetingColumns)
        .eq('group_id', groupId)
        .eq('is_open', true)
        .maybeSingle();
    return row == null ? null : _meeting(row);
  }

  @override
  Future<Meeting?> meeting(String groupId, String meetingId) async {
    final row = await _client
        .from('sessions')
        .select(_meetingColumns)
        .eq('group_id', groupId)
        .eq('id', meetingId)
        .maybeSingle();
    return row == null ? null : _meeting(row);
  }

  Future<String> _actor(String groupId) async {
    if (!writesEnabled) {
      throw const AttendanceIssue('Perubahan absensi belum diaktifkan.');
    }
    final id = _client.auth.currentUser?.id;
    if (id == null) throw const AttendanceIssue('Sesi login sudah berakhir.');
    final actor = await _client
        .from('profiles')
        .select('role,status_akun,group_id')
        .eq('id', id)
        .maybeSingle();
    if (actor?['role'] != 'admin' ||
        actor?['status_akun'] != 'aktif' ||
        actor?['group_id'] != groupId ||
        _client.auth.currentUser?.id != id) {
      throw const AttendanceIssue('Akses ke sesi ini sudah berubah.');
    }
    return id;
  }

  @override
  Future<Meeting> open(String groupId, String title) async {
    final id = await _actor(groupId);
    try {
      final row = await _client
          .from('sessions')
          .insert({
            'group_id': groupId,
            'judul_materi': title,
            'created_by': id,
          })
          .select(_meetingColumns)
          .single()
          .timeout(const Duration(seconds: 15));
      return _meeting(row);
    } catch (_) {
      final existing = await active(groupId);
      if (existing != null) return existing;
      rethrow;
    }
  }

  @override
  Future<Meeting> close(String groupId, String meetingId) async {
    await _actor(groupId);
    try {
      final row = await _client
          .from('sessions')
          .update({
            'is_open': false,
            'ditutup_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('group_id', groupId)
          .eq('id', meetingId)
          .eq('is_open', true)
          .select(_meetingColumns)
          .single()
          .timeout(const Duration(seconds: 15));
      return _meeting(row);
    } catch (_) {
      final latest = await meeting(groupId, meetingId);
      if (latest != null && !latest.open) return latest;
      rethrow;
    }
  }

  Future<bool> _eligible(String groupId, String participantId) async {
    final target = await _client
        .from('profiles')
        .select('id')
        .eq('id', participantId)
        .eq('group_id', groupId)
        .eq('role', 'user')
        .eq('status_akun', 'aktif')
        .maybeSingle();
    return target != null;
  }

  @override
  Future<Participant?> resolve(String groupId, String token) async {
    final rows = await _client.rpc<List<dynamic>>(
      'get_profile_by_token',
      params: {'token': token},
    );
    if (rows.length != 1) return null;
    final row = rows.single as Map<String, dynamic>;
    final participantId = row['id'] as String;
    if (!await _eligible(groupId, participantId)) return null;
    return (
      id: participantId,
      name: row['nama'] as String,
      nim: row['nim'] as String?,
    );
  }

  @override
  Future<List<CheckIn>> checkIns(String meetingId) async {
    final result = <CheckIn>[];
    const size = 100;
    for (var offset = 0; ; offset += size) {
      final rows = await _client
          .from('attendances')
          .select(_attendanceColumns)
          .eq('session_id', meetingId)
          .order('waktu_absen', ascending: false)
          .order('user_id')
          .range(offset, offset + size - 1);
      result.addAll(rows.map(_checkIn));
      if (rows.length < size) return result;
    }
  }

  @override
  Future<CheckIn?> checkIn(String meetingId, String participantId) async {
    final row = await _client
        .from('attendances')
        .select(_attendanceColumns)
        .eq('session_id', meetingId)
        .eq('user_id', participantId)
        .maybeSingle();
    return row == null ? null : _checkIn(row);
  }

  Future<String> _writeContext(
    String groupId,
    String meetingId,
    String participantId,
  ) async {
    final id = await _actor(groupId);
    if (!await _eligible(groupId, participantId)) {
      throw const AttendanceIssue(
        'Peserta tidak dapat dicatat di kelompok ini.',
      );
    }
    if ((await meeting(groupId, meetingId))?.open != true) {
      throw const AttendanceIssue('Sesi sudah berakhir atau tidak tersedia.');
    }
    if (_client.auth.currentUser?.id != id) {
      throw const AttendanceIssue('Sesi login sudah berubah.');
    }
    return id;
  }

  @override
  Future<void> insert(
    String groupId,
    String meetingId,
    String participantId,
    AttendanceStatus status,
  ) async {
    final actor = await _writeContext(groupId, meetingId, participantId);
    await _client
        .from('attendances')
        .insert({
          'session_id': meetingId,
          'user_id': participantId,
          'scanned_by': actor,
          'status': status.name,
        })
        .timeout(const Duration(seconds: 15));
  }

  @override
  Future<void> update(
    String groupId,
    String meetingId,
    String participantId,
    AttendanceStatus status,
  ) async {
    await _writeContext(groupId, meetingId, participantId);
    await _client
        .from('attendances')
        .update({'status': status.name})
        .eq('session_id', meetingId)
        .eq('user_id', participantId)
        .select('id')
        .single()
        .timeout(const Duration(seconds: 15));
  }

  @override
  Future<void> delete(
    String groupId,
    String meetingId,
    String participantId,
  ) async {
    await _writeContext(groupId, meetingId, participantId);
    await _client
        .from('attendances')
        .delete()
        .eq('session_id', meetingId)
        .eq('user_id', participantId)
        .select('id')
        .single()
        .timeout(const Duration(seconds: 15));
  }

  @override
  Stream<void> changes(String groupId, {String? meetingId}) {
    late final StreamController<void> feed;
    late RealtimeChannel channel;
    void invalidate() {
      if (!feed.isClosed) feed.add(null);
    }

    feed = StreamController<void>(
      onListen: () {
        channel = _client
            .channel(
              'mobile-attendance-$groupId-$meetingId-${identityHashCode(feed)}',
            )
            .onPostgresChanges(
              event: PostgresChangeEvent.all,
              schema: 'public',
              table: 'sessions',
              filter: PostgresChangeFilter(
                type: PostgresChangeFilterType.eq,
                column: 'group_id',
                value: groupId,
              ),
              callback: (_) => invalidate(),
            );
        if (meetingId != null) {
          channel.onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'attendances',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'session_id',
              value: meetingId,
            ),
            callback: (_) => invalidate(),
          );
        }
        channel.subscribe((status, _) {
          if (status == RealtimeSubscribeStatus.subscribed) invalidate();
        });
      },
      onCancel: () => _client.removeChannel(channel),
    );
    return feed.stream;
  }
}
