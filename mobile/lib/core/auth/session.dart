import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum Role {
  member('user', 'Anggota', '/anggota'),
  mentor('admin', 'Murabbi', '/mentor'),
  operator('super_admin', 'Super Admin', '/pengelola');

  const Role(this.wire, this.label, this.home);
  final String wire;
  final String label;
  final String home;
}

enum AccountStatus { active, pending, inactive }

enum SessionPhase {
  checking,
  signedOut,
  unavailable,
  pending,
  inactive,
  active,
}

typedef Identity = ({String id, bool expired});
typedef Registration = ({
  String name,
  String nim,
  String program,
  String classroom,
  String cohort,
  String? phone,
  String email,
  String password,
});

class Profile {
  const Profile({
    required this.id,
    required this.name,
    required this.role,
    required this.status,
    this.email,
    this.nim,
    this.phone,
    this.groupName,
    this.groupId,
  });

  final String id;
  final String name;
  final Role role;
  final AccountStatus status;
  final String? email;
  final String? nim;
  final String? phone;
  final String? groupName;
  final String? groupId;
}

class SessionIssue implements Exception {
  const SessionIssue(this.message);
  final String message;
}

abstract interface class AuthRepository {
  Stream<void> get changes;
  Identity? get identity;
  Future<void> refreshSession();
  Future<Profile?> profile(String id);
  Future<void> login(String identifier, String password);
  Future<bool> register(Registration form);
  Future<void> updateProfile(String id, String name, String? phone);
  Future<void> updatePassword(String password);
  Future<void> requestEmailChange(String email);
  Future<void> logout();
}

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  throw StateError('Auth repository has not been configured.');
});

final sessionProvider = Provider<SessionController>((ref) {
  final controller = SessionController(ref.watch(authRepositoryProvider));
  ref.onDispose(controller.dispose);
  return controller;
});

class SessionController extends ChangeNotifier {
  SessionController(this.repository) {
    _subscription = repository.changes.listen(
      (_) => unawaited(review()),
      onError: (Object error, StackTrace stackTrace) {
        if (_endingSession) return;
        _revision++;
        _unavailable();
      },
    );
    unawaited(review());
  }

  final AuthRepository repository;
  late final StreamSubscription<void> _subscription;
  SessionPhase phase = SessionPhase.checking;
  Profile? profile;
  String? message;
  int _revision = 0;
  bool _disposed = false;
  bool _endingSession = false;
  Future<void>? _refreshing;

  void _set(SessionPhase next, {Profile? profile, String? message}) {
    if (_disposed) return;
    phase = next;
    this.profile = profile;
    this.message = message;
    notifyListeners();
  }

  void _unavailable() => _set(
    SessionPhase.unavailable,
    message: 'Sesi belum dapat diperiksa. Periksa koneksi dan coba lagi.',
  );

  Future<void> review() async {
    if (_disposed || _endingSession) return;
    final revision = ++_revision;
    try {
      var identity = repository.identity;
      if (identity == null) {
        if (phase != SessionPhase.inactive) _set(SessionPhase.signedOut);
        return;
      }
      final expectedId = identity.id;
      if (profile?.id != expectedId || identity.expired) {
        _set(SessionPhase.checking);
      }
      if (identity.expired) {
        final refresh = _refreshing ??= repository.refreshSession();
        try {
          await refresh;
        } finally {
          if (identical(_refreshing, refresh)) _refreshing = null;
        }
        if (revision != _revision) return;
        identity = repository.identity;
        if (identity == null) {
          _set(SessionPhase.signedOut);
          return;
        }
        if (identity.expired || identity.id != expectedId) {
          _unavailable();
          return;
        }
      }
      final verified = await repository.profile(expectedId);
      if (revision != _revision || repository.identity?.id != expectedId) {
        return;
      }
      if (verified == null || verified.id != expectedId) {
        _set(
          SessionPhase.unavailable,
          message:
              'Profil belum tersedia. Coba lagi atau masuk dengan akun lain.',
        );
        return;
      }
      switch (verified.status) {
        case AccountStatus.active:
          _set(SessionPhase.active, profile: verified);
        case AccountStatus.pending:
          _set(SessionPhase.pending);
        case AccountStatus.inactive:
          _set(SessionPhase.inactive);
          _endingSession = true;
          try {
            await repository.logout();
          } catch (_) {
            // Keep privileged screens locked if sign-out fails.
          } finally {
            _endingSession = false;
          }
      }
    } catch (_) {
      if (revision == _revision) _unavailable();
    }
  }

  Future<void> login(String identifier, String password) async {
    await repository.login(identifier.trim(), password);
    await review();
  }

  Future<void> logout() async {
    _revision++;
    _endingSession = true;
    _set(SessionPhase.checking);
    try {
      await repository.logout();
      _set(SessionPhase.signedOut);
    } catch (_) {
      _set(
        SessionPhase.unavailable,
        message: 'Keluar belum selesai. Coba lagi.',
      );
    } finally {
      _endingSession = false;
    }
  }

  void returnToLogin() {
    if (repository.identity == null) {
      _set(SessionPhase.signedOut);
    } else {
      unawaited(logout());
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _revision++;
    unawaited(_subscription.cancel());
    super.dispose();
  }
}
