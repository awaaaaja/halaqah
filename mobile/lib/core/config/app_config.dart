import 'dart:convert';

import 'package:flutter/services.dart';

enum Environment {
  dev('id.halaqah.mobile.dev'),
  staging('id.halaqah.mobile.staging'),
  prod('id.halaqah.mobile');

  const Environment(this.scheme);
  final String scheme;
}

class AppConfig {
  const AppConfig({
    required this.environment,
    required this.url,
    required this.publicKey,
    required this.allowSignup,
    required this.allowEmailChange,
  });

  final Environment environment;
  final Uri url;
  final String publicKey;
  final bool allowSignup;
  final bool allowEmailChange;
  String get callback =>
      Uri(scheme: environment.scheme, host: 'auth-callback').toString();

  factory AppConfig.fromBuild() {
    final environment = Environment.values.byName(
      const String.fromEnvironment('APP_ENV'),
    );
    if (appFlavor != environment.name) {
      throw const FormatException('Flavor dan APP_ENV harus sama.');
    }
    final url = Uri.tryParse(const String.fromEnvironment('SUPABASE_URL'));
    const key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
    final localHttp =
        url?.scheme == 'http' &&
        environment == Environment.dev &&
        const ['localhost', '127.0.0.1', '10.0.2.2'].contains(url?.host);
    if (url == null ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty ||
        url.hasQuery ||
        url.hasFragment ||
        (url.scheme != 'https' && !localHttp) ||
        !_isPublicKey(key)) {
      throw const FormatException('Konfigurasi backend belum valid.');
    }
    return AppConfig(
      environment: environment,
      url: url,
      publicKey: key,
      allowSignup: const bool.fromEnvironment('ALLOW_SIGNUP'),
      allowEmailChange: const bool.fromEnvironment('ALLOW_EMAIL_CHANGE'),
    );
  }
}

bool _isPublicKey(String key) {
  if (key.startsWith('sb_publishable_')) {
    return key.length > 'sb_publishable_'.length;
  }
  final parts = key.split('.');
  if (parts.length != 3) return false;
  try {
    final payload = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
    );
    return payload is Map<String, dynamic> && payload['role'] == 'anon';
  } on FormatException {
    return false;
  }
}
