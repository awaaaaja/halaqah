import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import 'tahfidz_models.dart';
import 'tahfidz_repository.dart';

class TahfidzController extends ChangeNotifier {
  TahfidzController(this.repository);
  final TahfidzRepository repository;
  final _requests = <String, String>{};
  bool busy = false;
  bool _disposed = false;
  TahfidzFailure? error;

  Future<T?> perform<T>(Future<T> Function() action) async {
    if (busy || _disposed) return null;
    busy = true;
    error = null;
    notifyListeners();
    try {
      final result = await action();
      return _disposed ? null : result;
    } on TahfidzFailure catch (failure) {
      error = failure;
    } on Object {
      error = const TahfidzFailure('REQUEST_FAILED');
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
    return null;
  }

  Future<TahfidzJson?> send(TahfidzMutation op, TahfidzJson args) =>
      perform(() async {
        final fingerprint = '${op.name}:${jsonEncode(args)}';
        final request = _requests.putIfAbsent(
          fingerprint,
          () => const Uuid().v4(),
        );
        try {
          final result = await repository.mutate(op, {
            ...args,
            'p_request_id': request,
          });
          _requests.remove(fingerprint);
          return result;
        } on TahfidzFailure catch (failure) {
          if (failure.code != 'OFFLINE') _requests.remove(fingerprint);
          rethrow;
        }
      });

  @override
  void dispose() {
    _disposed = true;
    _requests.clear();
    super.dispose();
  }
}
