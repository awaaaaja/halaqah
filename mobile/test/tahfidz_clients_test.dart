import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:halaqah_mobile/features/tahfidz/tahfidz_models.dart';
import 'package:halaqah_mobile/features/tahfidz/tahfidz_pairing_code.dart';
import 'package:halaqah_mobile/features/tahfidz/tahfidz_repository.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

void main() {
  const port = int.fromEnvironment('TAHFIDZ_BRIDGE_PORT');
  test(
    'web reciter → Flutter listener and Flutter reciter → web listener',
    () async {
      final url = 'http://127.0.0.1:$port';
      final client = SupabaseClient(
        url,
        'synthetic-fixture',
        accessToken: () async => 'flutter-synthetic',
      );
      addTearDown(client.dispose);
      final repository = SupabaseTahfidzRepository(client);

      Future<TahfidzJson> web(
        String path, [
        TahfidzJson input = const {},
      ]) async {
        final response = await http.post(
          Uri.parse('$url/web/$path'),
          body: jsonEncode(input),
        );
        expect(response.statusCode, 200);
        return tahfidzObject(jsonDecode(response.body));
      }

      Future<TahfidzJson> mutate(TahfidzMutation action, TahfidzJson args) =>
          repository.mutate(action, {
            ...args,
            'p_request_id': const Uuid().v4(),
          });

      Future<TahfidzSession> confirm(String id, int revision) async =>
          TahfidzSession(
            await mutate(TahfidzMutation.confirm, {
              'p_session_id': id,
              'p_expected_revision': revision,
            }),
          );

      final webIssued = await web('issue');
      final qr = parseTahfidzPairingQr(webIssued.text('qr'));
      expect(qr, isNotNull);
      final claimed = await mutate(TahfidzMutation.claim, {
        'p_qr_token': qr,
        'p_manual_code': null,
      });
      final listener = TahfidzSession(tahfidzObject(claimed['session']));
      expect(listener.id, webIssued.id('id'));
      expect(listener.reciter, isFalse);
      final webFirst = await web('confirm');
      final flutterConfirmed = await confirm(
        listener.id,
        webFirst.integer('revision'),
      );
      expect(
        flutterConfirmed.reciterConfirmed && flutterConfirmed.listenerConfirmed,
        isTrue,
      );

      final target = TahfidzTarget(
        await mutate(TahfidzMutation.createTarget, {
          'p_juz': [1, 2],
          'p_target_date': null,
          'p_replace': false,
        }),
      );
      final draft = TahfidzSession(
        await mutate(TahfidzMutation.createSession, {
          'p_target_id': target.id,
          'p_surah': 2,
          'p_ayah_start': 139,
          'p_ayah_end': 140,
          'p_activity_type': 'murajaah',
          'p_assessment_mode': 'listening',
        }),
      );
      final issued = await mutate(TahfidzMutation.issue, {
        'p_session_id': draft.id,
        'p_expected_revision': draft.revision,
      });
      final webClaimed = await web('claim', {
        'code': issued.text('manual_code'),
      });
      expect(webClaimed.id('id'), draft.id);
      final accepted = await confirm(draft.id, webClaimed.integer('revision'));
      final snapshot = await repository.session(accepted.id);
      expect(
        snapshot.reciter &&
            snapshot.reciterConfirmed &&
            snapshot.listenerConfirmed,
        isTrue,
      );
    },
    skip: port == 0
        ? 'Run the disposable PostgreSQL client parity replay.'
        : false,
  );
}
