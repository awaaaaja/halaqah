import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:halaqah_mobile/core/auth/supabase_auth_repository.dart';
import 'package:halaqah_mobile/core/config/app_config.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('NIM login and confirmed email projection use the expected contract', () async {
    final config = AppConfig(
      environment: Environment.staging,
      url: Uri.parse('https://halaqah-fixture.example.invalid'),
      publicKey: 'sb_publishable_fixture_only',
      allowSignup: false,
      allowEmailChange: true,
    );
    const id = '10000000-0000-4000-8000-000000000001';
    const oldEmail = 'old@example.invalid';
    const newEmail = 'new@example.invalid';
    var canonicalEmail = oldEmail;
    var profileEmail = oldEmail;
    var emailWrites = 0;
    var requestReceived = false;

    Map<String, dynamic> fixtureUser() => {
      'id': id,
      'email': canonicalEmail,
      'app_metadata': <String, dynamic>{},
      'user_metadata': <String, dynamic>{},
      'aud': 'authenticated',
      'created_at': '2026-01-01T00:00:00.000Z',
    };

    final client = SupabaseClient(
      config.url.toString(),
      config.publicKey,
      authOptions: const AuthClientOptions(
        autoRefreshToken: false,
        authFlowType: AuthFlowType.implicit,
      ),
      httpClient: MockClient((request) async {
        http.Response jsonResponse(Object? body) => http.Response(
          jsonEncode(body),
          200,
          headers: {'content-type': 'application/json'},
          request: request,
        );

        switch ((request.method, request.url.path)) {
          case ('POST', '/rest/v1/rpc/get_email_by_nim'):
            expect(jsonDecode(request.body), {'p_nim': 'UJI-A'});
            return jsonResponse(oldEmail);
          case ('POST', '/auth/v1/token'):
            if (request.url.queryParameters['grant_type'] == 'password') {
              expect((jsonDecode(request.body) as Map)['email'], oldEmail);
            }
            final payload = base64Url.encode(
              utf8.encode(
                jsonEncode({
                  'sub': id,
                  'exp':
                      DateTime.now()
                          .add(const Duration(hours: 1))
                          .millisecondsSinceEpoch ~/
                      1000,
                }),
              ),
            );
            return jsonResponse({
              'access_token': 'eyJhbGciOiJIUzI1NiJ9.$payload.fixture',
              'refresh_token': 'synthetic-refresh',
              'expires_in': 3600,
              'token_type': 'bearer',
              'user': fixtureUser(),
            });
          case ('PUT', '/auth/v1/user'):
            expect(request.url.queryParameters['redirect_to'], config.callback);
            expect((jsonDecode(request.body) as Map)['email'], newEmail);
            requestReceived = true;
            return jsonResponse(fixtureUser());
          case ('GET', '/auth/v1/user'):
            return jsonResponse(fixtureUser());
          case ('GET', '/rest/v1/profiles'):
            expect(request.url.queryParameters['id'], 'eq.$id');
            return jsonResponse([
              {
                'id': id,
                'nama': 'Anggota Uji',
                'nim': 'UJI-A',
                'role': 'user',
                'status_akun': 'aktif',
                'email': profileEmail,
              },
            ]);
          case ('PATCH', '/rest/v1/profiles'):
            expect(request.url.queryParameters['id'], 'eq.$id');
            expect(jsonDecode(request.body), {'email': newEmail});
            profileEmail = newEmail;
            emailWrites++;
            return jsonResponse({'id': id});
          default:
            fail(
              'Unexpected fixture request: ${request.method} ${request.url.path}',
            );
        }
      }),
    );
    addTearDown(client.dispose);

    final repository = SupabaseAuthRepository(client, config);
    await repository.login('UJI-A', 'fixture-only-123');
    expect(repository.identity?.id, id);
    await repository.requestEmailChange(newEmail);
    expect(requestReceived, isTrue);
    expect((await repository.profile(id))?.email, oldEmail);
    expect(emailWrites, 0);

    canonicalEmail = newEmail;
    await repository.refreshSession();
    expect((await repository.profile(id))?.email, newEmail);
    expect(emailWrites, 1);
  });
}
