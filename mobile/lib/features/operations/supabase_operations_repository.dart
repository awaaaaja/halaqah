import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/auth/session.dart';
import 'operations.dart';

class SupabaseOperationsRepository implements OperationsRepository {
  SupabaseOperationsRepository(this._client, {required this.writesEnabled});

  final SupabaseClient _client;
  @override
  final bool writesEnabled;

  static const _personFields =
      'id,nama,nim,role,status_akun,group_id,groups(nama_kelompok)';
  static const _groupFields = 'id,nama_kelompok,deskripsi,murabbi_id';

  Future<({String id, String? groupId})> _actor(
    Role role, {
    bool write = false,
  }) async {
    if (write && !writesEnabled) {
      throw const OperationsIssue(
        'Perubahan operasional belum diaktifkan di lingkungan ini.',
      );
    }
    final id = _client.auth.currentUser?.id;
    if (id == null) throw const OperationsIssue('Silakan masuk kembali.');
    final row = await _client
        .from('profiles')
        .select('role,status_akun,group_id')
        .eq('id', id)
        .maybeSingle();
    if (_client.auth.currentUser?.id != id ||
        row?['role'] != role.wire ||
        row?['status_akun'] != 'aktif') {
      throw const OperationsIssue(
        'Akses operasional tidak tersedia untuk akun ini.',
      );
    }
    return (id: id, groupId: row?['group_id'] as String?);
  }

  static AccountStatus _status(Object? value) => switch (value) {
    'aktif' => AccountStatus.active,
    'pending' => AccountStatus.pending,
    _ => AccountStatus.inactive,
  };

  static String _wireStatus(AccountStatus status) => switch (status) {
    AccountStatus.active => 'aktif',
    AccountStatus.pending => 'pending',
    AccountStatus.inactive => 'nonaktif',
  };

  Person _person(Map<String, dynamic> row) => (
    id: row['id'] as String,
    name: row['nama'] as String,
    nim: row['nim'] as String?,
    email: row['email'] as String?,
    role: Role.values.singleWhere((role) => role.wire == row['role']),
    status: _status(row['status_akun']),
    groupId: row['group_id'] as String?,
    groupName:
        (row['groups'] as Map<String, dynamic>?)?['nama_kelompok'] as String?,
  );

  Group _group(Map<String, dynamic> row, {String? mentorName}) => (
    id: row['id'] as String,
    name: row['nama_kelompok'] as String,
    description: row['deskripsi'] as String?,
    mentorId: row['murabbi_id'] as String?,
    mentorName: mentorName,
  );

  String _searchPattern(String input) {
    final escaped = input
        .trim()
        .replaceAll(r'\', r'\\')
        .replaceAll('%', r'\%')
        .replaceAll('_', r'\_');
    return '%$escaped%';
  }

  @override
  Future<List<Person>> people(
    Roster roster, {
    required int offset,
    String search = '',
  }) async {
    final actor = await _actor(roster.caller);
    if (roster.caller == Role.mentor && actor.groupId == null) return [];
    final includeEmail = roster == Roster.accounts || roster == Roster.approval;
    var query = _client
        .from('profiles')
        .select(includeEmail ? '$_personFields,email' : _personFields);
    switch (roster) {
      case Roster.members:
        query = query
            .eq('role', 'user')
            .eq('group_id', actor.groupId!)
            .eq('status_akun', 'aktif');
      case Roster.candidates:
        query = query
            .eq('role', 'user')
            .isFilter('group_id', null)
            .eq('status_akun', 'aktif');
      case Roster.approval:
        query = query.eq('role', 'user').eq('status_akun', 'pending');
      case Roster.mentors:
        query = query.eq('role', 'admin');
      case Roster.accounts:
        break;
    }
    if (search.trim().isNotEmpty) {
      query = query.ilike('nama', _searchPattern(search));
    }
    final rows = await query
        .order('nama', ascending: true)
        .order('id', ascending: true)
        .range(offset, offset + operationsPageSize - 1);
    return rows.map(_person).toList();
  }

  @override
  Future<List<Group>> groups({required int offset, String search = ''}) async {
    await _actor(Role.operator);
    var query = _client.from('groups').select(_groupFields);
    if (search.trim().isNotEmpty) {
      query = query.ilike('nama_kelompok', _searchPattern(search));
    }
    final rows = await query
        .order('nama_kelompok', ascending: true)
        .order('id', ascending: true)
        .range(offset, offset + operationsPageSize - 1);
    final mentorIds = rows
        .map((row) => row['murabbi_id'])
        .whereType<String>()
        .toSet();
    if (mentorIds.isEmpty) return rows.map(_group).toList();
    final mentors = await _client
        .from('profiles')
        .select('id,nama')
        .inFilter('id', mentorIds.toList());
    final names = {
      for (final mentor in mentors) mentor['id']: mentor['nama'] as String,
    };
    return rows
        .map((row) => _group(row, mentorName: names[row['murabbi_id']]))
        .toList();
  }

  @override
  Future<List<LiveSession>> openSessions(int offset) async {
    await _actor(Role.operator);
    final rows = await _client
        .from('sessions')
        .select('id,judul_materi,tanggal,groups(nama_kelompok)')
        .eq('is_open', true)
        .order('dibuka_at', ascending: false)
        .order('id', ascending: true)
        .range(offset, offset + operationsPageSize - 1);
    return rows
        .map(
          (row) => (
            id: row['id'] as String,
            title: row['judul_materi'] as String? ?? '',
            date: row['tanggal'] as String,
            groupName:
                (row['groups'] as Map<String, dynamic>?)?['nama_kelompok']
                    as String?,
          ),
        )
        .toList();
  }

  @override
  Future<Overview> overview() async {
    await _actor(Role.operator);
    final counts = await Future.wait<int>([
      _client.from('groups').count(CountOption.exact),
      _client
          .from('profiles')
          .count(CountOption.exact)
          .eq('role', 'user')
          .eq('status_akun', 'aktif'),
      _client
          .from('profiles')
          .count(CountOption.exact)
          .eq('role', 'admin')
          .eq('status_akun', 'aktif'),
      _client
          .from('profiles')
          .count(CountOption.exact)
          .eq('role', 'user')
          .eq('status_akun', 'pending'),
      _client.from('sessions').count(CountOption.exact).eq('is_open', true),
    ]);
    return (
      groups: counts[0],
      members: counts[1],
      mentors: counts[2],
      pending: counts[3],
      openSessions: counts[4],
    );
  }

  @override
  Future<void> assign(String participantId) async {
    final actor = await _actor(Role.mentor, write: true);
    final groupId = actor.groupId;
    if (groupId == null) {
      throw const OperationsIssue('Akun Murabbi belum memiliki kelompok.');
    }
    final rows = await _client
        .from('profiles')
        .update({'group_id': groupId})
        .eq('id', participantId)
        .eq('role', 'user')
        .eq('status_akun', 'aktif')
        .isFilter('group_id', null)
        .select('id');
    if (rows.isEmpty) {
      throw const OperationsIssue(
        'Kandidat sudah berubah atau telah ditugaskan. Daftar dimuat ulang.',
      );
    }
  }

  @override
  Future<void> approve(String participantId, bool approved) async {
    await _actor(Role.operator, write: true);
    final next = approved ? 'aktif' : 'nonaktif';
    final row = await _client
        .from('profiles')
        .select('id')
        .eq('id', participantId)
        .eq('role', 'user')
        .eq('status_akun', 'pending')
        .maybeSingle();
    if (row == null) {
      throw const OperationsIssue(
        'Pengajuan ini sudah berubah. Muat ulang daftar.',
      );
    }
    await _client.rpc<void>(
      'approve_user',
      params: {'target_user_id': participantId, 'new_status': next},
    );
  }

  Future<void> _edge(Map<String, Object?> payload) async {
    try {
      final response = await _client.functions
          .invoke('admin-create-user', body: payload)
          .timeout(const Duration(seconds: 20));
      if (response.data is! Map || (response.data as Map)['success'] != true) {
        throw const OperationsIssue(
          'Server tidak mengonfirmasi perubahan akun. Periksa daftar akun.',
        );
      }
    } on FunctionException catch (error) {
      throw OperationsIssue(switch (error.status) {
        400 => 'Data akun tidak valid atau sudah digunakan.',
        401 || 403 => 'Sesi atau izin pengelola sudah berubah.',
        409 => 'Akun atau penugasan telah berubah. Muat ulang daftar.',
        503 => 'Periksa daftar akun sebelum mengulangi tindakan. Server belum mengonfirmasi hasilnya.',
        _ => 'Perubahan akun belum dapat dikonfirmasi.',
      });
    } on TimeoutException {
      throw const OperationsIssue(
        'Respons terlambat. Periksa daftar akun sebelum mengulangi tindakan.',
      );
    }
  }

  @override
  Future<void> createAccount(NewAccount account) async {
    await _actor(Role.operator, write: true);
    await _edge({
      '_action': 'create',
      'email': account.email,
      'password': account.password,
      'nama': account.name,
      'nim': account.nim,
      'role': account.role.wire,
      'group_id': account.groupId,
    });
  }

  @override
  Future<void> editAccount(Person original, AccountChange change) async {
    final caller = await _actor(Role.operator, write: true);
    if (original.id == caller.id &&
        (change.role != Role.operator ||
            change.status != AccountStatus.active)) {
      throw const OperationsIssue(
        'Jaga akun pengelola yang sedang digunakan tetap aktif.',
      );
    }
    await _edge({
      '_action': 'update',
      'user_id': original.id,
      'nama': change.name,
      'nim': change.nim,
      'role': change.role.wire,
      'status_akun': _wireStatus(change.status),
      if (change.groupId != original.groupId) 'group_id': change.groupId,
    });
  }

  @override
  Future<void> saveGroup(
    Group? original,
    String name,
    String? description,
  ) async {
    await _actor(Role.operator, write: true);
    final payload = {'nama_kelompok': name, 'deskripsi': description};
    if (original == null) {
      await _client.from('groups').insert(payload).select('id').single();
    } else {
      await _client
          .from('groups')
          .update(payload)
          .eq('id', original.id)
          .select('id')
          .single();
    }
  }

  Future<bool> _moveMentor(
    String id, {
    required String? from,
    required String? to,
  }) async {
    var query = _client
        .from('profiles')
        .update({'group_id': to})
        .eq('id', id)
        .eq('role', 'admin');
    query = from == null
        ? query.isFilter('group_id', null)
        : query.eq('group_id', from);
    if (to != null) query = query.eq('status_akun', 'aktif');
    return (await query.select('id')).isNotEmpty;
  }

  Future<Group?> _findGroup(String id) async {
    final row = await _client
        .from('groups')
        .select(_groupFields)
        .eq('id', id)
        .maybeSingle();
    return row == null ? null : _group(row);
  }

  @override
  Future<void> replaceMentor(Group group, Person? replacement) async {
    await _actor(Role.operator, write: true);
    final oldId = group.mentorId;
    final newId = replacement?.id;
    final latest = await _findGroup(group.id);
    if (latest == null || latest.mentorId != oldId) {
      throw const OperationsIssue(
        'Penugasan kelompok sudah berubah. Muat ulang daftar.',
      );
    }
    if (oldId == newId) return;
    if (replacement != null &&
        (replacement.role != Role.mentor ||
            replacement.status != AccountStatus.active ||
            (replacement.groupId != null && replacement.groupId != group.id))) {
      throw const OperationsIssue(
        'Pilih Murabbi aktif yang tidak ditugaskan di kelompok lain.',
      );
    }
    if (oldId != null && !await _moveMentor(oldId, from: group.id, to: null)) {
      throw const OperationsIssue(
        'Penugasan lama sudah berubah. Muat ulang daftar.',
      );
    }
    if (newId == null) return;
    try {
      final unassigned = await _findGroup(group.id);
      if (unassigned == null ||
          unassigned.mentorId != null ||
          !await _moveMentor(newId, from: replacement!.groupId, to: group.id)) {
        throw const OperationsIssue('Penugasan tidak dapat diselesaikan.');
      }
    } catch (_) {
      try {
        final actual = await _findGroup(group.id);
        if (actual?.mentorId == newId) return;
        if (oldId != null &&
            actual != null &&
            actual.mentorId == null &&
            await _moveMentor(oldId, from: null, to: group.id)) {
          throw const OperationsIssue(
            'Penugasan baru gagal. Murabbi lama telah dikembalikan.',
          );
        }
      } on OperationsIssue {
        rethrow;
      } catch (_) {
        // The refreshed directory is the recovery surface for a second failure.
      }
      throw const OperationsIssue(
        'Penugasan belum selesai. Periksa Murabbi yang tercantum pada kelompok.',
      );
    }
  }

  @override
  Future<void> deleteGroup(Group group) async {
    await _actor(Role.operator, write: true);
    final linked = await Future.wait<int>([
      _client
          .from('sessions')
          .count(CountOption.exact)
          .eq('group_id', group.id),
      _client
          .from('profiles')
          .count(CountOption.exact)
          .eq('group_id', group.id),
    ]);
    if (linked[0] != 0) {
      throw const OperationsIssue('Kelompok memiliki riwayat sesi.');
    }
    if (linked[1] != 0 || group.mentorId != null) {
      throw const OperationsIssue(
        'Lepaskan anggota dan Murabbi sebelum menghapus kelompok.',
      );
    }
    await _client
        .from('groups')
        .delete()
        .eq('id', group.id)
        .select('id')
        .single();
  }
}
