import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' show ClientException;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'tahfidz_capabilities.dart';
import 'tahfidz_history.dart';
import 'tahfidz_models.dart';
import 'tahfidz_pairing_code.dart';

enum TahfidzMutation {
  createTarget('create_target'),
  archiveTarget('archive_target'),
  practice('save_practice'),
  createSession('create_session'),
  issue('issue_pairing'),
  claim('claim_pairing'),
  confirm('confirm_pairing'),
  start('start_session'),
  cancel('cancel_session'),
  submit('submit_review'),
  resolve('resolve_review'),
  mentorNote('save_mentor_note'),
  examiner('set_examiner'),
  config('set_config'),
  rubric('create_rubric'),
  voidSession('void_session');

  const TahfidzMutation(this.rpc);
  final String rpc;
}

abstract interface class TahfidzRepository {
  Future<TahfidzCapabilities> capabilities();
  Future<TahfidzDashboard> dashboard();
  Future<TahfidzProgress> progress(String target, {int? surah, int? cursor});
  Future<TahfidzSession> session(String id);
  Future<TahfidzHistoryPage> history(TahfidzHistoryQuery query);
  Future<TahfidzJson> monitor(TahfidzJson filters);
  Future<TahfidzJson> analytics();
  Future<TahfidzJson> adminSettings({String? after});
  Future<TahfidzJson> report(TahfidzJson filters);
  Future<List<Object?>> memberNotes();
  Future<TahfidzJson> mutate(TahfidzMutation operation, TahfidzJson args);
}

typedef TahfidzScope = ({String id, String? groupId});
final tahfidzRepositoryProvider = Provider<TahfidzRepository?>((_) => null);
final tahfidzCapabilityProvider = FutureProvider.autoDispose
    .family<TahfidzCapabilities?, TahfidzScope>(
      (ref, _) async => ref.watch(tahfidzRepositoryProvider)?.capabilities(),
    );

class SupabaseTahfidzRepository implements TahfidzRepository {
  SupabaseTahfidzRepository(SupabaseClient client)
    : _invoke = ((name, params) async => client.rpc(name, params: params));

  SupabaseTahfidzRepository.withRpc(this._invoke);
  final Future<Object?> Function(String name, TahfidzJson? params) _invoke;

  Future<Object?> _rpc(String name, [TahfidzJson? args]) async {
    try {
      return await _invoke(
        'tahfidz_${name}_v1',
        args,
      ).timeout(const Duration(seconds: 15));
    } on PostgrestException catch (error) {
      final message = error.message;
      final code = error.code == 'PGRST202'
          ? 'CONTRACT_UNAVAILABLE'
          : RegExp(r'^[A-Z_]{3,64}$').hasMatch(message)
          ? message
          : error.code ?? 'REQUEST_FAILED';
      throw TahfidzFailure(code);
    } on ClientException {
      throw const TahfidzFailure('OFFLINE');
    } on TimeoutException {
      throw const TahfidzFailure('OFFLINE');
    }
  }

  @override
  Future<TahfidzCapabilities> capabilities() async =>
      TahfidzCapabilities.parse(await _rpc('get_capabilities')) ??
      (throw const TahfidzFailure('CONTRACT_UNAVAILABLE'));

  @override
  Future<TahfidzDashboard> dashboard() async =>
      TahfidzDashboard(tahfidzObject(await _rpc('get_dashboard')));

  @override
  Future<TahfidzProgress> progress(
    String target, {
    int? surah,
    int? cursor,
  }) async => TahfidzProgress(
    tahfidzObject(
      await _rpc('get_target_progress', {
        'p_target_id': target,
        'p_surah_no': surah,
        'p_after_ordinal': cursor,
        'p_limit': 60,
      }),
    ),
  );

  @override
  Future<TahfidzSession> session(String id) async => TahfidzSession(
    tahfidzObject(await _rpc('get_session', {'p_session_id': id})),
  );

  @override
  Future<TahfidzHistoryPage> history(TahfidzHistoryQuery query) async {
    final cursor = query.cursor;
    final page = TahfidzHistoryPage.parse(
      await _rpc('list_history', {
        'p_perspective': query.perspective,
        'p_limit': 20,
        'p_cursor': cursor == null
            ? null
            : {'created_at': cursor.createdAt, 'session_id': cursor.sessionId},
        'p_date_from': query.from,
        'p_date_to': query.until,
        'p_juz': query.juz,
        'p_mode': query.mode,
        'p_activity': query.activity,
      }),
    );
    if (page == null || page.perspective != query.perspective) {
      throw const TahfidzFailure('CONTRACT_UNAVAILABLE');
    }
    return page;
  }

  @override
  Future<TahfidzJson> monitor(TahfidzJson filters) async =>
      tahfidzObject(await _rpc('monitor', filters));

  @override
  Future<TahfidzJson> analytics() async =>
      tahfidzObject(await _rpc('analytics'));

  @override
  Future<TahfidzJson> adminSettings({String? after}) async =>
      tahfidzObject(await _rpc('get_admin_settings', {'p_after': after}));

  @override
  Future<TahfidzJson> report(TahfidzJson filters) async =>
      tahfidzObject(await _rpc('report', filters));

  @override
  Future<List<Object?>> memberNotes() async {
    final data = await _rpc('get_member_notes');
    if (data is List<Object?>) return data;
    throw const TahfidzFailure('CONTRACT_UNAVAILABLE');
  }

  @override
  Future<TahfidzJson> mutate(
    TahfidzMutation operation,
    TahfidzJson args,
  ) async {
    final data = tahfidzObject(await _rpc(operation.rpc, args));
    if (operation == TahfidzMutation.claim && data['ok'] != true) {
      throw TahfidzFailure(data.optionalText('error') ?? 'PAIRING_INVALID');
    }
    if (operation == TahfidzMutation.issue &&
        data['ok'] == true &&
        (parseTahfidzPairingQr(data.text('qr_payload')) == null ||
            normalizeTahfidzManualCode(data.text('manual_code')) == null ||
            data.time('token_expires_at') == null)) {
      throw const TahfidzFailure('CONTRACT_UNAVAILABLE');
    }
    switch (operation) {
      case TahfidzMutation.issue:
      case TahfidzMutation.claim:
        TahfidzSession(tahfidzObject(data['session']));
      case TahfidzMutation.createTarget:
      case TahfidzMutation.archiveTarget:
      case TahfidzMutation.practice:
        TahfidzTarget(data);
      case TahfidzMutation.createSession:
      case TahfidzMutation.confirm:
      case TahfidzMutation.start:
      case TahfidzMutation.cancel:
      case TahfidzMutation.submit:
      case TahfidzMutation.resolve:
        TahfidzSession(data);
      case TahfidzMutation.mentorNote:
      case TahfidzMutation.examiner:
      case TahfidzMutation.config:
      case TahfidzMutation.rubric:
      case TahfidzMutation.voidSession:
        break;
    }
    return data;
  }
}
