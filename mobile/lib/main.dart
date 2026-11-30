import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/app.dart';
import 'core/auth/session.dart';
import 'core/auth/supabase_auth_repository.dart';
import 'core/config/app_config.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final config = AppConfig.fromBuild();
    final storage = SecureSessionStorage(config);
    await Supabase.initialize(
      url: config.url.toString(),
      publishableKey: config.publicKey,
      debug: false,
      authOptions: FlutterAuthClientOptions(
        localStorage: storage,
        pkceAsyncStorage: storage,
        detectSessionInUriPredicate: (uri) =>
            uri.scheme == config.environment.scheme &&
            uri.host == 'auth-callback' &&
            (uri.queryParameters.containsKey('code') ||
                uri.queryParameters.containsKey('error') ||
                uri.queryParameters.containsKey('error_code')),
      ),
    );
    final repository = SupabaseAuthRepository(Supabase.instance.client, config);
    runApp(
      ProviderScope(
        overrides: [authRepositoryProvider.overrideWithValue(repository)],
        child: HalaqahApp(
          allowSignup: config.allowSignup,
          allowEmailChange: config.allowEmailChange,
        ),
      ),
    );
  } catch (_) {
    runApp(
      const MaterialApp(
        home: Scaffold(
          body: SafeArea(
            child: Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Aplikasi belum dapat dimulai. Periksa konfigurasi dan buka kembali.',
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
