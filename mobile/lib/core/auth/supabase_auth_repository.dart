import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config/app_config.dart';
import 'session.dart';

class SecureSessionStorage extends LocalStorage implements GotrueAsyncStorage {
  SecureSessionStorage(AppConfig config)
    : _key =
          'supabase.session.${config.environment.name}.${base64Url.encode(utf8.encode(config.url.toString()))}';

  final String _key;
  static const _storage = FlutterSecureStorage();

  String _pkceKey(String key) => '$_key.pkce.$key';

  @override
  Future<String?> getItem({required String key}) =>
      _storage.read(key: _pkceKey(key));

  @override
  Future<void> setItem({required String key, required String value}) =>
      _storage.write(key: _pkceKey(key), value: value);

  @override
  Future<void> removeItem({required String key}) =>
      _storage.delete(key: _pkceKey(key));

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> hasAccessToken() => _storage.containsKey(key: _key);

  @override
  Future<String?> accessToken() => _storage.read(key: _key);

  @override
  Future<void> persistSession(String persistSessionString) =>
      _storage.write(key: _key, value: persistSessionString);

  @override
  Future<void> removePersistedSession() => _storage.delete(key: _key);
}

class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository(this._client, this._config);

  final SupabaseClient _client;
  final AppConfig _config;

  @override
  Stream<void> get changes => _client.auth.onAuthStateChange.map<void>((_) {});

  @override
  Identity? get identity {
    final session = _client.auth.currentSession;
    return session == null
        ? null
        : (id: session.user.id, expired: session.isExpired);
  }

  @override
  Future<void> refreshSession() async {
    await _client.auth.refreshSession();
  }

  @override
  Future<Profile?> profile(String id) async {
    final row = await _client
        .from('profiles')
        .select(
          'id,nama,nim,email,no_hp,role,status_akun,group_id,groups(nama_kelompok)',
        )
        .eq('id', id)
        .maybeSingle();
    if (row == null) return null;
    final role = Role.values.singleWhere((role) => role.wire == row['role']);
    final status = switch (row['status_akun']) {
      'aktif' => AccountStatus.active,
      'pending' => AccountStatus.pending,
      'nonaktif' => AccountStatus.inactive,
      _ => throw const FormatException('Invalid account status'),
    };
    final group = row['groups'] as Map<String, dynamic>?;
    var email = row['email'] as String?;
    final localUser = _client.auth.currentUser;
    if (_config.allowEmailChange &&
        status == AccountStatus.active &&
        localUser?.id == id &&
        localUser?.email != email) {
      final serverUser = (await _client.auth.getUser()).user;
      final verifiedEmail = serverUser?.email;
      if (serverUser?.id == id &&
          verifiedEmail != null &&
          verifiedEmail != email &&
          _client.auth.currentUser?.id == id) {
        await _client
            .from('profiles')
            .update({'email': verifiedEmail})
            .eq('id', id)
            .select('id')
            .single();
        email = verifiedEmail;
      }
    }
    return Profile(
      id: id,
      name: row['nama'] as String,
      role: role,
      status: status,
      email: email,
      nim: row['nim'] as String?,
      phone: row['no_hp'] as String?,
      groupName: group?['nama_kelompok'] as String?,
      groupId: row['group_id'] as String?,
    );
  }

  @override
  Future<void> login(String identifier, String password) async {
    var email = identifier;
    if (!identifier.contains('@')) {
      final match = await _client.rpc<String?>(
        'get_email_by_nim',
        params: {'p_nim': identifier},
      );
      if (match == null || match.isEmpty) {
        throw const SessionIssue('NIM, email, atau kata sandi tidak cocok.');
      }
      email = match;
    }
    await _client.auth.signInWithPassword(email: email, password: password);
  }

  @override
  Future<bool> register(Registration form) async {
    if (!_config.allowSignup) {
      throw const SessionIssue('Pendaftaran mandiri ditutup.');
    }
    final response = await _client.auth.signUp(
      email: form.email,
      password: form.password,
      emailRedirectTo: _config.callback,
      data: {
        'nama': form.name,
        'nim': form.nim,
        'prodi': form.program,
        'kelas': form.classroom,
        'angkatan': form.cohort,
        'no_hp': form.phone,
      },
    );
    return response.session != null;
  }

  @override
  Future<void> updateProfile(String id, String name, String? phone) async {
    await _client
        .from('profiles')
        .update({'nama': name, 'no_hp': phone})
        .eq('id', id)
        .select('id')
        .single();
  }

  @override
  Future<void> updatePassword(String password) async {
    await _client.auth.updateUser(UserAttributes(password: password));
  }

  @override
  Future<void> requestEmailChange(String email) async {
    if (!_config.allowEmailChange) {
      throw const SessionIssue('Perubahan email belum tersedia.');
    }
    await _client.auth.updateUser(
      UserAttributes(email: email),
      emailRedirectTo: _config.callback,
    );
  }

  @override
  Future<void> logout() => _client.auth.signOut(scope: SignOutScope.local);
}
